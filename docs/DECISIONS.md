# Decisions

One entry per tradeoff. Each records the context, what was chosen, and what was given up. Newest at the bottom.

---

## ADR-001: Terraform for Azure, Flux for the cluster

**Context.** The cluster's API server accepts only allowlisted IPs (originally: is private). A CI runner on the internet cannot reach it, so anything that needs `kubectl apply` from CI would require a self-hosted runner inside the VNet or opening the API.

**Decision.** Terraform owns every Azure resource, including the AKS cluster and the Flux extension (both managed through the ARM API, not the Kubernetes API). Flux runs inside the cluster and pulls desired state from `gitops/`. Terraform never manages Kubernetes objects.

**Tradeoffs.** Two tools and two reconciliation loops. In exchange, nothing needs inbound access to the cluster, and the two tools never fight over the same resource.

---

## ADR-002: A separate bootstrap stack with local state

**Context.** Terraform state needs a storage account, and the storage account has to exist before any stack can use it. The budget also needs to exist before anything that costs money.

**Decision.** `infra/bootstrap` creates the state account, the budget and the GitHub identities, using local state. It is applied once by hand. Everything else lives in `infra/envs/dev` with remote state.

**Why the budget lives here and not in `modules/monitoring`.** The lab is destroyed at the end of every session. A budget inside the dev stack would be destroyed with it, which defeats the point.

**Tradeoffs.** Bootstrap state is a local file. It changes rarely and can be rebuilt with `terraform import`, but it should be backed up (see RUNBOOK). Moving it into the state account after the first apply is an option once the account exists.

---

## ADR-003: Entra ID–only access to state

**Decision.** The state storage account has shared keys and SAS disabled (`shared_access_key_enabled = false`). The backend uses `use_azuread_auth = true`, and access is granted with data-plane RBAC roles.

**Why.** An account key is a static, all-powerful secret. With Entra ID auth, every read and write is tied to an identity, auditable, and revocable per principal. Blob versioning and soft delete protect against a bad write.

**Tradeoffs.** The account still has a public endpoint, because GitHub-hosted runners reach it from the internet. A production setup would put state behind a private endpoint and use self-hosted runners in the hub. Checkov is not run against `infra/bootstrap` for this reason.

---

## ADR-004: Separate plan and apply identities over OIDC

**Context.** Pull requests run untrusted changes to workflow files and Terraform code. If PRs could authenticate as the identity that applies, any PR could change infrastructure.

**Decision.** Two Entra app registrations, each with a single federated credential:

| Identity | Federated subject | Azure roles |
|---|---|---|
| plan | `repo:<owner>@<owner_id>/<repo>@<repo_id>:pull_request` | Reader (subscription), Storage Blob Data Reader (state) |
| apply | `repo:<owner>@<owner_id>/<repo>@<repo_id>:environment:dev` | Contributor, Storage Blob Data Contributor (state), Role Based Access Control Administrator **constrained to a role list** |

Subjects use GitHub's immutable format, with numeric owner and repo IDs alongside the names (`gh api repos/<owner>/<repo>/actions/oidc/customization/sub` shows the prefix). A name-only subject would also match a different repository created later under the same name.

The `dev` GitHub environment is restricted to the `main` branch, so only merged code can mint an apply token. No client secrets exist anywhere.

**Why a constrained RBAC admin instead of Owner or User Access Administrator.** The platform needs Terraform to create role assignments (AcrPull for the kubelet, Key Vault Secrets User for the workload, and so on). An ABAC condition on the role assignment limits the apply identity to creating or deleting assignments for the roles in `var.assignable_roles` only. It cannot grant Owner, Contributor or User Access Administrator, even to itself.

**Tradeoffs.** The plan identity has read-only state access, so plans run with `-lock=false`. A plan could read state mid-apply, which at worst produces a stale plan comment. Applies are serialized by a GitHub concurrency group and still take a state lease.

---

## ADR-005: Resource providers registered outside Terraform

**Decision.** `register-providers.sh` registers every resource provider once per subscription. Both stacks set `resource_provider_registrations = "none"`.

**Why.** The azurerm provider's automatic registration needs write access at subscription scope, which the Reader-only plan identity does not have. `azurerm_resource_provider_registration` fails on providers that are already registered, which most are on an existing subscription, so a script that checks first is simpler.

---

## ADR-006: Public API with an IP allowlist; hybrid phase cut

**Context.** The original design had a private API server reached through a hub VNet jump VM running Tailscale, plus a final phase joining a homelab cluster through Azure Arc. That is a lot of networking to build and debug before any workload runs, and the jump VM costs money every session.

**Decision.** One VNet, no hub. The AKS API server keeps its public endpoint but:

- `authorized_ip_ranges` admits only the operator's IP. The variable rejects an empty list, because AKS treats empty as "open to everyone."
- `local_account_disabled = true`: there is no static admin kubeconfig. Every request is an Entra ID token, checked against Azure RBAC.
- CI never talks to the Kubernetes API (ADR-001), so GitHub runner IPs are not on the allowlist.

The Arc/homelab phase is dropped for now. `gitops/` stays cluster-agnostic so a second cluster can be added later.

**Tradeoffs.** The API endpoint is discoverable on the internet, though unreachable from any other IP. A home IP that changes locks the operator out until the allowlist is updated (one variable). Private cluster, private endpoints and Azure Policy move to Phase 5 as hardening, where the before/after is easy to show.

**Consequence for the plan identity.** Refreshing a cluster calls `listClusterUserCredential`, which Reader does not include, so bootstrap also grants the plan identity *Azure Kubernetes Service Cluster User Role*. With local accounts disabled, the kubeconfig it returns grants nothing by itself.

---

## ADR-007: Flux through the AKS GitOps extension, configured by Terraform

**Context.** Flux can be installed with `flux bootstrap` (which needs the Kubernetes API and commits its own manifests to the repo), with Helm, or as the AKS `microsoft.flux` cluster extension.

**Decision.** The extension, plus an `azurerm_kubernetes_flux_configuration` holding one `GitRepository` (this repo, `main`, public HTTPS) and two `Kustomization`s: `infrastructure` and `apps`, with `apps` depending on `infrastructure`. Both prune.

**Why.** Extensions and Flux configurations are ARM resources, so the apply identity creates them without touching the API server (ADR-001, ADR-006). Microsoft patches the controllers on the Stable release train. Destroying and recreating the lab needs no bootstrap step: the first apply brings Flux up and Flux brings up the rest.

**Multi-tenancy.** `multiTenancy.enforce` is left on (the default). Flux refuses cross-namespace source references and reconciles as the `flux-applier` service account. The cost is a convention: Flux objects live in `flux-system` and install into their own namespace with `targetNamespace` (see `gitops/README.md`). Turning it off would be simpler, but it is the setting a shared cluster would need, and the convention costs one line per release.

**Tradeoffs.** The Flux version is whatever the extension ships, not the latest upstream. The `Kustomization` objects are defined in Terraform, so changing a path or interval is an infrastructure PR rather than a GitOps commit. Their content under `gitops/` is not.

---

## ADR-008: Key Vault in RBAC mode, kept across teardowns, read directly by the app

**Decision.**

- **RBAC authorization**, not access policies. Operators get *Key Vault Secrets Officer*; each workload will get *Key Vault Secrets User* on its own identity (Phase 3). Both roles are already in the apply identity's `assignable_roles`.
- **Secret values never pass through Terraform.** The operator sets them with `az keyvault secret set`. Terraform-managed secrets would put values in state and make the plan identity's refresh read them.
- **Purge protection on, 7-day soft delete, and recovery on create.** `terraform destroy` soft-deletes the vault; the next apply recovers it, secrets included. The name is derived from the subscription ID so it is the same every session. A vault left deleted for more than 7 days is purged by Azure, and its secrets must be set again.
- **Firewall deny by default**, admitting the operator's IPs (the same list as the API allowlist) and the AKS node subnet through a `Microsoft.KeyVault` service endpoint. CI only uses the management plane, which the firewall does not cover.
- **The app reads secrets with the Azure SDK and workload identity**, instead of the Secrets Store CSI driver add-on or External Secrets. No Kubernetes `Secret` object or mounted file exists, and there is one fewer controller to run. The cost is that the app has to know it is talking to Key Vault.

**Tradeoffs.** Purge protection cannot be turned off, and the soft-delete period cannot be changed after creation. A name or region change needs a new name, because the old one is held for 7 days. The vault keeps a public endpoint; Phase 5 replaces the service endpoint and IP rules with a private endpoint.

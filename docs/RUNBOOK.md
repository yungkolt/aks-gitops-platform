# Runbook

How to bring the platform up, tear it down, and debug it.

## Prerequisites

- Azure CLI 2.60+, Terraform 1.9+, GitHub CLI (`gh`), kubectl, kubelogin, Helm, Flux CLI, logged in to the right account
- An Azure subscription where you are **Owner** (bootstrap creates role assignments)
- Permission to create app registrations in Entra ID (the default for most tenants)
- This repository on GitHub

On Arch:

```bash
sudo pacman -S --needed terraform azure-cli github-cli kubectl helm
yay -S flux-bin
az aks install-cli --install-location ~/.local/bin/kubectl-az \
  --kubelogin-install-location ~/.local/bin/kubelogin   # kubelogin for Entra auth
```

```bash
az login
az account set --subscription <subscription-id>
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
gh auth login
```

## Phase 0: bootstrap (once per subscription)

### 1. Register resource providers

```bash
./infra/bootstrap/register-providers.sh
```

### 2. Apply the bootstrap stack

```bash
cd infra/bootstrap
cp terraform.tfvars.example terraform.tfvars   # fill in subscription_id and your email
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

This creates, in order of importance:

1. A monthly **$25 budget** with alerts at 50% actual, 100% actual and 100% forecast
2. The **state storage account** (Entra ID auth only, versioning and soft delete on)
3. The **plan** and **apply** app registrations with GitHub federated credentials and their role assignments
4. `infra/envs/dev/backend.hcl` with the real storage account name

Back up `infra/bootstrap/terraform.tfstate` somewhere safe (a password manager attachment works). It is gitignored.

### 3. Configure GitHub

```bash
cd ../..                                     # repo root
terraform -chdir=infra/bootstrap output -raw github_variables_commands | bash
gh api -X PUT repos/{owner}/{repo}/environments/dev \
  -F "deployment_branch_policy[protected_branches]=false" \
  -F "deployment_branch_policy[custom_branch_policies]=true"
gh api -X POST repos/{owner}/{repo}/environments/dev/deployment-branch-policies \
  -f name=main -f type=branch
```

Then the two per-operator inputs the dev stack needs (JSON lists):

```bash
gh variable set AKS_API_ALLOWED_CIDRS --body "[\"$(curl -s https://api.ipify.org)/32\"]"
gh variable set AKS_ADMIN_OBJECT_IDS  --body "[\"$(az ad signed-in-user show --query id -o tsv)\"]"
```

These are repository **variables**, not secrets. Nothing secret is stored in GitHub.

Then, in **Settings → Branches**, protect `main`: require a pull request and require the `fmt, validate, checkov` and `plan` checks to pass.

### 4. Commit the generated backend config

```bash
git checkout -b chore/backend-config
git add infra/envs/dev/backend.hcl
git commit -m "chore(infra): point dev backend at bootstrap state account"
git push -u origin chore/backend-config
gh pr create --fill
```

**Done when:** the PR shows a `Terraform plan: dev succeeded` comment planning one resource group. Merge it and the `apply` job creates the group.

## Phase 1: network and cluster

For local runs, create the gitignored per-operator file once:

```bash
cd infra/envs/dev
cp operator.auto.tfvars.example operator.auto.tfvars   # fill in IP and object ID
```

Open a PR with the Phase 1 code; the plan should show the VNet, subnet, NSG, the control-plane identity and its role assignment, the cluster, and your admin role assignment. Merge to apply (about 5–8 minutes), then:

```bash
eval "$(terraform -chdir=infra/envs/dev output -raw kubeconfig_command)"
kubectl get nodes -o wide          # first call opens an Entra device/browser login
kubectl get pods -n kube-system    # cilium-*, coredns-*, konnectivity-agent-*
```

**Done when:** `kubectl get nodes` shows one `Ready` node and `kubectl auth whoami` shows your Entra user.

Things worth poking at:

- `kubectl get pods -A -o wide`: pod IPs are `192.168.x.x` (overlay), node IPs are `10.10.0.x` (VNet).
- `az aks show -g rg-aksplat-dev -n aks-aksplat-dev --query apiServerAccessProfile`: the allowlist.
- From another network (phone hotspot), `kubectl get nodes` times out. That is the allowlist working.

## Phase 2: Flux and Key Vault

Open a PR with the Phase 2 code. The new resources in the plan are the Key Vault, your *Secrets Officer* role assignment on it, the `flux` extension and the `platform` Flux configuration. If the lab is up, the node subnet also shows an in-place update (the Key Vault service endpoint); if it is down, everything shows as created (13 resources). Merge to apply. The extension and the Flux configuration take 15–20 minutes on top of the cluster; the apply job just waits on them, so a long run is not a hang.

Check from Azure first; this works without `kubectl`:

```bash
eval "$(terraform -chdir=infra/envs/dev output -raw flux_status_command)"
```

`complianceState` goes from `Pending` to `Compliant` once both Kustomizations have applied. Then from the cluster:

```bash
flux get sources git -A               # platform: Ready, "stored artifact for revision main@sha1:..."
flux get kustomizations -A            # infrastructure, then apps: Ready
flux get helmreleases -A              # podinfo: Ready
kubectl get pods -n demo              # podinfo-...  Running
kubectl -n demo port-forward svc/podinfo 9898:9898   # then open http://localhost:9898
```

Key Vault: set a secret by hand. It survives `terraform destroy` (ADR-008), so this is once, not every session.

```bash
KV=$(terraform -chdir=infra/envs/dev output -raw key_vault_name)
az keyvault secret set --vault-name "$KV" --name app-greeting --value "hello from key vault"
az keyvault secret show --vault-name "$KV" --name app-greeting --query value -o tsv
```

**Done when:** the Flux configuration is `Compliant`, podinfo answers on the port-forward, and you can read the secret back.

Things worth poking at:

- Change `replicaCount` in `gitops/apps/podinfo/helmrelease.yaml`, merge, and watch `kubectl get pods -n demo -w`. No pipeline ran; Flux saw the commit.
- `kubectl -n demo scale deploy/podinfo --replicas=0`: the HelmRelease has drift detection enabled, so helm-controller compares the live objects with the release and puts the replicas back on the next reconcile (every 10 minutes, or now with `flux reconcile helmrelease podinfo -n flux-system`). Without `driftDetection`, the scale would stay.
- From another network, `az keyvault secret show` fails with `ForbiddenByFirewall`, even though your identity has the role. Network and identity are separate checks.
- After a destroy: `az keyvault list-deleted -o table` shows the vault waiting to be recovered.

## Every session

```bash
# Bring up: merge to main, or locally:
cd infra/envs/dev
terraform init -backend-config=backend.hcl
terraform apply -var-file=dev.tfvars

# Tear down at the end of the session:
terraform destroy -var-file=dev.tfvars
```

The budget, state and identities live in bootstrap and are not affected by `destroy`.

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| `AADSTS70021` / `AADSTS700213: No matching federated identity record` (often after `init` seems to hang for minutes while it retries) | Subject mismatch: the error prints the subject GitHub sent. Workflow ran outside a PR or the `dev` environment, or owner/repo name or ID differs | Compare with `gh api repos/{owner}/{repo}/actions/oidc/customization/sub`; fix `github_owner(_id)`/`github_repo(_id)` in bootstrap and re-apply |
| `AuthorizationPermissionMismatch` on `terraform init` | Missing Storage Blob Data role, or role assignment still propagating | Wait 2–5 minutes after bootstrap; check role assignments on the state account |
| `Key based authentication is not permitted` | Backend not using Entra ID | Ensure `use_azuread_auth = true` in `backend.hcl` and `ARM_USE_AZUREAD=true` |
| `MissingSubscriptionRegistration` | Provider not registered | Rerun `register-providers.sh` |
| Apply fails creating a role assignment | Role not in `assignable_roles` | Add it to the bootstrap variable and re-apply bootstrap |
| `kubectl` hangs or times out | Your public IP changed and is no longer in the allowlist | Update `AKS_API_ALLOWED_CIDRS` (and `operator.auto.tfvars`), then re-apply |
| `Forbidden ... User "<you>" cannot list resource` | Admin role assignment missing or still propagating | Check `AKS_ADMIN_OBJECT_IDS`; wait a few minutes |
| `exec: executable kubelogin not found` | kubelogin not installed or not on `PATH` | See Prerequisites |
| Plan fails: `listClusterUserCredential ... does not have authorization` | Bootstrap applied before the plan identity got the AKS Cluster User role | Re-apply `infra/bootstrap` |
| `Invalid value for variable ... api_server_authorized_ip_ranges` | `AKS_API_ALLOWED_CIDRS` unset or not a JSON list | Set it as shown in Phase 0, step 3 |
| `ErrCode_InsufficientVCPUQuota ... remaining 0 for family ...` | The subscription has no quota for that VM family in the region (new pay-as-you-go subscriptions often have 0 for some families) | `az vm list-usage --location westus3 -o table`; pick a size from a family with quota via `node_vm_size`, or request an increase in the portal (Quotas) |
| `ephemeral OS disk ... not supported` | VM size has no cache/temp disk, or `node_os_disk_size_gb` is larger than it | Pick a size with a temp disk (the `d` in `D2ds`), or lower the disk size |
| `VaultAlreadyExists` or `ConflictError ... in a deleted but recoverable state` on apply | The vault name is held by a soft-deleted vault, and the provider is not recovering it | Check `recover_soft_deleted_key_vaults = true` in `envs/dev/versions.tf`, or `az keyvault recover -n <name>` and re-apply |
| `ForbiddenByFirewall` from `az keyvault ...` | Your IP is not in the vault firewall (same list as the API allowlist) | Update `AKS_API_ALLOWED_CIDRS` / `operator.auto.tfvars` and re-apply |
| Flux configuration stuck `Pending` or `NonCompliant` | A Kustomization or HelmRelease failed | `flux get kustomizations -A` and `flux get helmreleases -A` show the message; `kubectl -n flux-system logs deploy/kustomize-controller` for more |
| `cross-namespace references are not allowed` | A HelmRelease points at a source in another namespace (multi-tenancy) | Put the source and the release in `flux-system`; use `targetNamespace` (see `gitops/README.md`) |
| No plan comment on a PR from a fork | Forks do not receive OIDC tokens | Expected; push the branch to this repo instead |

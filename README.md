# aks-gitops-platform

An Azure Kubernetes Service platform built entirely with Terraform. A small Python API is delivered to the cluster through GitOps with Flux, reads its secret from Key Vault using workload identity, and is monitored with Prometheus and Grafana. Every infrastructure change ships through a pull request: GitHub Actions posts a Terraform plan on the PR and applies it on merge, authenticating to Azure with OIDC so no credentials are stored in GitHub.

> Status: **Phase 2 (Flux and Key Vault)** in progress. See [Roadmap](#roadmap).

## Architecture

```
GitHub ──────────────────────────────────────────────────────────────────┐
  Actions: plan on PR, apply on merge, build/scan/push image (OIDC)      │
  Repo: infra/, app/, gitops/ (desired state)  ◄── Flux pulls (outbound) │
                                                                          │
Azure subscription (Terraform) ──────────────────────────────────────────┤
  VNet: AKS (API allowlisted to operator IP, Entra ID auth only)         │
          ├─ app (FastAPI, Helm)            ◄── laptop: kubectl+kubelogin │
          ├─ Prometheus / Grafana                                         │
          └─ Flux                                                         │
        Key Vault (RBAC mode) ◄── app via workload identity               │
  Shared: Terraform state storage · ACR · Log Analytics                  │
└─────────────────────────────────────────────────────────────────────────┘
```

CI never calls the Kubernetes API. Flux runs inside the cluster and pulls desired state from this repo, so the API server only needs to accept the operator's own IP. Full detail in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Key decisions

Each tradeoff is written up in [docs/DECISIONS.md](docs/DECISIONS.md). Highlights so far:

- Separate plan and apply identities, federated to GitHub with OIDC (no client secrets)
- Terraform state in Entra ID–authenticated storage with shared keys disabled
- Budget and state live in a bootstrap stack so `terraform destroy` on the lab never removes them
- Public API restricted to an IP allowlist with Entra-only auth, instead of a private cluster and jump box
- Flux installed and configured as an ARM resource, so Terraform never calls the Kubernetes API
- Key Vault with purge protection: destroyed with the lab, recovered with its secrets on the next apply

## Repo layout

```
infra/
  bootstrap/      one-time: budget, state storage, GitHub OIDC identities
  modules/        network, aks, flux, keyvault, acr, monitoring
  envs/dev/       root module wiring the modules together
app/              FastAPI service, Dockerfile, tests
charts/app/       Helm chart for the service
gitops/           Flux desired state: infrastructure/ then apps/
.github/workflows terraform.yml (infra), app.yml (image)
docs/             ARCHITECTURE, DECISIONS, RUNBOOK, screenshots
```

## Bringing it up

Start with [docs/RUNBOOK.md](docs/RUNBOOK.md). Short version:

1. Apply `infra/bootstrap` once from your machine.
2. Set the GitHub repository variables it prints.
3. Open a PR that touches `infra/`; the plan appears as a PR comment. Merge to apply.

This is run as a lab: bring it up for a session, then `terraform destroy`. State and the budget survive in the bootstrap stack.

## Roadmap

| Phase | Scope | Status |
|---|---|---|
| 0 | Budget, remote state, OIDC identities, PR plan workflow | Done |
| 1 | VNet, AKS (CNI Overlay + Cilium, Entra RBAC, workload identity, API allowlist) | Done |
| 2 | Flux via the AKS extension, `gitops/` layout, Key Vault | In progress |
| 3 | FastAPI app, ACR, image pipeline with Trivy, Helm chart, GitOps delivery | Planned |
| 4 | kube-prometheus-stack, dashboards, alerts, postmortem | Planned |
| 5 | Network policy, Azure Policy, private endpoints, hardening, demo | Planned |

A hybrid phase (an Arc-connected homelab cluster on the same GitOps tree) was cut to keep the scope on the cloud platform; see ADR-006. The `gitops/` layout is kept cluster-agnostic so it can be added later.

# Architecture

## Goals

- An AKS cluster whose API accepts only the operator's IP and Entra ID identities
- Every Azure resource defined in Terraform, every change through a pull request
- Workloads delivered by GitOps, so CI never needs network access to the cluster
- No long-lived credentials: OIDC for CI, workload identity for pods
- Cheap enough to run as a lab: up for a session, destroyed afterward

## Components

| Layer | Component | Purpose |
|---|---|---|
| Delivery | GitHub Actions | Plan on PR, apply on merge; build, scan and push images |
| Delivery | Flux (AKS GitOps extension) | Pulls `gitops/` from GitHub and reconciles the cluster |
| Identity | Entra app registrations (plan, apply) | OIDC-federated CI identities with least privilege |
| Identity | Workload identity | Pods exchange a service account token for an Entra token |
| Network | VNet | Node subnet with an NSG; pods use an overlay range outside the VNet |
| Compute | AKS | Free tier, 1–2 autoscaled nodes, Azure CNI Overlay with Cilium, API allowlist |
| Data | Key Vault (RBAC mode) | App secret, read with workload identity; firewall admits operator IPs and the node subnet |
| Data | ACR (Basic) | Container images; kubelet identity has AcrPull |
| Observability | kube-prometheus-stack | Prometheus, Grafana, Alertmanager |
| Observability | Container Insights + Azure Monitor | Node health alert by email |
| State | Storage account (bootstrap) | Terraform state, Entra ID auth only |

## Trust boundaries

```
 PR from branch ──► plan identity   (Reader, read-only state)
 merge to main  ──► apply identity  (Contributor + constrained RBAC admin)
 laptop (allowlisted IP) ──► Entra ID login (kubelogin) ──► AKS API
 Flux (in cluster) ──► github.com (outbound only)
 app pod ──► workload identity ──► Key Vault
```

## GitOps layout

Flux is the AKS `microsoft.flux` extension, created by Terraform along with a single Flux configuration named `platform`:

```
GitRepository  platform        github.com/yungkolt/aks-gitops-platform @ main, every 60s
  Kustomization infrastructure  ./gitops/infrastructure   namespaces (monitoring in Phase 4)
  Kustomization apps            ./gitops/apps             depends on infrastructure
```

Multi-tenancy is enforced, so `HelmRepository` and `HelmRelease` objects live in `flux-system` and install into their workload's namespace with `targetNamespace`. Details in [gitops/README.md](../gitops/README.md).

## Request path: merge to running pod

Filled in during Phase 3.

## Address plan

| Range | Used for |
|---|---|
| `10.10.0.0/16` | VNet |
| `10.10.0.0/24` | AKS nodes |
| `192.168.0.0/16` | Pod overlay (not routable in the VNet) |
| `172.16.0.0/16` | Kubernetes services; DNS at `172.16.0.10` |

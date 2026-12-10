# gitops

Desired state for the cluster. Flux, installed by Terraform through the AKS GitOps extension (`infra/modules/flux`), pulls this directory from `main` every minute and applies it. Nothing here is applied by CI or by hand.

```
gitops/
  infrastructure/   cluster-wide: namespaces (Phase 4: monitoring stack)
  apps/             workloads, applied after infrastructure is Ready
    podinfo/        smoke test for the delivery path; replaced in Phase 3
```

Each top-level folder is one Flux `Kustomization`. They are defined in Terraform, not here, because the AKS extension owns them: `apps` declares `depends_on = ["infrastructure"]`, and both prune (delete from the cluster what is deleted from Git).

## Rules imposed by multi-tenancy

The extension runs with `multiTenancy.enforce = true`. In practice:

- A `HelmRelease` can only reference a `HelmRepository`/`OCIRepository` in its **own namespace**.
- Flux reconciles as the `flux-applier` service account, which exists in `flux-system`.

So Flux objects (`HelmRepository`, `HelmRelease`) go in `flux-system`, and workloads land in their own namespace through `spec.targetNamespace`. Namespaces themselves are declared in `infrastructure/` so their labels live in Git.

## Checking it locally

```bash
kubectl kustomize gitops/infrastructure
kubectl kustomize gitops/apps
```

In the cluster:

```bash
flux get kustomizations -A
flux get helmreleases -A
kubectl get events -n flux-system --sort-by=.lastTimestamp | tail
```

To force a sync instead of waiting for the interval: `flux reconcile source git platform -n flux-system`.

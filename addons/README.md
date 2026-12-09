# Example addons

Each example addon shows a different fleet-management pattern. Use the one closest to the addon
you're adding.

| Addon | Distributed as | Runs on | Varies by env | Varies by cloud | Per-cluster values | Ordering |
|---|---|---|---|---|---|---|
| [cert-manager](#cert-manager) | Upstream Helm chart (OCI) | Every cluster | HA in prd | ClusterIssuers | Sizing on a few large clusters | Chart, then ClusterIssuers |
| [aws-load-balancer-controller](#aws-load-balancer-controller) | Upstream Helm chart (HTTPS repo) | AWS clusters | — | — | Derived from the name and `params.yaml` | Converges after cert-manager |

- **Varies by env / cloud**: chosen from the cluster's name, so nothing is written per
  cluster. Prefer this to per-cluster values whenever the setting follows from the name.
- **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo, only
  for exceptions unique to one cluster.

## cert-manager

- **All three values layers.** Shared values everywhere; `values-prd.yaml` adds HA replicas,
  PodDisruptionBudgets and a memory limit in production. Three of the largest production
  clusters watch far more Certificates and Secrets than most, so they raise the controller's
  memory in their own inventory values
  ([example](https://github.com/akuity/fleet-cluster-inventory/blob/main/clusters/prd-aws-na-us-virginia-001/cert-manager/values.yaml)):

  ```yaml
  # clusters/prd-aws-na-us-virginia-001/cert-manager/values.yaml
  resources:
    requests:
      memory: 512Mi
    limits:
      memory: 2Gi
  ```
- **Per-cloud manifests.** Each cloud has its own ClusterIssuer (`issuers/<cloud>/`: Route 53,
  Cloud DNS, Azure DNS). The ApplicationSet picks the folder from the `cloud` segment of the
  cluster's name.
- **Ordering within an addon.** The ClusterIssuers are in sync wave 1, so they're applied only
  after the chart is healthy and its webhook can accept them.
- **Manifests next to an upstream chart.** The issuers are deployed by the same source that
  provides `$values` (`ref` plus `path`), so chart, values and issuers are one Freight.

## aws-load-balancer-controller

- **Selected by cluster attribute.** Only AWS clusters get it: the ApplicationSet globs the
  inventory for `clusters/*-aws-*/params.yaml`, and the PromotionTask skips other clusters
  (`aws-load-balancer-controller.clouds: aws` in `setup/kargo/addons.yaml`).
- **Per-cluster values with nothing written per cluster.** The chart requires `clusterName` and
  `region`. The ApplicationSet sets them from the cluster's name (the EKS cluster has the
  fleet name) and `params.yaml`.
- **Depends on another addon.** Its webhook certificate comes from cert-manager. On a new
  cluster it retries until cert-manager's CRDs exist.

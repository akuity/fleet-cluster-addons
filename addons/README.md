# Example addons

Each example addon shows a different fleet-management pattern. Use the one closest to the addon
you're adding.

| Addon | Distributed as | Runs on | Varies by env | Varies by cloud | Per-cluster values | Ordering |
|---|---|---|---|---|---|---|
| [cert-manager](#cert-manager) | Upstream Helm chart (OCI) | Every cluster | HA in prd | ClusterIssuers | Sizing on a few large clusters | Chart, then ClusterIssuers |
| [aws-load-balancer-controller](#aws-load-balancer-controller) | Upstream Helm chart (HTTPS repo) | AWS clusters | — | — | Derived from the name and `params.yaml` | Converges after cert-manager |
| [cluster-defaults](#cluster-defaults) | Helm chart kept in this repo | Every cluster | — | StorageClass, in a template | — | Before addons that use its PriorityClasses |

- **Varies by env / cloud**: chosen from the cluster's name, so nothing is written per
  cluster. Prefer this to per-cluster values whenever the setting follows from the name.
- **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo, only
  for exceptions unique to one cluster.

## cert-manager

- **Three layers of values**, each applied over the one before:

  | Layer | File | Used for | Reaches clusters |
  |---|---|---|---|
  | 1. Shared | `addons/cert-manager/values.yaml` | CRDs, resource requests, priority class | Through the rollout waves |
  | 2. Group | `addons/cert-manager/values-prd.yaml` | HA replicas, PodDisruptionBudgets, a memory limit | Through the rollout waves; no effect outside prd |
  | 3. Cluster | `clusters/<cluster>/cert-manager/values.yaml` in the inventory repo | Exceptions: more memory on the largest clusters ([example](https://github.com/akuity/fleet-cluster-inventory/blob/main/clusters/prd-aws-na-us-virginia-001/cert-manager/values.yaml)) | On merge, that cluster only |
- **Per-cloud manifests.** Each cloud has its own ClusterIssuer (`issuers/<cloud>/`: Route 53,
  Cloud DNS, Azure DNS). The ApplicationSet picks the folder from the `cloud` segment of the
  cluster's name.
- **Manifests next to an upstream chart.** The issuers are deployed by the same source that
  provides `$values` (`ref` plus `path`), so chart, values and issuers are one Freight.
- **Ordering within an addon.** The ClusterIssuers are in sync wave 1, so they're applied only
  after the chart is healthy and its webhook can accept them.

## aws-load-balancer-controller

- **Selected by cluster attribute.** Only AWS clusters get it: the ApplicationSet globs the
  inventory for `clusters/*-aws-*/params.yaml`, and the PromotionTask skips other clusters
  (`aws-load-balancer-controller.clouds: aws` in `setup/kargo/addons.yaml`).
- **Per-cluster values with nothing written per cluster.** The chart requires `clusterName` and
  `region`. The ApplicationSet sets them from the cluster's name (the EKS cluster has the
  fleet name) and `params.yaml`.
- **Depends on another addon.** Its webhook certificate comes from cert-manager. On a new
  cluster it retries until cert-manager's CRDs exist.

## cluster-defaults

Cluster-wide resources every cluster gets, written by the organization itself: a StorageClass
`ssd` and the PriorityClasses `platform-critical`, `tenant-high` and `tenant-default`. Other
cluster-wide resources the organization writes belong here; anything with an upstream release
becomes its own addon.

- **A chart kept in this repo.** Its Freight is only a commit of `addons/cluster-defaults`, and
  the promote task pins only this repo's revision. `Chart.yaml`'s version never changes.
- **Varies by cloud inside a template.** The ApplicationSet passes `cloud` from the cluster's
  name, and the StorageClass template picks that cloud's CSI provisioner and disk type from
  `values.yaml`. Compare cert-manager's folder per cloud: a template suits small differences in
  one resource, a folder suits whole manifests that differ.
- **Same name on every cloud.** Tenants ask for `storageClassName: ssd` and their manifests are
  portable. It isn't marked default, because GKE and AKS already create one and a cluster
  should have only one. It assumes each cloud's CSI driver is installed, as EKS, GKE and AKS do
  by default or as a managed add-on.
- **Used by other addons.** cert-manager runs as `platform-critical`. On a new cluster its pods
  are rejected until cluster-defaults has created the class, then start.

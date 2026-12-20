# Example addons

Each example addon shows a different fleet-management pattern. Use the one closest to the addon
you're adding, and follow [Adding an addon](../docs/adding-an-addon.md).

| Addon | Distributed as | Runs on | Varies by env | Varies by cloud | Per-cluster values | Ordering |
|---|---|---|---|---|---|---|
| [cluster-defaults](#cluster-defaults) | Plain YAML kept in this repo | Every cluster | — | StorageClass, folder per cloud | — | — |
| [cert-manager](#cert-manager) | Upstream Helm chart (OCI) | Every cluster | HA in prd | ClusterIssuers | Sizing on a few large clusters | Chart, then ClusterIssuers |
| [aws-load-balancer-controller](#aws-load-balancer-controller) | Upstream Helm chart (HTTPS repo) | AWS clusters | — | — | Inlined in the Application, from the name and `params.yaml` | Converges after cert-manager |
| [external-dns](#external-dns) | Upstream Helm chart (HTTPS repo) | Clusters that opt in | — | DNS provider, `values-<cloud>.yaml` | DNS zones, on each cluster that runs it | — |

- **Varies by env / cloud**: chosen from the cluster's name, so nothing is written per
  cluster. Prefer this to per-cluster values whenever the setting follows from the name.
- **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo, for
  what can't be derived: exceptions for one cluster, or data assigned per cluster.

## cluster-defaults

Cluster-wide resources the organization writes itself: PriorityClasses, and a StorageClass
`ssd` per cloud.

- **Plain YAML kept in this repo.** No chart, no values. Its Freight is just a commit.
- **Folder per cloud.** Every cluster gets `common/` plus the folder for its cloud, picked by
  the ApplicationSet's directory `include`.
- **Same name on every cloud.** Tenants use `storageClassName: ssd` on any cloud.

## cert-manager

- **Three layers of values**, each applied over the one before:

  | Layer | File | Used for | Reaches clusters |
  |---|---|---|---|
  | 1. Shared | `addons/cert-manager/values.yaml` | CRDs, resource requests | Through the rollout waves |
  | 2. Group | `addons/cert-manager/values-prd.yaml` | HA replicas, PodDisruptionBudgets, a memory limit | Through the rollout waves; no effect outside prd |
  | 3. Cluster | `clusters/<cluster>/cert-manager/values.yaml` in the inventory repo | Exceptions: more memory on the largest clusters ([example](https://github.com/akuity/fleet-cluster-inventory/blob/main/clusters/prd-aws-na-us-virginia-001/cert-manager/values.yaml)) | That cluster only, at its next promotion or a manual sync |
- **Per-cloud manifests.** Each cloud has its own ClusterIssuer (`<cloud>/`: Route 53,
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
- **Values inlined in the Application, instead of a per-cluster `values.yaml`.** The chart
  requires `clusterName` and `region`, which differ per cluster. The ApplicationSet sets them in
  each Application's `valuesObject`, from the cluster's name (the EKS cluster has the fleet
  name) and `params.yaml`.
- **Depends on another addon.** Its webhook certificate comes from cert-manager. On a new
  cluster it retries until cert-manager's CRDs exist.

## external-dns

- **Optional.** Only clusters with `addon.external-dns: "true"` in their `params.yaml` run it.
  The ApplicationSet's generator `selector` and the promote task (`external-dns.optional` in
  `setup/kargo/addons.yaml`) both read that key, so opting a cluster in is an inventory change.
- **Per-cluster values on every cluster.** The DNS team assigns each cluster the zones it may
  manage (`domainFilters`), named after products, so they can't be derived. Each
  cluster that runs it has a file in the inventory
  ([example](https://github.com/akuity/fleet-cluster-inventory/blob/main/clusters/prd-aws-na-us-virginia-003/external-dns/values.yaml)).
  A new zone for a cluster is a merge to the inventory and a sync of that cluster's
  Application, with no rollout.
- **Group values by cloud.** `values-aws.yaml`, `values-gcp.yaml` and `values-azure.yaml` set
  the DNS provider and how it authenticates. Azure also needs a config file, deployed from
  `azure/`.
- **Derived values.** `txtOwnerId` is the cluster's name, so clusters sharing a zone don't
  overwrite each other's records.

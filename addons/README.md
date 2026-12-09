# Example addons

Each example addon shows a different fleet-management pattern. Use the one closest to the addon
you're adding.

| Addon | Distributed as | Shared values | Varies by cloud | Per-cluster values | Ordering |
|---|---|---|---|---|---|
| [cert-manager](#cert-manager) | Upstream Helm chart (OCI) | Yes | ClusterIssuers | None | Chart, then ClusterIssuers |

- **Varies by cloud** (or env, geo, ...): chosen from the cluster's name, so nothing is written
  per cluster. Prefer this to per-cluster values whenever the setting follows from the name.
- **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo, only
  for settings unique to one cluster.

## cert-manager

- **No per-cluster settings, but per-cloud ones.** Each cloud has its own ClusterIssuer
  (`issuers/<cloud>/`: Route 53, Cloud DNS, Azure DNS). The ApplicationSet picks the folder
  from the `cloud` segment of the cluster's name.
- **Ordering within an addon.** The ClusterIssuers are in sync wave 1, so they're applied only
  after the chart is healthy and its webhook can accept them.
- **Manifests next to an upstream chart.** The issuers are deployed by the same source that
  provides `$values` (`ref` plus `path`), so chart, values and issuers are one Freight.

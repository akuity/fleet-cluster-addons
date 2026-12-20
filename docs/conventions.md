# Conventions

The conventions this example's tooling depends on: how clusters become Kargo Targets, where an
addon's values live, what its Warehouse watches, and how the rollout waves are laid out. To put
them to work on a new addon, see [Adding an addon](adding-an-addon.md).

## Kargo Targets

[`setup/kargo/targetset.yaml`](../setup/kargo/targetset.yaml) generates one Kargo Target per
cluster folder in the inventory repo. Each Target is named after its cluster, and carries the
following labels and params:

| Attribute | Source | Label | Param |
|---|---|---|---|
| `cluster` | folder name | (the Target's name) | yes |
| `env` | name segment 1 | yes | yes |
| `cloud` | name segment 2 | yes | yes |
| `geo` | name segment 3 | yes | yes |
| `country` | name segment 4 | yes | yes |
| `city` | name segment 5 | yes | yes |
| `region` | `params.yaml` | no | yes |
| `addons` | `params.yaml`'s `addon.<name>: "true"` keys, as a list | no | yes |

- **Labels** are for *selecting* clusters, e.g. a Stage that targets `env: stg, geo: eu`.
- **Params** are for *using* cluster attributes during a promotion.

The TargetSet reads the cluster name from the second segment of the matched file's path
(`clusters/<cluster>/params.yaml`). If you move the inventory, update the TargetSet.

When you add a key to `params.yaml` that promotions need, add it to the TargetSet's
`params`. Add it to `labels` as well if Stages need to select clusters by it.

Adding a cluster is a change to the inventory repo only; see "Adding a cluster" in its
README.

## Addon values

Helm values for an addon come in three layers, applied in this order (later wins). Every layer
is optional.

1. **Shared values**: `addons/<addon>/values.yaml` in this repo. Your organization's
   preferences for the addon, the same on every cluster: whether CRDs are installed, baseline
   resource requests, and so on.
2. **Group values**: values for a group of clusters, chosen from a segment of the cluster's
   name: `addons/<addon>/values-<cloud>.yaml`, then `values-<env>.yaml`, in this repo. E.g.
   the DNS provider in `values-aws.yaml`, replica counts in `values-prd.yaml`.
3. **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo.
   Data assigned to a cluster, such as the DNS zones it may manage, or an exception, such as
   more memory on an unusually large cluster.

Layers 1 and 2 are **promoted through the rollout waves**: a change to `values-prd.yaml` passes
through `tst` and `stg` without effect, then reaches the production waves. Layer 3 is
**applied to that cluster only**, at its next promotion or a manual sync of its Application.

Rules:

- Put a value in the lowest layer it applies to: shared unless it differs by group, group
  unless it differs by cluster.
- Don't write values that can be derived from the cluster's name or `params.yaml` (cluster
  name, env, cloud, region, ...) into any values file. The ApplicationSet sets them, so a
  copy in a values file would only go stale.
- If a new addon version needs a new per-cluster value, merge the value to the inventory
  *before* that version is promoted.

## Addon Warehouses

Each addon has one Warehouse, named after the addon. Its Freight pairs everything that defines
the addon, so one promotion moves all of it together:

- **The upstream artifact**: a chart subscription (or an image or Git subscription for addons
  that aren't distributed as a chart). An addon kept entirely in this repo, such as
  `cluster-defaults`, has none: its Freight is just the commit below.
  - Prefer the chart's OCI location when upstream publishes one.
  - Always set a `semverConstraint`. Without one, Kargo selects pre-releases too. Constrain to
    the current major version (`^1.0.0`), so that a new major version needs a deliberate
    change.
- **This repo's shared values for the addon**: a Git subscription limited to the addon's
  folder:

  ```yaml
  includePaths:
  - addons/<addon>
  ```

  A commit that touches only other addons produces no new Freight for this addon. Per-cluster
  values are in the inventory repo, so they never produce Freight.

## Rollout waves

Every addon is rolled out through the same Stages, in this order:

```
            ┌→ prd.latam
            ├→ prd.apac
tst → stg ──┼→ prd.eu
            └→ prd.na → prd.gov
```

| Stage | Clusters (Target selector) | At once | Failures tolerated |
|---|---|---|---|
| `tst` | `env: tst` | 25% | 10% |
| `stg` | `env: stg` | 25% | 5% |
| `prd.<geo>` | `env: prd`, `geo: <geo>` | 10% | none |

- The four commercial production geos each take Freight from `stg`, so they can be promoted
  in parallel. Government clusters go last, once `prd.na` has the Freight.
- Each addon's Freight moves through the waves on its own: a cert-manager upgrade doesn't wait
  for, or carry, an external-dns change.
- A Stage may update only the Applications that name it in their
  `kargo.akuity.io/authorized-stage` annotation. The ApplicationSets derive that from the
  cluster's name: `tst` or `stg` for those environments, and `prd.<geo>` in production. Stage
  names and that annotation must change together.

### How a promotion works

On a real fleet, every Stage runs the same PromotionTask, `promote`, for each of its clusters.
(In simulation, `promote-sim` makes the same decisions but changes nothing.) The task works
out the addon from the Freight's Warehouse (they share the addon's name), looks up the addon in
the `addons` ConfigMap, and pins that cluster's `<cluster>.<addon>` Application to the
Freight's chart version and shared-values commit, by setting its `targetRevision`s with
`argocd-update`. Promotions write nothing to Git: see
[Why promotions set a revision](why-argocd-update.md). An addon with no chart in the
ConfigMap is kept entirely in this repo, and only its commit is pinned.

The ConfigMap repeats each addon's chart location from its Warehouse, because Kargo can't yet
read it from the Freight. [Future improvements](future-improvements.md) lists this and the
other upstream features that would simplify this repo.

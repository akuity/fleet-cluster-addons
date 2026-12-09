# Fleet Cluster Addons

A reference repository for managing Kubernetes **cluster addons** (cert-manager, external-dns,
ingress controllers, monitoring, policy engines, ...) across a fleet of clusters,
using **Kargo fleet management** and **Argo CD**.

This repository is prescriptive: it shows one recommended way to structure a fleet. Fork it
and adapt it to your own clusters and addons, but keep the conventions below. The tooling
depends on them.

To see it in action, start with the [Walkthrough](docs/walkthrough.md). To run promotions without
any clusters, use the [Simulation](sim/README.md).

## What this demonstrates

| Feature | Example |
|---|---|
| Fleet-wide addons, on every cluster | [cluster-defaults](addons/README.md) |
| Three layers of values: shared, group (cloud, env) and per-cluster | [cert-manager](addons/README.md#cert-manager) |
| Addons on one cloud only | [aws-load-balancer-controller, on AWS](#addons-on-some-clusters-only) |
| Optional addons, on clusters that opt in | [external-dns](#addons-on-some-clusters-only) |
| Manifests that differ by cloud | [cluster-defaults' StorageClass; cert-manager's ClusterIssuers](addons/README.md) |
| Upstream Helm charts, from OCI and HTTP repositories | [cert-manager (OCI), external-dns (HTTP)](#addon-warehouses) |
| Addons kept entirely in this repo, as plain YAML | [cluster-defaults](#addon-warehouses) |
| Rollout waves across the fleet, a share of each wave's clusters at a time | [`tst` → `stg` → `prd.<geo>`](#rollout-waves) |
| Promotions that pin a revision, without writing to Git | [every addon](docs/why-argocd-update.md) |
| Cluster-specific overrides, applied on merge without waiting for the waves | [cert-manager's memory overrides, in the inventory repo](#two-repositories) |
| Ordering within an addon | [cert-manager's ClusterIssuers after its chart](#ordering-within-an-addon) |


## Two repositories

The fleet is managed from two Git repositories, because fleet-wide changes and single-cluster
changes need different handling:

| Repository | Holds | How changes reach clusters |
|---|---|---|
| **`fleet-cluster-addons`** (this repo) | Shared addon settings and the Kargo pipeline | Promoted by Kargo, one rollout wave at a time |
| **`fleet-cluster-inventory`** | The list of clusters and their per-cluster settings | Applied on merge, to the one cluster affected |

The inventory is the companion
[`fleet-cluster-inventory`](https://github.com/akuity/fleet-cluster-inventory) repository. Its
README documents its conventions: cluster naming, `params.yaml`, per-cluster values and adding a
cluster.

[Why two repositories](docs/why-two-repos.md) explains the reasons, the consequences, and
what a single-repository layout could look like once two upstream features exist.

## Forking

The manifests in `setup/` point at the upstream repositories,
`https://github.com/akuity/fleet-cluster-addons.git` and
`https://github.com/akuity/fleet-cluster-inventory.git`. To run this in your own organization:

1. Fork both repositories.
2. Point `setup/` at your forks, and commit the result:

   ```sh
   hack/fork.sh https://github.com/<your-org>
   ```

   If your forks have other names or live elsewhere, give both full URLs instead:
   `hack/fork.sh <addons-repo-url> <inventory-repo-url>`. URLs must be HTTPS.
3. If your forks are private, give both Argo CD and Kargo read access to both repositories.

## Repository layout

```
.
├── addons/
│   ├── README.md                 # what each example addon demonstrates
│   └── <addon>/
│       ├── values.yaml           # organization-wide values for the addon, used on every cluster
│       ├── values-<group>.yaml   # optional: group values for one cloud or env (values-aws.yaml, values-prd.yaml)
│       ├── <manifests>/          # optional: extra manifests deployed with an upstream chart
│       └── common/, <cloud>/     # instead of an upstream chart: plain YAML kept in this repo
├── docs/                         # design notes and guides
├── hack/
│   ├── fork.sh                   # points manifests at your forks
│   └── seed-freight.sh           # creates Freight for older addon versions
├── sim/                          # runs promotions without Argo CD or clusters
└── setup/
    ├── argocd/
    │   ├── appproject.yaml       # the cluster-addons Argo CD project
    │   └── applicationsets/
    │       ├── README.md         # the structure all ApplicationSets share
    │       └── <addon>.yaml      # one ApplicationSet per addon: an Application per cluster
    └── kargo/
        ├── addons.yaml           # ConfigMap: what the PromotionTask needs to know per addon
        ├── project.yaml          # the cluster-addons Kargo Project
        ├── promotiontask.yaml    # how to promote any addon's Freight to one cluster
        ├── targetset.yaml        # turns the inventory into Kargo Targets
        ├── stages/
        │   └── <stage>.yaml      # one Stage per rollout wave
        └── warehouses/
            └── <addon>.yaml      # one Warehouse per addon, named after the addon
```

| Path | Purpose |
|---|---|
| `addons/<addon>/` | Everything this repo owns for an addon that applies fleet-wide. [`addons/README.md`](addons/README.md) explains what each example addon demonstrates. |
| `setup/argocd/` | Argo CD resources. Apply `appproject.yaml` before the ApplicationSets. |
| `setup/argocd/applicationsets/` | One ApplicationSet per addon, generating one Application per cluster in the inventory, named `<cluster>.<addon>`. |
| `setup/kargo/` | Kargo resources for the `cluster-addons` project. Apply them all with `kargo apply -R -f setup/kargo/`, which creates the Project first. |
| `setup/kargo/addons.yaml` | ConfigMap with each addon's chart location and the clouds it runs on, read by the PromotionTask. |
| `setup/kargo/promotiontask.yaml` | The one PromotionTask every Stage runs. |
| `setup/kargo/stages/` | One Stage per rollout wave, shared by all addons. |
| `setup/kargo/warehouses/` | One Warehouse per addon. |

`<addon>` is the same name everywhere: the `addons/` folder, the per-cluster folder in the
inventory, the ApplicationSet and the Warehouse (e.g. `cert-manager`).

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
through `tst` and `stg` without effect, then reaches production one wave at a time. Layer 3 is
**applied on merge**, to that cluster only.

Rules:

- Put a value in the lowest layer it applies to: shared unless it differs by group, group
  unless it differs by cluster.
- Don't write values that can be derived from the cluster's name or `params.yaml` (cluster
  name, env, cloud, region, ...) into any values file. The ApplicationSet sets them, so a
  copy in a values file would only go stale.
- If a new addon version needs a new per-cluster value, merge the value to the inventory
  *before* that version is promoted.

## Ordering within an addon

When parts of an addon must be applied in order, keep them in the addon's one Application and
order them with Argo CD sync waves (`argocd.argoproj.io/sync-wave`). Argo CD applies a wave
only once the previous one is healthy.

Example: cert-manager's ClusterIssuers (`addons/cert-manager/issuers/<cloud>/`) are in sync
wave 1, so they are applied only after the chart (wave 0) is healthy. Until cert-manager's
webhook is running, a ClusterIssuer would be rejected. Each cluster gets its own cloud's
issuers: the ApplicationSet picks the folder from the cluster's name. Because they are part of
the same Application and the same Freight, the chart and its issuers are always promoted
together.

## Addon Warehouses

Each addon has one Warehouse, named after the addon (`cert-manager`). Its Freight pairs
everything that defines the addon, so one promotion moves all of it together:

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

A new Warehouse finds only each addon's newest version. To also have older versions to promote
and roll back to, `hack/seed-freight.sh` creates Freight for them.

## One source per repository in each Application

An Argo CD Application may use a given Git repository in **at most one** of its sources.

Argo CD requires every source of the same repository in one Application to resolve to the same
commit ([argoproj/argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159)), and
Kargo's `argocd-update` step can't tell two sources of the same repository apart
([akuity/kargo#6614](https://github.com/akuity/kargo/issues/6614)). This is the reason the
inventory is a separate repository. See [Why two repositories](docs/why-two-repos.md).

Each addon Application therefore has these sources:

- **The upstream chart**, pinned by Kargo to the promoted version.
- **One `$values` source of this repo**, pinned by Kargo to the promoted commit. If the addon
  also has manifests in this repo, give the same source a `path` as well as `ref`: it then
  deploys those manifests and still provides `$values`.
- **One `$inventory` source of the inventory repo**, always at `main` and never pinned.

For plain YAML kept in this repo, such as `cluster-defaults`, use a single source of this repo
with `path: addons/<addon>`. It has no values, so it needs no `$values` or `$inventory`.

## Rollout waves

Every addon is rolled out through the same Stages, in this order:

```
tst → stg → prd.latam → prd.apac → prd.eu → prd.na → prd.gov
```

| Stage | Clusters (Target selector) | At once | Failures tolerated |
|---|---|---|---|
| `tst` | `env: tst` | 25% | 10% |
| `stg` | `env: stg` | 25% | 5% |
| `prd.<geo>` | `env: prd`, `geo: <geo>` | 10% | none |

- Production goes one geo at a time, smallest commercial geo first, government last.
- Each addon's Freight moves through the waves on its own: a cert-manager upgrade doesn't wait
  for, or carry, an external-dns change.
- A Stage may update only the Applications that name it in their
  `kargo.akuity.io/authorized-stage` annotation. The ApplicationSets derive that from the
  cluster's name: `tst` or `stg` for those environments, and `prd.<geo>` in production. Stage
  names and that annotation must change together.

### How a promotion works

Every Stage runs the same PromotionTask, `promote`, for each of its clusters. The task works
out the addon from the Freight's Warehouse (they share the addon's name), looks up the addon in
the `addons` ConfigMap, and pins that cluster's `<cluster>.<addon>` Application to the
Freight's chart version and shared-values commit, by setting its `targetRevision`s with
`argocd-update`. Promotions write nothing to Git: see
[Why promotions set a revision](docs/why-argocd-update.md). An addon with no chart in the ConfigMap is
kept entirely in this repo, and only its commit is pinned.

The ConfigMap repeats each addon's chart location from its Warehouse, because Kargo can't yet
read it from the Freight. [Future improvements](docs/future-improvements.md) lists this and the
other upstream features that would simplify this repo.

### Addons on some clusters only

An addon can run on only some clusters, such as the AWS Load Balancer Controller on AWS
clusters. Two things select those clusters, and they must agree:

- **Argo CD**: the addon's ApplicationSet creates Applications only for matching clusters, by
  globbing the inventory on the cluster's name (`clusters/*-aws-*/params.yaml`).
- **Kargo**: Stages are shared by all addons, so they still promote the addon's Freight to every
  cluster in the wave. `<addon>.clouds` in the `addons` ConfigMap tells the PromotionTask which
  clusters to skip; otherwise their promotions would fail looking for an Application that
  doesn't exist.

An **optional** addon, such as external-dns, runs only on clusters that opt in, with
`addon.<addon>: "true"` in their `params.yaml`. That key is the one source of truth, read by
both:

- **Argo CD**: the ApplicationSet's generator `selector` matches `addon.<addon>: "true"`.
- **Kargo**: the TargetSet turns the cluster's `addon.*` keys into its `addons` param, and
  `<addon>.optional: "true"` in the `addons` ConfigMap tells the PromotionTask to skip clusters
  whose `addons` don't include it.

Opting a cluster in or out is a change to the inventory only.

### Adding an addon to the waves

1. For an upstream chart, add it to the `addons` ConfigMap, spelled as its Application spells
   it: `<addon>.repoURL` (an OCI registry without `oci://`, or an `https://` Helm repository)
   and `<addon>.chart`. Add `<addon>.clouds` if it runs only on some clouds. An addon kept
   entirely in this repo needs no entry unless it sets `clouds`.
2. Add the addon's Warehouse to `requestedFreight` in every Stage.

## Kargo Targets

`setup/kargo/targetset.yaml` generates one Kargo Target per cluster folder in the inventory
repo. Each Target is named after its cluster, and carries the following labels and params:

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

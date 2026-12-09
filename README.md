# Fleet Cluster Addons

A reference repository for managing Kubernetes **cluster addons** (cert-manager, external-dns,
ingress controllers, monitoring, policy engines, ...) across a fleet of clusters,
using **Kargo fleet management** and **Argo CD**.

This repository is prescriptive: it shows one recommended way to structure a fleet. Fork it
and adapt it to your own clusters and addons, but keep the conventions below. The tooling
depends on them.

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
│   └── <addon>/
│       └── values.yaml           # organization-wide values for the addon, used on every cluster
├── docs/
│   └── why-two-repos.md
├── hack/
│   └── fork.sh                   # points setup/ at your forks
└── setup/
    ├── argocd/
    │   ├── appproject.yaml       # the cluster-addons Argo CD project
    │   └── applicationsets/
    │       └── <addon>.yaml      # one ApplicationSet per addon: an Application per cluster
    └── kargo/
        ├── project.yaml          # the cluster-addons Kargo Project
        ├── targetset.yaml        # turns the inventory into Kargo Targets
        └── warehouses/
            └── <addon>.yaml      # one Warehouse per addon, named after the addon
```

| Path | Purpose |
|---|---|
| `addons/<addon>/` | Everything this repo owns for an addon that applies fleet-wide. |
| `setup/argocd/` | Argo CD resources. Apply `appproject.yaml` before the ApplicationSets. |
| `setup/argocd/applicationsets/` | One ApplicationSet per addon, generating one Application per cluster in the inventory, named `<cluster>.<addon>`. |
| `setup/kargo/` | Kargo resources for the `cluster-addons` project. Apply `project.yaml` first, because it creates the namespace the others live in. |
| `setup/kargo/warehouses/` | One Warehouse per addon. |

`<addon>` is the same name everywhere: the `addons/` folder, the per-cluster folder in the
inventory, the ApplicationSet and the Warehouse (e.g. `cert-manager`).

## Addon values

Helm values for an addon come in two layers, applied in this order (later wins):

1. **Shared values**: `addons/<addon>/values.yaml` in this repo. Your organization's
   preferences for the addon, the same on every cluster: HA replica counts,
   PodDisruptionBudgets, whether CRDs are installed, resource requests, and so on. Changes are
   **promoted through the rollout waves**.
2. **Per-cluster values**: `clusters/<cluster>/<addon>/values.yaml` in the inventory repo.
   Only values that differ by cluster, such as a DNS zone, a cloud IAM role or a unique cluster
   ID. Most clusters have none for most addons, and the file is simply absent. Changes are
   **applied on merge**, to that cluster only.

Rules:

- Put a value in the shared file unless it truly differs per cluster.
- Don't write values that can be derived from the cluster's name or `params.yaml` (cluster
  name, env, cloud, region, ...) into per-cluster files. They are filled in automatically, so a
  copy in a values file would only go stale.
- If a new addon version needs a new per-cluster value, merge the value to the inventory
  *before* that version is promoted.

## Addon Warehouses

Each addon has one Warehouse, named after the addon (`cert-manager`). Its Freight pairs
everything that defines the addon, so one promotion moves all of it together:

- **The upstream artifact**: a chart subscription (or an image or Git subscription for addons
  that aren't distributed as a chart).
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

## One source per repository in each Application

An Argo CD Application may use a given Git repository in **at most one** of its sources.

Argo CD requires every source of the same repository in one Application to resolve to the same
commit ([argoproj/argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159)), and
Kargo's `argocd-update` step can't tell two sources of the same repository apart
([akuity/kargo#6614](https://github.com/akuity/kargo/issues/6614)). This is the reason the
inventory is a separate repository. See [Why two repositories](docs/why-two-repos.md).

Each addon Application therefore has these sources:

- **The upstream chart**, pinned by Kargo to the promoted version.
- **One `$values` source of this repo**, pinned by Kargo to the promoted commit.
- **One `$inventory` source of the inventory repo**, always at `main` and never pinned.

For a chart or manifests kept in this repo, use a single source of this repo, with shared
values files given as repo-root paths (`/addons/<addon>/values.yaml`). Argo CD reads a leading
`/` as the root of the repository.

## Kargo Targets

`setup/kargo/targetset.yaml` generates one Kargo Target per cluster folder in the inventory
repo. Each Target is named after its cluster, and carries the following labels and params:

| Attribute | Source | Label | Param |
|---|---|---|---|
| `cluster` | folder name | (the Target's name) | yes |
| `env` | name segment 1 | yes | yes |
| `cloud` | name segment 2 | yes | yes |
| `geo` | name segment 3 | yes | yes |
| `metro` | name segment 4 | yes | yes |
| `country` | `metro` up to the first `-` | yes | yes |
| `region` | `params.yaml` | no | yes |

- **Labels** are for *selecting* clusters, e.g. a Stage that targets `env: stg, geo: eu`.
- **Params** are for *using* cluster attributes during a promotion.

The TargetSet reads the cluster name from the second segment of the matched file's path
(`clusters/<cluster>/params.yaml`). If you move the inventory, update the TargetSet.

When you add a key to `params.yaml` that promotions need, add it to the TargetSet's
`params`. Add it to `labels` as well if Stages need to select clusters by it.

Adding a cluster is a change to the inventory repo only; see "Adding a cluster" in its
README.

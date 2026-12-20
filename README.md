# Fleet Cluster Addons

A reference repository for managing Kubernetes cluster addons (cert-manager, external-dns,
ingress controllers, monitoring, policy engines, ...) across a fleet of clusters,
using Kargo fleet management and Argo CD.

This repository is prescriptive: it shows one recommended way to structure a fleet. Fork it
and adapt it to your own clusters and addons, but keep its [conventions](docs/conventions.md).
The tooling depends on them.

To see it in action without any clusters, follow [Getting started](#getting-started), then the
[Walkthrough](docs/walkthrough.md).

## What this demonstrates

- **Rollout waves across a fleet of 400 clusters:** every change goes `tst` → `stg` →
  production by geo, a share of each wave's clusters at a time. See
  [Rollout waves](docs/conventions.md#rollout-waves).
- **Clusters as Kargo Targets, selected by label:** an inventory of clusters becomes one Target
  per cluster, and each Stage picks its clusters by label. See
  [Targets](docs/walkthrough.md#1-targets-how-stages-select-clusters) in the walkthrough.
- **Fleet-wide and per-cluster changes, handled differently:** shared settings are promoted
  through the waves, while a per-cluster override reaches only its cluster, without a rollout. See
  [Two repositories](#two-repositories).
- **Common addon patterns:** addons on every cluster, on one cloud only, or on clusters that opt
  in; upstream charts or plain YAML; values and manifests that vary by cloud and environment.
  See [Example addons](addons/README.md).

## Two repositories

The fleet is managed from two Git repositories, because fleet-wide changes and single-cluster
changes need different handling:

| Repository | Holds | How changes reach clusters |
|---|---|---|
| **`fleet-cluster-addons`** (this repo) | Shared addon settings and the Kargo pipeline | Promoted by Kargo, through the rollout waves |
| **`fleet-cluster-inventory`** | The list of clusters and their per-cluster settings | Applied to the one cluster affected, at its next promotion or a manual sync |

The inventory is the companion
[`fleet-cluster-inventory`](https://github.com/akuity/fleet-cluster-inventory) repository. Its
README documents its conventions: cluster naming, `params.yaml`, per-cluster values and adding a
cluster.

Kargo and Argo CD both read the list of clusters from the inventory, from the same
`clusters/<cluster>/params.yaml` files, so adding a cluster there is all it takes to enroll it:

- **Kargo:** the [TargetSet](setup/kargo/targetset.yaml) generates one Target per cluster, which
  the Stages select by label. See [Kargo Targets](docs/conventions.md#kargo-targets), and the
  [walkthrough](docs/walkthrough.md#1-targets-how-stages-select-clusters) for them in the UI.
- **Argo CD:** each addon's ApplicationSet generates one Application per cluster, which Kargo
  updates on promotion. For an addon with an upstream chart, its sources are the chart, this
  repo's values at the promoted commit, and the inventory's per-cluster values at `main`. See
  [ApplicationSets](setup/argocd/applicationsets/README.md) for the structure they all share.

[Why two repositories](docs/why-two-repos.md) explains the reasons, the consequences, and
what a single-repository layout could look like once two upstream features exist.

## Getting started

Out of the box, the fleet runs in [simulation mode](docs/simulation.md). Kargo runs every
promotion, wave by wave and cluster by cluster, but nothing is deployed, so you need no Argo CD
and no clusters. You need the `kargo` CLI logged in to a Kargo Enterprise instance.

1. **Apply the Kargo resources.** The Stages run `promote-sim`, which records what each
   promotion would change instead of updating Argo CD:

   ```sh
   kargo apply -R -f setup/kargo/
   ```
2. **Create Freight for older versions.** The Warehouses find only each addon's newest
   version. The [Walkthrough](docs/walkthrough.md) promotes an older version and then a newer
   one, so create Freight for the three versions before each addon's newest:

   ```sh
   hack/seed-freight.sh
   ```

   It needs `git`, `curl` and `jq`.

Then follow the [Walkthrough](docs/walkthrough.md) to promote a change across the fleet.

This runs against the public upstream repositories. To merge and promote your own changes,
[fork both repositories](#forking) first. To deploy to real clusters with Argo CD, see
[Running on a real fleet](docs/real-fleet.md).

## Forking

The manifests in `setup/` point at the upstream repositories,
`https://github.com/akuity/fleet-cluster-addons.git` and
`https://github.com/akuity/fleet-cluster-inventory.git`. Fork both, then point the manifests at
your forks and commit the result:

```sh
hack/fork.sh https://github.com/<your-org>
```

If your forks have other names or live elsewhere, give both full URLs instead:
`hack/fork.sh <addons-repo-url> <inventory-repo-url>`. URLs must be HTTPS. If your forks are
private, give Kargo, and on a real fleet Argo CD, read access to both repositories.

## Repository layout

```
.
├── addons/
│   ├── README.md                 # what each example addon demonstrates
│   └── <addon>/
│       ├── values.yaml           # for an upstream chart: organization-wide values, used on every cluster
│       ├── values-<group>.yaml   # optional: group values for one cloud or env (values-aws.yaml, values-prd.yaml)
│       ├── common/               # optional: manifests deployed to every cluster
│       └── <cloud>/              # optional: manifests deployed only to that cloud's clusters (aws/, gcp/, azure/)
├── docs/                         # design notes and guides
├── hack/
│   ├── fork.sh                   # points manifests at your forks
│   └── seed-freight.sh           # creates Freight for older addon versions
└── setup/
    ├── argocd/
    │   ├── appproject.yaml       # the cluster-addons Argo CD project
    │   └── applicationsets/
    │       ├── README.md         # the structure all ApplicationSets share
    │       └── <addon>.yaml      # one ApplicationSet per addon: an Application per cluster
    └── kargo/
        ├── addons.yaml           # ConfigMap: what the PromotionTask needs to know per addon
        ├── project.yaml          # the cluster-addons Kargo Project
        ├── promotiontask.yaml    # promote: how to promote any addon's Freight to one cluster
        ├── promotiontask-sim.yaml # promote-sim: the same, simulated; the Stages' default
        ├── simulation.yaml       # ConfigMap: simulation settings
        ├── targetset.yaml        # turns the inventory into Kargo Targets
        ├── stages/
        │   └── <stage>.yaml      # one Stage per rollout wave
        └── warehouses/
            └── <addon>.yaml      # one Warehouse per addon, named after the addon
```

`<addon>` is the same name everywhere: the `addons/` folder, the per-cluster folder in the
inventory, the ApplicationSet and the Warehouse (e.g. `cert-manager`). Each Application is
named `<cluster>.<addon>`. [`addons/README.md`](addons/README.md) explains what each example
addon demonstrates.

## Documentation

| Page | Read it to |
|---|---|
| [Walkthrough](docs/walkthrough.md) | See Targets in the Kargo UI, and promote changes through the waves |
| [Conventions](docs/conventions.md) | Learn the rules the tooling depends on: Targets, values, Warehouses and rollout waves |
| [Adding an addon](docs/adding-an-addon.md) | Add your own addon, in every place it needs to be |
| [Example addons](addons/README.md) | Pick the example closest to the addon you're adding |
| [ApplicationSets](setup/argocd/applicationsets/README.md) | Understand the Applications that Argo CD generates for each cluster |
| [Simulation](docs/simulation.md) | See what simulation mode exercises, and make clusters fail |
| [Running on a real fleet](docs/real-fleet.md) | Switch from simulation to deploying with Argo CD |
| [Why two repositories](docs/why-two-repos.md) | Understand why per-cluster settings live in the inventory |
| [Why promotions set a revision](docs/why-argocd-update.md) | Understand why promotions don't write to Git |
| [Future improvements](docs/future-improvements.md) | See which upstream features would simplify this repo |

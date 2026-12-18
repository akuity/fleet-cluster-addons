# Walkthrough

The first example introduces Targets in the Kargo UI. The others promote an addon's Freight
through the waves. They assume you've followed [Getting started](../README.md#getting-started),
including `hack/seed-freight.sh`, so each addon has older versions to promote and roll back
to. All of them work on the upstream repositories, with no fork.

> [!NOTE]
> In simulation there are no Applications, so skip the `kubectl get applications` commands.
> Each Promotion's step outputs show what it would have set instead.

**Contents**

1. [Targets: how Stages select clusters](#1-targets-how-stages-select-clusters)
2. [A simple promotion, wave by wave (cluster-defaults)](#2-a-simple-promotion-wave-by-wave-cluster-defaults)
3. [A chart upgrade and rollback (cert-manager)](#3-a-chart-upgrade-and-rollback-cert-manager)

## 1. Targets: how Stages select clusters

A Target is something a Stage promotes to. Kargo gives every Target labels and params, and
lets a Stage select its Targets by label. What a Target represents, and which labels and params
it carries, is up to you. This section shows Kargo's part, and points out where the rest is
this example's convention.

In this example, each Target is one cluster. The `cluster-addons` TargetSet
([`setup/kargo/targetset.yaml`](../setup/kargo/targetset.yaml)) generates one from every
`clusters/<cluster>/params.yaml` in the inventory repo, so adding a cluster folder there adds a
Target. Open the project's **Targets** page in the Kargo UI to see all 400 of them.

### Labels organize Targets

Targets can carry any labels. The UI's Labels panel counts Targets by each label value, and its
search box takes a label selector.

This example's labels come from its naming convention for clusters,
`<env>-<cloud>-<geo>-<country>-<city>-<id>`: the TargetSet labels each Target `env`, `cloud`,
`geo`, `country` and `city`, from its cluster's name. In the List view, `env=prd,geo=eu` finds
the 80 production clusters in Europe:

![The Targets list filtered by env=prd,geo=eu, showing 80 Targets](images/targets-selector.png)

### Stages select Targets by label

A Stage doesn't list its Targets. It selects them with a label selector, like the search above:

```yaml
# setup/kargo/stages/prd.eu.yaml
targets:
  selectors:
  - matchLabels:
      env: prd
      geo: eu
```

So `prd.eu` governs the 80 Targets above, and a new cluster joins its Stage as soon as its
Target exists. Group by **Stage** to see each Stage's Targets, and how far each Stage has got
with its Freight:

![The Targets page grouped by Stage, with one card per Stage](images/targets-by-stage.png)

This example's rollout waves are one Stage per environment, and one per geo in production. See
[Rollout waves](conventions.md#rollout-waves) for their order and pace.

### Params carry what a promotion needs

A Target's params are free-form values that promotion steps read as `target.params.<key>`, and
its name is `target.name`. Expand a Target in the List view to see its params, and the Freight
each of its Stages has promoted to it:

![One Target expanded, showing its Stage, Freight and params](images/target-params.png)

The keys are this example's, set by the TargetSet: see
[Kargo Targets](conventions.md#kargo-targets) for each one. The promote task reads `cloud` and
`addons` to skip clusters that don't run the addon, and `target.name` to find the cluster's
`<cluster>.<addon>` Application.

## 2. A simple promotion, wave by wave (cluster-defaults)

The simplest addon: plain YAML kept in this repo, so its Freight is a single commit and its
Application has one source of this repo. Its last four commits are each a piece of Freight,
aliased by `hack/seed-freight.sh` with the addon's version number:

| Alias | Commit | What it changes |
|---|---|---|
| `cluster-defaults-v2` | Make cluster-defaults plain YAML | The baseline: three PriorityClasses, and an `ssd` StorageClass per cloud |
| `cluster-defaults-v3` | add tenant-batch PriorityClass | A fourth PriorityClass, on every cluster |
| `cluster-defaults-v4` | raise gp3 IOPS and throughput on AWS | The `ssd` StorageClass, on AWS clusters only |
| `cluster-defaults-v5` | add ssd-retain StorageClass on every cloud | A second StorageClass, on every cluster |

The numbers count the addon's commits from its first, which is too old to promote, so they
stay the same as new commits arrive. List them with:

```sh
kargo get freight --project=cluster-addons --warehouse=cluster-defaults
```

Or choose `cluster-defaults` in the Kargo UI's Freight timeline, at the top of the project page.
`terrific-whale` is that first commit, from before the addon was plain YAML:

![The Freight timeline for cluster-defaults, from cluster-defaults-v5 to cluster-defaults-v2](images/cluster-defaults-freight.png)

The example promotes v2 to set a baseline, then v3 as the change.

### Promote v2 to `tst`

```sh
kargo promote --project=cluster-addons --freight-alias=cluster-defaults-v2 --stage=tst
```

The `tst` Stage selects its 24 Targets and starts a rollout, six clusters at a time. For each
cluster, the promote task pins the `<cluster>.cluster-defaults` Application to the Freight's
commit (see [How a promotion works](conventions.md#how-a-promotion-works)), and Argo CD syncs it.
In the Kargo UI, open the `tst` Stage and its Promotions tab to follow the rollout, one square
per cluster:

![The tst rollout of cluster-defaults-v2, running, with 4 of 24 Promotions done](images/rollout-running.png)

If more clusters fail than the Stage allows, the rollout stops, and clusters not yet reached
keep their previous revision.

Each square is one cluster's Promotion. Open one to see its steps. In simulation, the
`compose-output` step records what the real task would set: the Application, chart version and
values commit.

![One cluster's Promotion, with the promote-sim task's recorded output](images/promotion-steps.png)

On a real fleet, each Application follows `main` until this first promotion pins it. From then
on, a merge changes nothing until it's promoted.

### Promote v3, the change

```sh
kargo promote --project=cluster-addons --freight-alias=cluster-defaults-v3 --stage=tst
```

The same rollout runs again, and each Application syncs to v3's commit, which creates the
`tenant-batch` PriorityClass.

To roll back, promote `cluster-defaults-v2` to `tst` again. To see a change that reaches only
some clusters, promote `cluster-defaults-v4`: it changes the `ssd` StorageClass on AWS
clusters, and Argo CD finds nothing to change on GCP and Azure clusters.

### Promote to the next waves

Each later Stage takes Freight only from the one before it, so the same Freight moves on once
`tst` has it:

```sh
kargo promote --project=cluster-addons --freight-alias=cluster-defaults-v3 --downstream-from=tst
```

That promotes to `stg`. Then `--downstream-from=stg` promotes to all four commercial production
waves at once: `prd.latam`, `prd.apac`, `prd.eu` and `prd.na`. To go one geo at a time
instead, use `--stage=prd.<geo>`. Once `prd.na` has the Freight, `--downstream-from=prd.na`
promotes to `prd.gov`.

![The pipeline with prd.apac, prd.eu, prd.latam and prd.na promoting at once, and prd.gov waiting](images/prd-waves-parallel.png)

### Your own change

With your own [fork](../README.md#forking), merge a change under `addons/cluster-defaults` to
`main`. The `cluster-defaults` Warehouse watches that folder, sees the commit, and makes it a
new piece of Freight, which you promote the same way.

## 3. A chart upgrade and rollback (cert-manager)

An addon with an upstream chart. Its Freight has two parts: the chart version and a commit of
`addons/cert-manager` (shared and group values, and the ClusterIssuers).

```sh
kubectl get applications -n argocd -l addon=cert-manager,env=tst \
  -o custom-columns='NAME:.metadata.name,CHART:.spec.sources[0].targetRevision,VALUES:.spec.sources[1].targetRevision'
```

```
NAME                                     CHART     VALUES
tst-aws-apac-au-sydney-001.cert-manager  v1.21.3   main
...
```

Promote it as in example 2: an older version first, then the newest to see an upgrade, or the
older one again to roll back:

```sh
kargo get freight --project=cluster-addons --warehouse=cert-manager
kargo promote --project=cluster-addons --freight-alias=<alias> --stage=tst
```

The difference is in the `promote` task: it finds cert-manager's chart in the `addons`
ConfigMap, so `argocd-update` sets both sources, the chart source to the Freight's version and
the values source to its commit.

Each addon is promoted on its own: cert-manager's Freight and cluster-defaults' move through the
waves independently.

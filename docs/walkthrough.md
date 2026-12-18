# Walkthrough

Each example follows one change from Git to the fleet. They assume you've followed
[Getting started](../README.md#getting-started), including `hack/seed-freight.sh`, so there are
older versions to promote and roll back to.

In simulation there are no Applications, so skip the `kubectl get applications` commands. Each
Promotion's step outputs show what it would have set instead. Example 1 merges a change, so it
needs your own [fork](../README.md#forking). Example 2 promotes existing Freight and works on
the upstream repositories.

The fleet, from the inventory repo:

| Stage | Clusters | At a time (`maxConcurrent`) |
|---|---|---|
| `tst` | 24 | 25% |
| `stg` | 56 | 25% |
| `prd.latam` | 40 | 10% |
| `prd.apac` | 64 | 10% |
| `prd.eu` | 80 | 10% |
| `prd.na` | 112 | 10% |
| `prd.gov` | 24 | 10% |

## 1. A change to cluster-defaults

The simplest addon: plain YAML kept in this repo, so its Freight is a single commit and its
Application has one source of this repo. The change: add a `batch` PriorityClass, below
`tenant-default`, for batch jobs.

### Before the change

The cluster-defaults ApplicationSet has already created one Application per cluster,
`<cluster>.cluster-defaults`, at `main` of this repo, the revision in its template.

```sh
kubectl get applications -n argocd -l addon=cluster-defaults,env=tst \
  -o custom-columns='NAME:.metadata.name,REVISION:.spec.sources[0].targetRevision'
```

```
NAME                                         REVISION
tst-aws-apac-au-sydney-001.cluster-defaults  main
tst-aws-apac-in-mumbai-001.cluster-defaults  main
...
```

Until Kargo first promotes to a cluster, its Application follows `main`, so a merge reaches
it directly. Promote the current Freight to every wave once when the fleet is set up. From then
on each revision is a commit SHA, and a merge changes nothing until it's promoted.

### Make the change

Add the class to `addons/cluster-defaults/common/priorityclasses.yaml` and merge it to `main`:

```yaml
---
apiVersion: scheduling.k8s.io/v1
kind: PriorityClass
metadata:
  name: batch
value: 100
description: Batch jobs that can wait for capacity.
```

The `cluster-defaults` Warehouse watches `addons/cluster-defaults`, sees the commit, and makes
it a new piece of Freight:

```sh
kargo get freight --project=cluster-addons --warehouse=cluster-defaults
```

Note its alias (e.g. `wonky-wombat`).

### Promote to `tst`

```sh
kargo promote --project=cluster-addons --freight-alias=wonky-wombat --stage=tst
```

The `tst` Stage selects its 24 clusters (Targets with `env: tst`) and starts a rollout, six
clusters at a time. For each cluster, the `promote` task (or `promote-sim`, in simulation):

1. works out the addon from the Freight's Warehouse: `cluster-defaults`;
2. finds no chart for it in the `addons` ConfigMap, so it's kept entirely in this repo;
3. runs `argocd-update` on `<cluster>.cluster-defaults`, setting the source's `targetRevision`
   to the Freight's commit.

Argo CD syncs each Application to that commit, which creates the `batch` PriorityClass. Nothing
is committed to Git (see [Why promotions set a revision](why-argocd-update.md)). In the Kargo
UI, the `tst` Stage shows the rollout's progress per cluster.

If more clusters fail than `maxFailures` allows (10% in `tst`), the rollout stops, and clusters
not yet reached keep their previous revision.

### Promote to the next waves

Each later Stage takes Freight only from the one before it, so the same Freight moves on once
`tst` has it:

```sh
kargo promote --project=cluster-addons --freight-alias=wonky-wombat --downstream-from=tst
```

That promotes to `stg`. Then `--downstream-from=stg` promotes to all four commercial production
waves at once: `prd.latam`, `prd.apac`, `prd.eu` and `prd.na`. To go one geo at a time
instead, use `--stage=prd.<geo>`. Once `prd.na` has the Freight, `--downstream-from=prd.na`
promotes to `prd.gov`. Production waves go 10% of their clusters at a time and stop at the
first failure (`maxFailures: 0`).

## 2. Promoting cert-manager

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

Promote it as in example 1, starting from its Freight. Pick an older version, then promote
the newest to see an upgrade, or the older one again to roll back:

```sh
kargo get freight --project=cluster-addons --warehouse=cert-manager
kargo promote --project=cluster-addons --freight-alias=<alias> --stage=tst
```

The difference is in the `promote` task: it finds cert-manager's chart in the `addons`
ConfigMap, so `argocd-update` sets both sources, the chart source to the Freight's version and
the values source to its commit.

Each addon is promoted on its own: cert-manager's Freight and cluster-defaults' move through the
waves independently.

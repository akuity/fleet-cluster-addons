# ApplicationSets

One ApplicationSet per addon, named after the addon. Each generates one Application per cluster
that runs the addon, named `<cluster>.<addon>`. They all share the structure below; an addon's
YAML only comments on what's specific to it.

## Generator

A Git files generator over the inventory repo: `clusters/*/params.yaml`, the same files the
Kargo TargetSet reads. `.path.basename` is the cluster's name, and `params.yaml`'s keys (such as
`.region`) are available as parameters.

An addon that runs on only some clusters narrows the glob on the cluster's name, for example
`clusters/*-aws-*/params.yaml`. An optional addon instead adds a generator `selector` on the
cluster's opt-in key, `addon.<addon>: "true"`. Either way, the promote task must skip the same
clusters: see `<addon>.clouds` and `<addon>.optional` in `setup/kargo/addons.yaml`. Stages
promote every addon to every cluster in their wave, so without this, promotions would fail on
clusters that have no Application for the addon.

## Labels and annotation

- **Labels** `env`, `cloud`, `geo`, `country` and `city` are the segments of the cluster's name,
  plus `addon`. They're for finding Applications, e.g. in the Argo CD UI.
- **`kargo.akuity.io/authorized-stage`** names the one Kargo Stage allowed to update the
  Application: `tst`, `stg`, or `prd.<geo>`. It must match the Stage names in
  `setup/kargo/stages/`.

## Sources

| # | Source | Revision |
|---|---|---|
| 1 | The upstream chart | Pinned by Kargo to the promoted version |
| 2 | This repo, `ref: values` (`$values`) | Pinned by Kargo to the promoted commit |
| 3 | The inventory repo, `ref: inventory` (`$inventory`) | Always `main`, never pinned: a per-cluster edit reaches only that cluster, at its next sync |

Each repository is used by at most one source. Argo CD resolves every source of a repository
to the same commit, and Kargo's `argocd-update` can't tell two of them apart, which is also why
the inventory is a separate repository (see
[Why two repositories](../../../docs/why-two-repos.md)).

- **Values files**, later wins: `$values/addons/<addon>/values.yaml`, then
  `values-<cloud>.yaml` and `values-<env>.yaml` (from the cluster's name), then
  `$inventory/clusters/<cluster>/<addon>/values.yaml`. See
  [Addon values](../../../docs/conventions.md#addon-values) for what goes in each.
  `ignoreMissingValueFiles` is set because most addons have no file for most clouds,
  environments and clusters.
- **Template `targetRevision`s** for sources 1 and 2 are only used when an Application is
  created, e.g. for a new cluster, until its Stage is next promoted. Kargo sets them from then
  on.
- **An addon with manifests in this repo** gives source 2 `path: addons/<addon>` as well as
  `ref`, so the same source deploys them. Its directory `include`, `{common/*,<cloud>/*}`,
  deploys `common/` everywhere and `<cloud>/` on that cloud's clusters, never the values files.
- **An addon of plain YAML kept in this repo** (`cluster-defaults`) has only source 2, with the
  same `path` and `include` and no `ref`. It has no values, so no source 3 either.

## Kargo owns the revisions

`ignoreApplicationDifferences` stops the ApplicationSet from reverting the revisions Kargo sets
on sources 1 and 2.

**Caution:** when anything else in the `sources` list changes, Argo CD replaces the whole list.
Editing a template's sources (e.g. adding a values file) resets every Application to the
template's `targetRevision`s until each Stage is promoted again. Update them to the latest
promoted values in the same change.

## Sync

No ApplicationSet turns on automated sync. An Application syncs only when Kargo promotes to it,
or when you sync it by hand. A new Application stays OutOfSync until its Stage's next
promotion.

- **A per-cluster change**, in the inventory repo, reaches its cluster at the next sync of
  that cluster's Application. To apply it now, sync `<cluster>.<addon>` by hand. Otherwise the
  next promotion of the addon to that cluster deploys it along with the Freight.
- **Kargo's sync doesn't prune.** `argocd-update` starts a sync with the Application's
  `syncOptions` and `retry`, but without pruning, so a resource removed from an addon stays on
  the cluster until you sync with prune.
- **No self-heal.** Drift on a cluster stays until the next sync.

## Deletion

Every Application has the `Delete=confirm` sync option, and the ApplicationSets set
`preserveResourcesOnDeletion: false`. When an Application is deleted, it waits, marked
Deleting, until someone confirms. Then Argo CD uninstalls its addon from the cluster.

That covers every way an Application can go away: removing a cluster from the inventory,
narrowing a generator's glob or selector, or deleting the ApplicationSet. Before anything is
uninstalled, you can see which Applications are about to go. If that wasn't the intent, revert
the change instead of confirming.

To confirm, use the CLI, for example for every cert-manager Application on GCP:

```sh
argocd app list -l addon=cert-manager,cloud=gcp -o name | xargs -n1 argocd app confirm-deletion
```

> [!NOTE]
> Argo CD 3.4 added `Delete=confirm` as an Application-level option. Until v3.7.0, the UI's
> **Confirm Deletion** button fails for an Application that its ApplicationSet no longer
> generates ([argoproj/argo-cd#30202](https://github.com/argoproj/argo-cd/issues/30202)).
> Confirm with the CLI instead. The UI fix is coming in v3.7.0.

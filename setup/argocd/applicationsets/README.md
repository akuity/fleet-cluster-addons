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
| 3 | The inventory repo, `ref: inventory` (`$inventory`) | Always `main`, never pinned: a per-cluster edit reaches only that cluster, on merge |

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

## Deletion

`preserveResourcesOnDeletion: true`: removing a cluster from the inventory deletes its
Applications but leaves the addons running on the cluster. Uninstalling an addon should be
deliberate, not a side effect of editing the inventory.

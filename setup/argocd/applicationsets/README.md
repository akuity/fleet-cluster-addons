# ApplicationSets

One ApplicationSet per addon, named after the addon. Each generates one Application per cluster
that runs the addon, named `<cluster>.<addon>`. They all share the structure below; an addon's
YAML only comments on what's specific to it.

## Generator

A Git files generator over the inventory repo: `clusters/*/params.yaml`, the same files the
Kargo TargetSet reads. `.path.basename` is the cluster's name, and `params.yaml`'s keys (such as
`.region`) are available as parameters.

An addon that runs on only some clusters narrows the glob on the cluster's name, for example
`clusters/*-aws-*/params.yaml`. The promote task must skip the same clusters: see
`<addon>.clouds` in `setup/kargo/addons.yaml`.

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

- **Values files**, later wins: `$values/addons/<addon>/values.yaml`, then
  `$values/addons/<addon>/values-<env>.yaml` (env from the cluster's name), then
  `$inventory/clusters/<cluster>/<addon>/values.yaml`. `ignoreMissingValueFiles` is set because
  most addons have no file for most environments and clusters.
- **Template `targetRevision`s** for sources 1 and 2 are only used when an Application is
  created, e.g. for a new cluster, until its Stage is next promoted. Kargo sets them from then
  on.
- **An addon with manifests in this repo** gives source 2 a `path` as well as `ref`, so the same
  source deploys them. A second source of this repo would break Kargo promotions.
- **An addon whose chart is kept in this repo** (`cluster-defaults`) has no source 1, and
  source 2 is the chart itself: `path: addons/<addon>`, no `ref`, and values files relative to
  the chart.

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

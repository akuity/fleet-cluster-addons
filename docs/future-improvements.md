# Future improvements

Parts of this repo work around features that Argo CD and Kargo don't have yet. This page lists
them, the workaround used today, and what would get simpler.

| Missing feature | Workaround today | Once it exists |
|---|---|---|
| [akuity/kargo#7667](https://github.com/akuity/kargo/issues/7667): read a Freight's artifacts without knowing their URLs | The `addons` ConfigMap repeats each addon's chart location | The ConfigMap's chart settings go away |
| [akuity/kargo#6614](https://github.com/akuity/kargo/issues/6614): select Application sources by name | The PromotionTask must spell each source's `repoURL` (and `chart`) exactly as the Application does | Sources are selected by name; no URLs in the PromotionTask |
| [argoproj/argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159): one repository at different revisions in one Application | Per-cluster values live in a second repository | With #6614 as well, the inventory can move back into this repo |
| Kargo Enterprise: sharded Targets | One central Argo CD manages every cluster | Clusters in one Stage can be managed by different Argo CDs, e.g. one per cluster |

## Why the `addons` ConfigMap exists ([kargo#7667](https://github.com/akuity/kargo/issues/7667))

One PromotionTask, `promote`, serves every addon. It knows which addon it is promoting from
the Freight's Warehouse (`ctx.targetFreight.origin.name`), but not where that addon's chart
comes from. Kargo can only look up a chart in Freight by its URL: `chartFrom(repoURL, ...)`. So
the URL has to come from somewhere other than the Warehouse, and `setup/kargo/addons.yaml`
repeats it for each addon. It must be kept in sync with the addon's Warehouse and ApplicationSet
by hand.

kargo#7667 proposes a `freight(name)` function that returns a Freight's charts, images and
commits, URLs included. The task could then read everything from the Freight it is promoting,
and the ConfigMap's `<addon>.repoURL` and `<addon>.chart` settings would no longer be needed.

`<addon>.clouds` would stay. It isn't about the Freight: it says which clusters have the addon
at all (see "Addons on some clusters only" in the README).

## Selecting sources by name ([kargo#6614](https://github.com/akuity/kargo/issues/6614))

`argocd-update` finds the Application source to update by comparing `repoURL` and `chart`, so
the PromotionTask has to spell both exactly as the Application does. For an OCI chart that
differs from how Kargo names it (`quay.io/jetstack/charts` plus `cert-manager`, versus
`oci://quay.io/jetstack/charts/cert-manager`), which is why the task builds the `chartFrom` URL
from two parts.

kargo#6614 proposes letting a source update select its source by the Argo CD source `name`
instead. With both Kargo changes, the PromotionTask needs no URLs at all.

> **Not valid today.** This shows the proposed behavior of kargo#7667 and kargo#6614.
> `freight()` doesn't exist, `argocd-update` has no `name` field, and the final syntax may
> differ.

The ApplicationSets name their sources:

```yaml
sources:
- name: chart
  repoURL: quay.io/jetstack/charts
  chart: cert-manager
  # ...
- name: values
  repoURL: https://github.com/akuity/fleet-cluster-addons.git
  ref: values
  # ...
```

And the PromotionTask reads the versions from the Freight:

```yaml
steps:
- uses: argocd-update
  if: ${{ vars.clouds == "" || target.params.cloud in split(vars.clouds, ",") }}
  config:
    apps:
    - name: ${{ target.name }}.${{ vars.addon }}
      sources:
      - name: chart                                                           # kargo#6614
        desiredRevision: ${{ first(freight(ctx.targetFreight.name).charts).version }}  # kargo#7667
        updateTargetRevision: true
      - name: values
        desiredRevision: ${{ first(freight(ctx.targetFreight.name).commits).id }}
        updateTargetRevision: true
```

The `addons` ConfigMap would hold only `<addon>.clouds`.

## More than one Argo CD (sharded Targets)

This repo assumes one central Argo CD, which has every cluster registered and holds every
addon Application. Kargo updates those Applications directly (see
[Why promotions set a revision](why-argocd-update.md)), so it must reach the Argo CD that
manages each cluster.

Kargo shards by Stage: a Stage's promotions run on the controller of the Stage's shard, which
talks to one Argo CD. Every cluster in a Stage must therefore be managed by the same Argo CD.

- **Production vs. non-production Argo CDs** should already work, though this repo doesn't show
  it. No Stage here mixes environments, so `tst` and `stg` can be on one shard and the `prd.*`
  Stages on another, each with its own Argo CD. Each Argo CD gets the ApplicationSets with the
  generator glob narrowed to its environments (`clusters/prd-*/params.yaml`).
- **An Argo CD per cluster**, or per region within a wave, needs each Target to name its own
  shard, which Kargo can't do yet. Then the TargetSet could set the shard from `params.yaml`,
  each cluster's Argo CD would run the same ApplicationSets narrowed to itself, and the Stages
  and promote task would stay as they are.

## One repository instead of two ([argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159) and [kargo#6614](https://github.com/akuity/kargo/issues/6614))

Per-cluster values are in a second repository because an Argo CD Application can't read one
repository at two revisions: shared values at the promoted commit and per-cluster values at
`main`. Kargo also can't tell two sources of the same repository apart, which kargo#6614 fixes.

With both fixed, the inventory can move back into this repository.
[Why two repositories](why-two-repos.md#the-future-one-repository) shows what that would look
like, and why you might keep two repositories anyway.

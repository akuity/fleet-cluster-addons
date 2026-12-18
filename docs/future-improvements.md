# Future improvements

Parts of this repo work around features that Argo CD and Kargo don't have yet. Each one would
make something simpler:

| Missing feature | Workaround today | Once it exists |
|---|---|---|
| [akuity/kargo#7667](https://github.com/akuity/kargo/issues/7667): read a Freight's artifacts without knowing their URLs | The `addons` ConfigMap repeats each addon's chart location | The ConfigMap's chart settings go away |
| [akuity/kargo#6614](https://github.com/akuity/kargo/issues/6614): select Application sources by name | The PromotionTask must spell each source's `repoURL` (and `chart`) exactly as the Application does | Sources are selected by name; no URLs in the PromotionTask |
| [argoproj/argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159): one repository at different revisions in one Application | Per-cluster values live in a second repository | With #6614 as well, the inventory can move back into this repo |
| Sharded Targets | One central Argo CD manages every cluster | Clusters in one Stage can be managed by different Argo CDs, e.g. one per cluster |
| Steps before and after a Stage's rollout | Approval is promoting each Stage by hand; notifications come from Kargo events, not the pipeline | A Stage can wait for an approval before its first cluster and notify once after its last |
| Skip a Target's promotion | A cluster without the addon runs the promotion with every step skipped, so Kargo records the addon's Freight as promoted there | Such clusters are skipped, and Kargo shows Freight only on clusters that have the addon |
| Per-Target verification | A cluster counts as done when its Application has synced; verification runs once per Stage, after the rollout | Each cluster is verified before it counts toward the rollout, so a bad version stops after a few clusters |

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
at all (see [Generator](../setup/argocd/applicationsets/README.md#generator) in the
ApplicationSets README).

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
  if: ${{ vars.enabled }}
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

## Steps before and after a rollout

A Stage's promotion steps run once per cluster. That suits updating a cluster's Application,
but not work that should happen once per rollout of a Stage:

- **Before the first cluster:** wait for an approval, such as a change ticket for a production
  wave, or announce that the rollout is starting.
- **After the last cluster:** report the result (how many clusters succeeded, failed or were
  skipped), close the change ticket, or check the fleet as a whole.

A `send-message` step in the promote task today would send one message per cluster: hundreds
for one production wave. So this repo has no approval or notification steps. Approval is
promoting each Stage by hand, and notifications can come from Kargo's events (an
`EventRouter`) rather than from the pipeline.

With steps that run before and after a Stage's rollout, each Stage could declare them next to
its per-cluster steps: an approval and a "starting" message before, a summary after. The
`prd.*` Stages could require an approval that `tst` and `stg` don't.

## Skipping clusters without the addon

Every Stage is shared by all addons, so it promotes each addon's Freight to every cluster in
its wave, including clusters that don't have the addon: AWS-only addons on other clouds, and
optional addons on clusters that haven't opted in. The promote task's `enabled` var skips every
step on those clusters, but the promotion itself still runs and succeeds.

So Kargo records the Freight as promoted to that cluster, as if the addon were installed. The
Stage shows, for example, the AWS Load Balancer Controller's version on every GCP cluster, and
the rollout counts those clusters toward its progress.

With a way to skip a Target's promotion, such as a condition on the Stage's promotion that is
evaluated per Target, those clusters would get no promotion at all. Kargo would show an addon's
Freight only on clusters that have it, and the `if`s on each step would go away.

## Verifying each cluster (per-Target verification)

Within a rollout, a cluster's promotion succeeds once `argocd-update` has synced its
Application to the new revisions. A Stage's verification (`spec.verification`, Argo Rollouts analysis) runs
once, after every cluster in the rollout is done.

Synced isn't the same as working. A cert-manager upgrade can leave every Pod running while no
certificate gets issued. With verification only at the end, that version reaches the whole wave
before anything notices, and `maxFailures` never counts those clusters as failed.

With per-Target verification, each cluster would run an analysis after its promotion, such as a
test certificate issued, or the addon's error rate from metrics, before it counts as
succeeded. A failed analysis would count toward `maxFailures`, so a bad version stops after a
few clusters. Stage verification would stay, for checks of the wave as a whole.

## One repository instead of two ([argo-cd#12159](https://github.com/argoproj/argo-cd/issues/12159) and [kargo#6614](https://github.com/akuity/kargo/issues/6614))

Per-cluster values are in a second repository because an Argo CD Application can't read one
repository at two revisions: shared values at the promoted commit and per-cluster values at
`main`. Kargo also can't tell two sources of the same repository apart, which kargo#6614 fixes.

With both fixed, the inventory can move back into this repository.
[Why two repositories](why-two-repos.md#the-future-one-repository) shows what that would look
like, and why you might keep two repositories anyway.

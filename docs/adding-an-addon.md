# Adding an addon

An addon lives in several places, all under the same name, `<addon>` (e.g. `cert-manager`):
its folder in `addons/`, its Warehouse, its ApplicationSet, and its entry in the `addons`
ConfigMap. Start from the [example addon](../addons/README.md) closest to yours, and copy its
files.

The steps below need your own [fork](../README.md#forking). [Conventions](conventions.md)
explains the rules they follow.

## 1. Values and manifests

Create `addons/<addon>/`, with whichever of these the addon needs (see
[Addon values](conventions.md#addon-values)):

- `values.yaml`: for an upstream chart, your organization's values, the same on every
  cluster.
- `values-<cloud>.yaml`, `values-<env>.yaml`: group values for one cloud or environment.
- `common/`: plain manifests for every cluster.
- `<cloud>/` (`aws/`, `gcp/`, `azure/`): plain manifests for that cloud's clusters only.

Don't write values that follow from the cluster's name or `params.yaml`: the ApplicationSet sets
those.

## 2. Warehouse

Add `setup/kargo/warehouses/<addon>.yaml`, named after the addon (see
[Addon Warehouses](conventions.md#addon-warehouses)):

- For an upstream chart, a chart subscription with a `semverConstraint` on the current major
  version. Prefer the chart's OCI location when upstream publishes one.
- A Git subscription to this repo, with `includePaths: [addons/<addon>]`.

An addon kept entirely in this repo, like `cluster-defaults`, has only the Git subscription.

## 3. Request its Freight in every Stage

Add the Warehouse to `requestedFreight` in every file in `setup/kargo/stages/`, with the same
`sources` as the other addons in that Stage: `direct: true` in `tst`, the upstream Stage
everywhere else.

## 4. The `addons` ConfigMap

The promote tasks look the addon up in `setup/kargo/addons.yaml`, whose header documents each
key:

- For an upstream chart, `<addon>.repoURL` and `<addon>.chart`, spelled exactly as the
  Application spells them.
- `<addon>.clouds` if it runs only on some clouds, or `<addon>.optional: "true"` if clusters
  opt in to it.

An addon kept entirely in this repo needs no entry unless it sets `clouds` or `optional`.

## 5. ApplicationSet

Copy the closest example in `setup/argocd/applicationsets/` to `<addon>.yaml`, and change the
addon's name, chart, release name and namespace throughout. The
[ApplicationSets README](../setup/argocd/applicationsets/README.md) describes what they share.

- If the addon runs only on some clusters, narrow the generator to the same clusters as step 4:
  a `clouds` addon globs on the cluster's name (`clusters/*-aws-*/params.yaml`), and an
  `optional` addon adds a `selector` on `addon.<addon>: "true"`. See
  [Generator](../setup/argocd/applicationsets/README.md#generator) for why both must agree.
- Keep `ignoreApplicationDifferences` matching the sources Kargo updates: the chart, and this
  repo's source.

For an upstream chart, also add its repository to `sourceRepos` in
`setup/argocd/appproject.yaml`.

## 6. Apply and promote

```sh
kargo apply -R -f setup/kargo/
kubectl apply -f setup/argocd/appproject.yaml -f setup/argocd/applicationsets/<addon>.yaml   # real fleet only
hack/seed-freight.sh   # optional: Freight for older versions
```

Then promote the addon's Freight through the waves, as in the [Walkthrough](walkthrough.md).
On a real fleet, the new Applications are created without syncing, and stay OutOfSync until
their first promotion.

If clusters need per-cluster values, add `clusters/<cluster>/<addon>/values.yaml` to the
inventory repo before promoting, so the first promotion deploys them.

# Simulation

Runs the fleet's promotions in one cluster, without Argo CD and without deploying anything:
Freight moves through every wave and every one of the inventory's clusters, and each
cluster's promotion records what it would have changed.

## How it works

Everything is the real setup except the promote task. `sim/promotiontask.yaml` has the same
name, so the Stages run it unchanged. For each cluster it:

1. decides, like the real task, whether the addon runs on that cluster (its cloud, and for an
   optional addon, whether the cluster opted in);
2. records the update the real task would make: the Application, chart version and values
   commit (a `compose-output` step, shown in the Promotion's step outputs);
3. instead of updating Argo CD, calls [httpbingo.org](https://httpbingo.org): `/delay/<n>`,
   which takes as long as a sync, or `/status/418` for clusters set to fail.

| Exercised | Not exercised |
|---|---|
| Warehouses, Freight, the TargetSet and all Targets | Argo CD, its ApplicationSets and Applications |
| Rollout waves, `maxConcurrent` and `maxFailures` | Rendering or applying any manifests |
| Which clusters each addon runs on | `authorized-stage` annotations |
| The Freight lookups that pick chart versions and commits | |

## Run it

Needs the `kargo` CLI logged in to a Kargo Enterprise instance whose controller can reach
https://httpbingo.org.

From the repository root, apply the real Kargo setup, then `sim/`, which replaces the promote
task with the simulated one and adds its settings:

```sh
kargo apply -R -f setup/kargo/
kargo apply -f sim/
```

Then promote as in the [Walkthrough](../docs/walkthrough.md), and watch the rollouts in the
Kargo UI. Skip its `kubectl get applications` commands: there are no Applications.

## Make clusters fail

Set regular expressions in `sim/config.yaml` and apply it with `kargo apply -f sim/config.yaml`:

```yaml
failClusters: "^prd-aws-na-"
failAddons: "^cert-manager$"
```

Promotions of cert-manager to `prd-aws-na-*` clusters now fail. `prd.na` allows no failures,
so its rollout stops at the first. `delaySeconds` sets how long each cluster takes, up to 10.

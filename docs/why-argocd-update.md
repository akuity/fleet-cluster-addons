# Why promotions set a revision instead of committing to Git

A common Kargo pattern promotes by **writing to Git**: a step updates a version in a file,
commits and pushes, and Argo CD syncs the new commit. This repo doesn't. A promotion runs
`argocd-update`, which sets each source's `targetRevision` on one cluster's Application to the
Freight's chart version and commit (`updateTargetRevision: true`). Nothing is committed.

| | Git write per promotion | `argocd-update` with a revision (this repo) |
|---|---|---|
| What a promotion changes | A file in Git, then Argo CD syncs | The Application's `targetRevision`s |
| Record of what each cluster runs | Git | Kargo (Freight per target) and the live Applications |
| Per-cluster rollout within a wave | Needs a file and a commit per cluster | Native |
| Commits per fleet-wide upgrade | One per cluster (hundreds) or one per wave | None |

## Why

**Per-cluster rollout needs per-cluster state.** Kargo promotes a wave a few clusters at a time
(`maxConcurrent`, `maxFailures`), so the version each cluster runs must be stored per cluster.
Written to Git, that is a file per cluster and a commit per cluster per promotion: hundreds of
commits for one chart upgrade. A file per wave avoids that, but then every cluster in the wave
changes at once, and the rollout Kargo controls disappears.

**Git doesn't scale as a promotion log.** Hundreds of concurrent promotions pushing to one
branch contend and retry. Every commit also moves the branch that each Application
following it tracks, so Argo CD re-renders the whole fleet's addons each time.

**The Freight already says what's deployed.** Each Freight is an immutable set of versions: the
upstream chart and a commit of this repo. Kargo records which Freight each cluster has, and
rolling back is promoting an earlier Freight. Copying the versions into Git would record the
same thing twice.

**What defines an addon is still in Git.** Shared and group values, in-repo charts and
manifests are commits of this repo, and per-cluster values are in the inventory. Only the
choice of *which* commit and chart version each cluster runs lives outside Git.

## Consequences

- **Git doesn't show what a cluster runs.** Ask Kargo (the target's Freight) or the
  Application's `targetRevision`s.
- **The ApplicationSets must not revert Kargo.** `ignoreApplicationDifferences` leaves the
  revisions Kargo sets alone. See [ApplicationSets](../setup/argocd/applicationsets/README.md).
- **A new or recreated Application starts at its template's revisions**, not its wave's, until
  its Stage is next promoted. The same applies after restoring Argo CD from backup without its
  Applications.
- **Kargo must be able to reach Argo CD** for every cluster's Application.

## When to write to Git instead

- Git must be the record of what every cluster runs, e.g. for an audit requirement.
- The fleet is small enough that a commit per cluster is acceptable.
- Kargo can't reach the Argo CD that manages a cluster, e.g. air-gapped or edge clusters that
  pull their state from Git.

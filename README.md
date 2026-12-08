# Fleet Cluster Addons

A reference repository for managing Kubernetes **cluster addons** (cert-manager, external-dns,
ingress controllers, monitoring, policy engines, ...) across a fleet of hundreds to thousands
of clusters, using **Kargo fleet management** and **Argo CD**.

This repository is prescriptive: it shows one recommended way to structure a fleet. Fork it
and adapt it to your own clusters and addons, but keep the conventions below. The tooling
depends on them.

## Repository layout

```
.
├── inventory/
│   └── clusters/
│       └── <cluster>/            # one folder per cluster; the folder name is the cluster's identity
│           └── params.yaml       # facts about the cluster that its name can't express
└── setup/
    └── kargo/
        └── targetset.yaml        # turns the inventory into Kargo Targets
```

| Path | Purpose |
|---|---|
| `inventory/clusters/` | The source of truth for which clusters are in the fleet. |
| `setup/kargo/` | Kargo resources for the `cluster-addons` project. |

## The cluster inventory

Every cluster in the fleet has exactly one folder under `inventory/clusters/`. To add a
cluster, add a folder. To remove a cluster, delete its folder. Nothing else needs to change:
the TargetSet discovers clusters by globbing `inventory/clusters/*/params.yaml`.

### Cluster naming

The folder name is the cluster's name and its only identity. It follows this pattern:

```
<env>.<cloud>.<geo>.<metro>.<id>
```

Example: `prd.aws.na.us-virginia.003`

| Segment | Meaning | Values used in this repo |
|---|---|---|
| `env` | Environment | `tst`, `stg`, `prd` |
| `cloud` | Cloud provider | `aws`, `gcp`, `azure` |
| `geo` | Geography (a group of metros) | `na`, `latam`, `eu`, `apac`, `gov` |
| `metro` | Metro area, as `<country>-<city>` | `us-virginia`, `de-frankfurt`, `jp-tokyo`, ... |
| `id` | Zero-padded 3-digit number, unique within the metro | `001`, `002`, ... |

Rules:

- Segments are lowercase and separated by `.`. Do not use `.` inside a segment.
- `metro` is always `<ISO 3166-1 alpha-2 country code>-<city>`, with no other `-`. The
  `country` attribute comes from the part before the `-`.
- Names are never reused or renamed. A cluster's name is how Kargo and Argo CD track it.
  Renaming a folder removes one cluster and adds a different one.

The name has a fixed structure because every attribute in it becomes a label you can select
clusters by, such as `env=prd`, `geo=eu`, `cloud=gcp` or `country=de`. Rollout waves,
addon selection and configuration all key off these labels.

### `params.yaml`

`params.yaml` holds only facts about a cluster that **cannot be derived from its name**.
Today that is the cloud provider's region identifier, because the same metro maps to a
different region name on each cloud (`us-virginia` is `us-east-1` on AWS, `us-east4` on GCP
and `eastus` on Azure).

```yaml
# inventory/clusters/prd.aws.na.us-virginia.003/params.yaml
region: us-east-1
```

Rules:

- **Don't repeat what the name already says.** Leave `env`, `cloud`, `geo`, `metro` and the
  cluster name out of the file. Duplicates go stale.
- **Values must be flat strings.** Use `key: "value"` only: no nested maps, lists, numbers
  or booleans. Quote values YAML would otherwise parse as non-strings (`"true"`, `"1.30"`).
  The TargetSet generator rejects a file that breaks this rule, and that cluster gets no
  Target.
- **The file must not be empty.** Every cluster has at least `region`.
- Keys are `camelCase`.

## Kargo Targets

`setup/kargo/targetset.yaml` generates one Kargo Target per inventory folder. Each Target
is named after its cluster, and carries the following labels and params:

| Attribute | Source | Label | Param |
|---|---|---|---|
| `cluster` | folder name | (the Target's name) | yes |
| `env` | name segment 1 | yes | yes |
| `cloud` | name segment 2 | yes | yes |
| `geo` | name segment 3 | yes | yes |
| `metro` | name segment 4 | yes | yes |
| `country` | `metro` up to the first `-` | yes | yes |
| `region` | `params.yaml` | no | yes |

- **Labels** are for *selecting* clusters, e.g. a Stage that targets `env: stg, geo: eu`.
- **Params** are for *using* cluster attributes during a promotion.

The TargetSet reads the cluster name from the third segment of the matched file's path
(`inventory/clusters/<cluster>/params.yaml`). If you move the inventory, update the
TargetSet.

When you add a key to `params.yaml` that promotions need, add it to the TargetSet's
`params`. Add it to `labels` as well if Stages need to select clusters by it.

## Adding a cluster

1. Register the cluster with Argo CD under its fleet name.
2. Create `inventory/clusters/<cluster>/params.yaml` with at least `region`.
3. Merge to `main`.

Kargo re-reads the inventory every few minutes and creates the new Target. From then on the
cluster is part of every Stage whose selectors match its labels.

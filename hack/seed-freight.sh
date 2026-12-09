#!/usr/bin/env bash
#
# Creates Freight for older versions of each addon, so there is something to promote and roll
# back to. A Warehouse only creates Freight for what it discovers from now on: the newest chart
# version, and new commits.
#
# For each Warehouse in setup/kargo/warehouses/:
#   - with a chart: the newest patch of each of the N minor versions before the newest, each
#     with the newest commit of the addon's values
#   - without a chart: the N commits of the addon before the newest
#
# Freight that already exists is skipped, so it is safe to run again. Kargo checks that each
# Freight matches its Warehouse's subscriptions, but not their semverConstraints.
#
# Usage: hack/seed-freight.sh [N]    (default 3)
#
# Needs the kargo CLI logged in, git, curl, jq, yq (mikefarah), and oras for OCI charts. Git
# commits are read from this clone's origin/<branch>, which must be the repo the Warehouses
# subscribe to.
set -euo pipefail

n=${1:-3}
project=cluster-addons
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp)
trap 'rm -f "$out"' EXIT
now=$(date +%s)
count=0

# Prints a UTC timestamp, $1 hours ago, so older versions sort as older Freight.
hours_ago() {
  local t=$((now - $1 * 3600))
  date -u -d "@$t" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$t" +%Y-%m-%dT%H:%M:%SZ
}

# Prints a chart's stable versions with major version $3, oldest first.
chart_versions() {
  local repo=$1 name=$2 major=$3
  if [[ $repo == oci://* ]]; then
    oras repo tags "${repo#oci://}"
  else
    curl -sfL "${repo%/}/index.yaml" | yq ".entries.\"$name\"[].version"
  fi | grep -E "^v?$major\.[0-9]+\.[0-9]+$" | sort -V
}

# Prints the newest patch of each of the $1 minor versions before the newest, oldest first.
older_minors() {
  awk -F. '{ minor = $1 "." $2; if (!(minor in seen)) order[++k] = minor; seen[minor] = 1; last[minor] = $0 }
    END { for (i = 1; i < k; i++) print last[order[i]] }' | tail -n "$1"
}

# Appends one Freight to $out. Args: warehouse, hours ago, commit repo, commit, branch, then
# chart repo, chart name, chart version (empty for no chart).
add_freight() {
  local warehouse=$1 age=$2 git_repo=$3 commit=$4 branch=$5 chart_repo=$6 chart_name=$7 version=$8
  count=$((count + 1))
  local freight
  freight=$(WAREHOUSE=$warehouse NAME="seed-$warehouse-$count" DISCOVERED=$(hours_ago "$age") \
    GIT_REPO=$git_repo COMMIT=$commit BRANCH=$branch \
    MESSAGE=$(git -C "$root" log -1 --format=%s "$commit") \
    yq -n '
      .apiVersion = "kargo.akuity.io/v1alpha1" | .kind = "Freight" |
      .metadata.name = strenv(NAME) | .metadata.namespace = "'"$project"'" |
      .origin = {"kind": "Warehouse", "name": strenv(WAREHOUSE)} |
      .discoveredAt = strenv(DISCOVERED) |
      .commits = [{"repoURL": strenv(GIT_REPO), "id": strenv(COMMIT), "branch": strenv(BRANCH),
        "message": strenv(MESSAGE)}]')
  if [[ -n $version ]]; then
    # An OCI chart's repoURL names the chart itself, so it has no name.
    freight=$(CHART_REPO=$chart_repo CHART_NAME=$chart_name VERSION=$version yq '
      .charts = [{"repoURL": strenv(CHART_REPO), "version": strenv(VERSION)}] |
      .charts[0].name = strenv(CHART_NAME) | del(.charts[0].name | select(. == ""))' <<<"$freight")
  fi
  echo "$freight" >> "$out"
  echo "---" >> "$out"
  echo "  $warehouse: ${version:+chart $version, }commit ${commit:0:7}"
}

for file in "$root"/setup/kargo/warehouses/*.yaml; do
  warehouse=$(yq '.metadata.name' "$file")
  chart_repo=$(yq '.spec.subscriptions[] | select(.chart) | .chart.repoURL' "$file")
  chart_name=$(yq '.spec.subscriptions[] | select(.chart) | .chart.name // ""' "$file")
  constraint=$(yq '.spec.subscriptions[] | select(.chart) | .chart.semverConstraint' "$file")
  git_repo=$(yq '.spec.subscriptions[] | select(.git) | .git.repoURL' "$file")
  branch=$(yq '.spec.subscriptions[] | select(.git) | .git.branch' "$file")
  paths=$(yq '.spec.subscriptions[] | select(.git) | .git.includePaths[]' "$file")

  # What this Warehouse already has: "<chart version> <commit>" per Freight.
  have=$(kargo get freight --project "$project" --warehouse "$warehouse" -o json |
    jq -r '(if .kind == "List" then .items else [.] end)[]
      | "\(.charts[0].version // "") \(.commits[0].id // "")"')

  # shellcheck disable=SC2086 # paths is a list
  commits=$(git -C "$root" log --format=%H "origin/$branch" -- $paths)
  age=0
  if [[ -n $chart_repo ]]; then
    major=$(sed -E 's/^[^0-9]*([0-9]+).*/\1/' <<<"$constraint")
    commit=$(head -1 <<<"$commits")
    for version in $(chart_versions "$chart_repo" "$chart_name" "$major" | older_minors "$n" | sort -rV); do
      age=$((age + 24))
      grep -qx "$version $commit" <<<"$have" && continue
      add_freight "$warehouse" "$age" "$git_repo" "$commit" "$branch" "$chart_repo" "$chart_name" "$version"
    done
  else
    for commit in $(sed -n "2,$((n + 1))p" <<<"$commits"); do
      age=$((age + 24))
      grep -qx " $commit" <<<"$have" && continue
      add_freight "$warehouse" "$age" "$git_repo" "$commit" "$branch" "" "" ""
    done
  fi
done

if [[ $count -eq 0 ]]; then
  echo "Nothing to create."
  exit 0
fi
kargo apply -f "$out"

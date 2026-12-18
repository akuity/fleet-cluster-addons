#!/usr/bin/env bash
#
# Creates Freight for older versions of each addon, so there is something to promote and roll
# back to. A Warehouse only creates Freight for what it discovers from now on: the newest chart
# version, and new commits.
#
# For each Warehouse in the cluster-addons Project:
#   - with a chart: the newest patch of each of the N minor versions before the newest, each
#     with the newest commit of the addon's values
#   - without a chart: the N commits of the addon before the newest. Each of these and the
#     newest is aliased <warehouse>-v<k>, numbering the addon's commits from its first, so
#     aliases stay the same as commits are added. Existing Freight is renamed to match.
#
# Freight that already exists is skipped, so it is safe to run again. Kargo checks that each
# Freight matches its Warehouse's subscriptions, but not their semverConstraints.
#
# Usage: hack/seed-freight.sh [N]    (default 3)
#
# Needs the kargo CLI logged in, git, curl and jq. Git commits are read from this clone's
# origin/<branch>, which must be the repo the Warehouses subscribe to. Charts must be public.
set -euo pipefail

n=${1:-3}
project=cluster-addons
root=$(cd "$(dirname "$0")/.." && pwd)
out=$(mktemp)
headers=$(mktemp)
trap 'rm -f "$out" "$headers"' EXIT
now=$(date +%s)
count=0

# Prints a UTC timestamp, $1 hours ago, so older versions sort as older Freight.
hours_ago() {
  local t=$((now - $1 * 3600))
  date -u -d "@$t" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -r "$t" +%Y-%m-%dT%H:%M:%SZ
}

# Prints every tag of a public OCI repository, $1 (oci://<host>/<path>), through the registry
# API. Gets an anonymous pull token if the registry asks for one, and follows pagination.
oci_tags() {
  local ref=${1#oci://}
  local host=${ref%%/*} path=${ref#*/}
  local url="https://$host/v2/$path/tags/list?n=1000" auth=() challenge realm service token next
  # A GET, not a HEAD: some registries (ghcr.io) reject HEAD here.
  challenge=$(curl -sS -o /dev/null -D - "$url" | tr -d '\r' |
    grep -i '^www-authenticate: *bearer' || true)
  if [[ -n $challenge ]]; then
    realm=$(sed -nE 's/.*realm="([^"]+)".*/\1/p' <<<"$challenge")
    service=$(sed -nE 's/.*service="([^"]+)".*/\1/p' <<<"$challenge")
    token=$(curl -sSf "$realm?service=$service&scope=repository:$path:pull" |
      jq -r '.token // .access_token')
    auth=(-H "Authorization: Bearer $token")
  fi
  while [[ -n $url ]]; do
    # ${auth[@]+...}: bash 3.2 (macOS) treats an empty array as unset under set -u.
    curl -sSfL -D "$headers" ${auth[@]+"${auth[@]}"} "$url" | jq -r '.tags[]?'
    next=$(tr -d '\r' <"$headers" | sed -nE 's/^[Ll]ink: *<([^>]+)>.*rel="next".*/\1/p')
    case $next in
    "") url="" ;;
    http*) url=$next ;;
    *) url="https://$host$next" ;;
    esac
  done
}

# Prints a chart's stable versions with major version $3, oldest first.
chart_versions() {
  local repo=$1 name=$2 major=$3
  if [[ $repo == oci://* ]]; then
    oci_tags "$repo"
  else
    # Helm generates index.yaml with each chart's name at two spaces under entries:, and each
    # version's fields at four.
    curl -sfL "${repo%/}/index.yaml" | awk -v name="$name" '
      /^[^ ]/ { chart = "" }
      /^  [^ -]/ { chart = $1; sub(/:$/, "", chart) }
      chart == name && /^    version:/ { v = $2; gsub(/["'\'']/, "", v); print v }'
  fi | grep -E "^v?$major\.[0-9]+\.[0-9]+$" | sed 's/^v//' | sort -V
  # Kargo records versions without the v (v1.21.3 is 1.21.3), so these do too.
}

# Prints the newest patch of each of the $1 minor versions before the newest, oldest first.
older_minors() {
  awk -F. '{ minor = $1 "." $2; if (!(minor in seen)) order[++k] = minor; seen[minor] = 1; last[minor] = $0 }
    END { for (i = 1; i < k; i++) print last[order[i]] }' | tail -n "$1"
}

# Appends one Freight to $out. Args: warehouse, hours ago, commit repo, commit, branch, then
# chart repo, chart name, chart version (empty for no chart), then alias (empty for Kargo's).
add_freight() {
  local warehouse=$1 age=$2 git_repo=$3 commit=$4 branch=$5 chart_repo=$6 chart_name=$7 version=$8
  local alias=$9
  count=$((count + 1))
  # JSON is valid YAML, so kargo apply reads these documents as they are.
  jq -n --arg project "$project" --arg warehouse "$warehouse" --arg name "seed-$warehouse-${version:+$version-}${commit:0:7}" \
    --arg discovered "$(hours_ago "$age")" --arg git_repo "$git_repo" --arg commit "$commit" \
    --arg branch "$branch" --arg message "$(git -C "$root" log -1 --format=%s "$commit")" \
    --arg chart_repo "$chart_repo" --arg chart_name "$chart_name" --arg version "$version" \
    --arg alias "$alias" '
    {
      apiVersion: "kargo.akuity.io/v1alpha1", kind: "Freight",
      metadata: {name: $name, namespace: $project},
      origin: {kind: "Warehouse", name: $warehouse},
      discoveredAt: $discovered,
      commits: [{repoURL: $git_repo, id: $commit, branch: $branch, message: $message}]
    }
    # An OCI chart'"'"'s repoURL names the chart itself, so it has no name.
    + if $version == "" then {} else
        {charts: [{repoURL: $chart_repo, version: $version}
          + if $chart_name == "" then {} else {name: $chart_name} end]}
      end
    + if $alias == "" then {} else {alias: $alias} end' >> "$out"
  echo "---" >> "$out"
  echo "  $warehouse: ${version:+chart $version, }commit ${commit:0:7}${alias:+ as $alias}"
}

# Prints "<name><tab><alias>" of the Freight in $have with chart version $1 and commit $2.
find_freight() {
  awk -F'\t' -v v="$1" -v c="$2" '$1 == v && $2 == c { print $3 "\t" $4; exit }' <<<"$have"
}

# One Warehouse per line, as JSON. Read on fd 3 so commands in the loop can't consume it.
warehouses=$(kargo get warehouses --project "$project" -o json |
  jq -c '(if .kind == "List" then .items else [.] end)[]')

while read -r w <&3; do
  field() { jq -r "$1" <<<"$w"; }
  warehouse=$(field '.metadata.name')
  chart_repo=$(field '.spec.subscriptions[] | select(.chart) | .chart.repoURL')
  chart_name=$(field '.spec.subscriptions[] | select(.chart) | .chart.name // ""')
  constraint=$(field '.spec.subscriptions[] | select(.chart) | .chart.semverConstraint')
  git_repo=$(field '.spec.subscriptions[] | select(.git) | .git.repoURL')
  branch=$(field '.spec.subscriptions[] | select(.git) | .git.branch')
  paths=$(field '.spec.subscriptions[] | select(.git) | .git.includePaths[]?')

  # What this Warehouse already has: chart version, commit, name and alias per Freight.
  have=$(kargo get freight --project "$project" --warehouse "$warehouse" -o json |
    jq -r '(if .kind == "List" then .items else [.] end)[]
      | [.charts[0].version // "", .commits[0].id // "", .metadata.name, .alias // ""] | @tsv')

  # shellcheck disable=SC2086 # paths is a list
  commits=$(git -C "$root" log --format=%H "origin/$branch" -- $paths)
  age=0
  if [[ -n $chart_repo ]]; then
    major=$(sed -E 's/^[^0-9]*([0-9]+).*/\1/' <<<"$constraint")
    commit=$(head -1 <<<"$commits")
    # Stop, rather than skip the Warehouse, if the chart's versions can't be listed.
    if ! all=$(chart_versions "$chart_repo" "$chart_name" "$major") || [[ -z $all ]]; then
      echo "error: no $major.x versions found for $warehouse's chart $chart_repo" >&2
      exit 1
    fi
    for version in $(older_minors "$n" <<<"$all" | sort -rV); do
      age=$((age + 24))
      [[ -n $(find_freight "$version" "$commit") ]] && continue
      add_freight "$warehouse" "$age" "$git_repo" "$commit" "$branch" "$chart_repo" "$chart_name" "$version" ""
    done
  else
    total=$(grep -c . <<<"$commits" || true)
    i=0
    for commit in $(head -n "$((n + 1))" <<<"$commits"); do
      i=$((i + 1))
      age=$(((i - 1) * 24))
      alias=$warehouse-v$((total - i + 1))
      found=$(find_freight "" "$commit")
      if [[ -n $found ]]; then
        if [[ ${found#*$'\t'} != "$alias" ]]; then
          kargo update freight --project "$project" --name "${found%%$'\t'*}" --new-alias "$alias" >/dev/null
          echo "  $warehouse: commit ${commit:0:7} renamed $alias"
        fi
      elif [[ $i -eq 1 ]]; then
        echo "  $warehouse: no Freight yet for the newest commit, ${commit:0:7}; run again once the Warehouse has it" >&2
      else
        add_freight "$warehouse" "$age" "$git_repo" "$commit" "$branch" "" "" "" "$alias"
      fi
    done
  fi
done 3<<<"$warehouses"

if [[ $count -eq 0 ]]; then
  echo "Nothing to create."
  exit 0
fi
kargo apply -f "$out"

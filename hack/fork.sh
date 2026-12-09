#!/usr/bin/env bash
#
# Points the manifests in setup/ at your forks of fleet-cluster-addons and
# fleet-cluster-inventory, instead of the upstream akuity repositories.
#
# Usage:
#   hack/fork.sh <base-url>
#   hack/fork.sh <addons-repo-url> <inventory-repo-url>
#
# Examples:
#   hack/fork.sh https://github.com/acme
#   hack/fork.sh https://gitlab.example.com/platform/fleet-cluster-addons.git \
#                https://gitlab.example.com/platform/fleet-cluster-inventory.git
#
# With one argument, both forks keep their repository names under <base-url>.
# Run it once after forking, then commit the result. It only changes files under setup/.
set -euo pipefail

UPSTREAM_ADDONS=https://github.com/akuity/fleet-cluster-addons.git
UPSTREAM_INVENTORY=https://github.com/akuity/fleet-cluster-inventory.git

case $# in
1)
  base=${1%/}
  addons="$base/fleet-cluster-addons.git"
  inventory="$base/fleet-cluster-inventory.git"
  ;;
2)
  addons=$1
  inventory=$2
  ;;
*)
  sed -n '2,16s/^# \{0,1\}//p' "$0" >&2
  exit 1
  ;;
esac

for url in "$addons" "$inventory"; do
  if [[ $url != https://* ]]; then
    # Kargo's git steps support only HTTPS URLs, and Argo CD and Kargo must see the same URL.
    echo "error: $url is not an https:// URL" >&2
    exit 1
  fi
done

root=$(cd "$(dirname "$0")/.." && pwd)
files=$(grep -rlF -e "$UPSTREAM_ADDONS" -e "$UPSTREAM_INVENTORY" "$root/setup" || true)
if [[ -z $files ]]; then
  echo "No upstream URLs left in setup/: nothing to do." >&2
  exit 0
fi

# Escape a string for use as a literal in a sed pattern or replacement, with | as delimiter.
escape_pattern() { printf '%s' "$1" | sed 's/[][\\.*^$|]/\\&/g'; }
escape_replacement() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }

script="s|$(escape_pattern "$UPSTREAM_ADDONS")|$(escape_replacement "$addons")|g"
script+="; s|$(escape_pattern "$UPSTREAM_INVENTORY")|$(escape_replacement "$inventory")|g"

for f in $files; do
  # -i.bak (suffix attached) works with both GNU and BSD (macOS) sed; then drop the backup.
  sed -i.bak -e "$script" "$f" && rm "$f.bak"
  echo "updated ${f#"$root"/}"
done

echo
echo "Addons repo:    $addons"
echo "Inventory repo: $inventory"
echo "Review with 'git diff', then commit."

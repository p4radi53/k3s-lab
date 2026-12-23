#!/usr/bin/env bash
# Create or update the repository rulesets in this folder (one JSON file per ruleset, matched by
# "name"). Idempotent: rerun after editing a JSON file. Needs `gh` logged in as a repo admin.
# Usage: .github/rulesets/apply.sh [owner/repo]   (default: p4radi53/k3s-lab)
set -euo pipefail

repo="${1:-p4radi53/k3s-lab}"
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for file in "$dir"/*.json; do
  name="$(jq -er '.name' "$file")"
  id="$(gh api "repos/$repo/rulesets" --paginate \
    --jq ".[] | select(.name == \"$name\") | .id")"
  if [[ -n "$id" ]]; then
    echo "update ruleset '$name' (id $id)"
    gh api --method PUT "repos/$repo/rulesets/$id" --input "$file" --jq '.id' >/dev/null
  else
    echo "create ruleset '$name'"
    gh api --method POST "repos/$repo/rulesets" --input "$file" --jq '.id' >/dev/null
  fi
done

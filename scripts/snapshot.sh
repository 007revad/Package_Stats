#!/usr/bin/env bash
# Records today's total download counts for every package in packages.json
# into data/history.json. Needs: gh (authenticated via GH_TOKEN) and jq.
#
# history.json layout:
#   { "updated": "<UTC time>",
#     "days": { "YYYY-MM-DD": { "<package name>": { "p": <.spk/.apk downloads>, "a": <all release files> } } } }
# Running twice on the same day overwrites that day's entry for the packages read.
#
# SNAPSHOT_DATE (YYYY-MM-DD) overrides the date; it exists for testing.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
cfg="packages.json"
out="data/history.json"
today="${SNAPSHOT_DATE:-$(date -u +%F)}"

mkdir -p data
[[ -f $out ]] || echo '{"days":{}}' > "$out"

owner=$(jq -r '.owner' "$cfg")
snap='{}'
failed=0

while IFS=$'\t' read -r name repo; do
    # --paginate prints one JSON array per page back to back; jq -s 'add' joins them.
    if ! rel=$(gh api --paginate "repos/${owner}/${repo}/releases?per_page=100" | jq -s 'add // []'); then
        echo "::warning::Could not read ${owner}/${repo} (${name}); skipped" >&2
        failed=$((failed + 1))
        continue
    fi
    entry=$(jq -c '
        [ .[] | select(.draft | not) | .assets[] ] as $files
        | { p: ([ $files[] | select(.name | test("\\.(spk|apk)$"; "i")) | .download_count ] | add // 0),
            a: ([ $files[] | .download_count ] | add // 0) }' <<<"$rel")
    snap=$(jq -c --arg n "$name" --argjson e "$entry" '. + {($n): $e}' <<<"$snap")
    echo "${name}: ${entry}" >&2
done < <(jq -r '.packages[] | select(.repo != "") | [.name, .repo] | @tsv' "$cfg")

if [[ $snap == '{}' ]]; then
    echo "No package could be read; history.json left unchanged." >&2
    exit 1
fi

tmp=$(mktemp)
jq --arg d "$today" --argjson s "$snap" \
   '.days[$d] = ((.days[$d] // {}) + $s) | .updated = (now | todate)' "$out" > "$tmp"
mv "$tmp" "$out"
echo "Saved snapshot for ${today} (${failed} package(s) skipped)." >&2

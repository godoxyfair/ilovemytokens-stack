#!/usr/bin/env bash
# Explain a feature: entry files, docs, author, last changes.
#
# Usage: feature.sh [<key>]
#   Reads .agents/features.md. Without a key, or with an unknown key, lists the keys.
#   Prints the summary, entry files, docs, the author (first commit), the top
#   contributors, the last change and the last 3 commits touching the entry files.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
table="$here/../features.md"
cd "$root"

key="${1:-}"
key="${key#/}"

rows=$(awk -F'|' '/^\| `[a-z-]+` \|/ {
	for (i = 1; i <= NF; i++) { gsub(/^ +| +$/, "", $i); gsub(/`/, "", $i) }
	print $2 "\t" $3 "\t" $4 "\t" $5 "\t" $6
}' "$table")

list_keys() {
	printf '%s\n' "$rows" | awk -F'\t' '{ printf "  %-14s %s  %s\n", $1, $2, $3 }'
}

row=$(printf '%s\n' "$rows" | awk -F'\t' -v k="$key" '$1 == k')
if [ -z "$key" ] || [ -z "$row" ]; then
	[ -n "$key" ] && echo "unknown feature: $key" >&2
	echo "features:"
	list_keys
	[ -n "$key" ] && exit 1 || exit 0
fi

IFS=$'\t' read -r _ area summary entries docs <<<"$row"

paths=()
IFS=',' read -ra raw <<<"$entries"
for p in "${raw[@]}"; do
	p="$(printf '%s' "$p" | sed 's/^ *//; s/ *$//')"
	[ -n "$p" ] && paths+=("$p")
done

echo "## $key ($area)"
echo "$summary"
echo
echo "entry files:"
for p in "${paths[@]}"; do echo "  $p"; done
echo "docs: $docs"
echo

first=$(git log --diff-filter=A --reverse --format='%an|%as' -- "${paths[@]}" 2>/dev/null | head -1 || true)
if [ -z "$first" ]; then
	echo "git: no history for these paths yet"
	exit 0
fi
echo "author (first commit): ${first%%|*}, ${first##*|}"
echo "top contributors:"
git log --format='%an' -- "${paths[@]}" | sort | uniq -c | sort -rn | head -3 | awk '{ c = $1; $1 = ""; sub(/^ /, ""); printf "  %s (%s commits)\n", $0, c }'
echo "last change: $(git log -1 --format='%as by %an' -- "${paths[@]}")"
echo "last commits:"
git log -3 --format='  %h %as %s' -- "${paths[@]}"

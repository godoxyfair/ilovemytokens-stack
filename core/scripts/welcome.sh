#!/usr/bin/env bash
# Session greeting: task, feature keys, commands, scripts. Context is loaded on demand.
#
# Usage: welcome.sh [root|<area>]
#   Without an argument the scope comes from the working directory: inside an
#   area folder it is that area, else root. Areas are set in .agents/config.env.
set -euo pipefail

start="$(pwd -P)"
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/config.sh
. "$here/lib/config.sh"
cd "$ROOT"

scope="${1:-}"
if [ -z "$scope" ]; then
	dir="${CLAUDE_PROJECT_DIR:-$start}"
	dir="$(cd "$dir" 2>/dev/null && pwd -P || echo "$start")"
	scope=$(area_for_dir "$dir")
	[ -n "$scope" ] || scope=root
fi
if [ "$scope" != root ] && [ -z "$(area_path "$scope")" ]; then
	echo "error: scope must be root or one of: $(area_names | tr '\n' ' ')" >&2
	exit 2
fi

task=$("$here/task-key.sh")
branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "?")
repo=$(basename "$ROOT")

if [ "$scope" = root ]; then title="$repo"; else title="$repo $scope"; fi
echo "$title. Task: $task (branch $branch)"
echo "Repo context loads on demand. Do not scan the repo to get oriented."
handoff=".agents/logs/$task/handoff.md"
if [ -s "$handoff" ]; then
	echo "Handoff saved for $task ($(sed -n 's/^- saved: //p' "$handoff" | head -1)). Run /resume to continue from it."
elif [ -s .agents/logs/.latest ]; then
	last=$(head -1 .agents/logs/.latest)
	lf=".agents/logs/$last/handoff.md"
	[ -s "$lf" ] && echo "Latest handoff: $last ($(sed -n 's/^- saved: //p' "$lf" | head -1)). Run /resume to continue from it."
fi
echo

table=".agents/features.md"
rows=$(awk -F'|' '/^\| `[a-z0-9-]+` \|/ {
	for (i = 1; i <= NF; i++) { gsub(/^ +| +$/, "", $i); gsub(/`/, "", $i) }
	print $3 "\t" $2
}' "$table" 2>/dev/null || true)
echo "Features. Run /feature <key> when the task or the user names one:"
if [ -z "$rows" ]; then
	echo "  none yet. Fill .agents/features.md (run /setup-agents)."
else
	for a in $(printf '%s\n' "$rows" | cut -f1 | sort -u); do
		[ "$scope" = root ] || [ "$scope" = "$a" ] || [ "$a" = all ] || continue
		echo "  $a: $(printf '%s\n' "$rows" | awk -F'\t' -v a="$a" '$1 == a { printf "%s%s", s, $2; s = ", " }')"
	done
fi
echo

echo "Commands:"
for f in .agents/commands/*.md; do
	printf '  /%-17s %s\n' "$(basename "$f" .md)" "$(sed -n 's/^description: *"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$f" | head -1 | sed 's/\..*/./')"
done
echo

list_scripts() {
	local f
	for f in "$@"; do
		[ -f "$f" ] || continue
		case "$(basename "$f")" in task-key.sh | welcome.sh) continue ;; esac
		printf '  %-14s %s\n' "$(basename "$f")" "$(sed -n '2s/^# *//p' "$f" | cut -c1-90)"
	done
}
echo "Scripts:"
list_scripts .agents/scripts/*.sh
for name in $(area_names); do
	if [ "$scope" = root ] || [ "$scope" = "$name" ]; then
		path=$(area_path "$name")
		[ "$path" = "." ] || list_scripts "$path"/.agents/scripts/*.sh
	fi
done
echo

if [ -n "$DOCS" ]; then
	echo "Docs:"
	printf '%s\n' "$DOCS" | while IFS='|' read -r path area desc; do
		[ -n "$path" ] || continue
		[ "$scope" = root ] || [ "$area" = "$scope" ] || [ "$area" = all ] || continue
		printf '  %-34s %s\n' "$path" "$desc"
	done
	echo
fi
echo "Rules: end a session with /handoff. Restate a new task first (/restate). Name a feature -> /feature <key>. Log decisions and misreads with log.sh."

#!/usr/bin/env bash
# Save or show the handoff of a task, so a new session continues from the same point.
#
# Usage:
#   handoff.sh save [task]   read the agent's sections from stdin, add git facts, write the file
#   handoff.sh show [task]   print the handoff and what changed in git since it was saved
#   File: .agents/logs/<task>/handoff.md. <task> defaults to the key of the current branch.
#   show without a task, when the branch has no handoff, shows the latest one saved in the repo
#   (.agents/logs/.latest), so a new session finds it even when its branch name has no task key.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/config.sh
. "$here/lib/config.sh"
root="$(cd "$here/../.." && pwd)"
cd "$root"

cmd="${1:-}"
[ $# -gt 0 ] && shift
explicit="${1:-}"
task="${explicit:-$("$here/task-key.sh")}"
file="$root/.agents/logs/$task/handoff.md"
latest="$root/.agents/logs/.latest"

base=""
for cand in origin/master origin/main master main; do
	git rev-parse --verify --quiet "$cand^{commit}" >/dev/null && { base="$cand"; break; }
done

case "$cmd" in
save)
	[ ! -t 0 ] || { echo "error: pipe the handoff sections to stdin" >&2; exit 2; }
	body=$(cat)
	[ -n "$body" ] || { echo "error: empty handoff" >&2; exit 2; }
	mkdir -p "$(dirname "$file")"
	{
		echo "# Handoff: $task"
		echo
		echo "- saved: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
		echo "- branch: $(git rev-parse --abbrev-ref HEAD)"
		echo "- head: $(git rev-parse --short HEAD)"
		if [ -n "$base" ]; then
			echo "- commits ahead of $base: $(git rev-list --count "$base"..HEAD)"
			if [ -n "$MIGRATIONS_PATH" ]; then
				migs=$(git diff --name-only "$base"...HEAD -- "$MIGRATIONS_PATH" | tr '\n' ' ')
				echo "- migrations changed: ${migs:-none}"
			fi
		fi
		echo "- uncommitted:"
		porcelain=$(git status --short | head -30 || true)
		if [ -n "$porcelain" ]; then printf '%s\n' "$porcelain" | sed 's/^/  - /'; else echo "  - none"; fi
		echo "- task log: .agents/logs/$task/log.tsv"
		echo
		printf '%s\n' "$body"
	} >"$file"
	printf '%s\n' "$task" >"$latest"
	echo "saved ${file#"$root"/}"
	echo "In the new session run: /resume $task"
	;;
show)
	if [ ! -s "$file" ] && [ -z "$explicit" ] && [ -s "$latest" ]; then
		task=$(head -1 "$latest")
		file="$root/.agents/logs/$task/handoff.md"
		[ -s "$file" ] && echo "note: no handoff for this branch. Showing the latest one: $task"
	fi
	[ -s "$file" ] || { echo "no handoff for $task"; exit 0; }
	cat "$file"
	saved=$(sed -n 's/^- head: //p' "$file" | head -1)
	if [ -n "$saved" ] && git rev-parse --verify --quiet "$saved^{commit}" >/dev/null; then
		echo
		echo "## git since the handoff"
		since=$(git log --oneline "$saved"..HEAD | head -20 || true)
		[ -n "$since" ] && printf '%s\n' "$since" || echo "no new commits"
		now=$(git status --short | head -20 || true)
		[ -z "$now" ] || { echo "uncommitted now:"; printf '%s\n' "$now" | sed 's/^/  /'; }
	fi
	;;
*)
	sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
	exit 2
	;;
esac

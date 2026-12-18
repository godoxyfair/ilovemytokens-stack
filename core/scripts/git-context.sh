#!/usr/bin/env bash
# Task snapshot: commits, files, migrations and the task log. Read-only.
#
# Usage: git-context.sh [-b <base-ref>]
#   Base defaults to origin/master, then origin/main, then master.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/config.sh
. "$here/lib/config.sh"
cd "$here/../.."

base=""
if [ "${1:-}" = "-b" ]; then base="${2:?-b needs a ref}"; fi
if [ -z "$base" ]; then
	for cand in origin/master origin/main master main; do
		git rev-parse --verify --quiet "$cand^{commit}" >/dev/null && { base="$cand"; break; }
	done
fi
[ -n "$base" ] || { echo "warn: no base ref found (origin/master, origin/main, master, main); comparing with HEAD" >&2; base=HEAD; }

task=$("$here/task-key.sh")
echo "## task: $task"
echo "branch: $(git rev-parse --abbrev-ref HEAD)   base: $base"
echo
echo "## commits ahead of base"
git log --oneline "$base"..HEAD | head -30 || true
echo
echo "## changed files vs base (committed)"
git diff --stat "$base"...HEAD | tail -40
echo
echo "## uncommitted"
git status --short | head -40 || true
echo
if [ -n "$MIGRATIONS_PATH" ]; then
	echo "## migrations changed vs base"
	migs=$(git diff --name-only "$base"...HEAD -- "$MIGRATIONS_PATH")
	if [ -n "$migs" ]; then printf '%s\n' "$migs"; echo "NOTE: run the migrations before the code that needs them."; else echo none; fi
	echo
fi
echo "## decision log"
"$here/log.sh" show "$task"

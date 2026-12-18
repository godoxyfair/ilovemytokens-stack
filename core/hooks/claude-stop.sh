#!/usr/bin/env bash
# Claude Code Stop hook. Runs the verification of every area with changed files
# when the agent is about to finish. On failure exits 2 with the report on
# stderr, which blocks the stop and hands the report back to the agent.
#
# It looks at the files that changed, not at where the session started, so it
# works from any folder. It skips when stop_hook_active is set, so a failure
# that cannot be fixed cannot loop forever.
set -uo pipefail

cd "$(dirname "$0")/../.."

input=$(cat)
if printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
	exit 0
fi

report=$(.agents/scripts/verify.sh --changed 2>&1) && exit 0

printf 'Verification failed. Fix it before finishing.\n\n%s\n' "$report" >&2
exit 2

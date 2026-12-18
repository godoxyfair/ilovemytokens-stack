#!/usr/bin/env bash
# Claude Code Stop hook. When the context is nearly full, blocks the stop once
# and tells the agent to warn the user and write the handoff.
#
# Reads the token count of the last assistant message from the transcript.
# Settings: CONTEXT_LIMIT (tokens, default 200000) and CONTEXT_WARN_PCT (default 80) in
# .agents/config.env. The environment variables AGENT_CONTEXT_LIMIT and AGENT_CONTEXT_WARN_PCT
# override them. Fires once per session.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0

input=$(cat)
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$transcript" ] && [ -f "$transcript" ] && [ -n "$sid" ] || exit 0

CONTEXT_LIMIT="" CONTEXT_WARN_PCT=""
# shellcheck disable=SC1091
. "$(dirname "$0")/../scripts/lib/config.sh" 2>/dev/null || true
limit="${AGENT_CONTEXT_LIMIT:-${CONTEXT_LIMIT:-200000}}"
pct="${AGENT_CONTEXT_WARN_PCT:-${CONTEXT_WARN_PCT:-80}}"
[[ "$limit" =~ ^[0-9]+$ ]] && [ "$limit" -gt 0 ] || exit 0

used=$(tail -n 300 "$transcript" | jq -s '
	[.[] | select(.message.usage != null) | .message.usage] | last
	| ((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0))' 2>/dev/null)
[[ "$used" =~ ^[0-9]+$ ]] || exit 0
[ $((used * 100 / limit)) -ge "$pct" ] || exit 0

dir="${TMPDIR:-/tmp}/confighub-agents"
mkdir -p "$dir"
marker="$dir/context-guard-claude-$sid"
[ ! -e "$marker" ] || exit 0
touch "$marker"

cat >&2 <<MSG
The context is at $((used * 100 / limit))% ($used of $limit tokens). Do this now:
1. Tell the user in one sentence that the context is nearly full and that you are saving a handoff.
2. Follow .agents/commands/handoff.md to write the handoff.
3. Tell the user to start a new session and run /resume.
MSG
exit 2

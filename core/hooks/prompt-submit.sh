#!/usr/bin/env bash
# Runs on every user prompt, for Claude Code and Kiro.
#
# Usage: prompt-submit.sh <claude|kiro>
#   Reads the hook JSON from stdin (needs the prompt and a session id).
#   - First message of a session: Kiro also gets the welcome. Claude Code shows
#     the welcome with its SessionStart hook. A task message (40+ characters)
#     adds the restate question.
#   - Any message that asks to explain something adds the plain-explanation text.
#   Claude Code expects JSON on stdout. Kiro adds plain stdout to the context.
set -euo pipefail

tool="${1:-}"
case "$tool" in claude | kiro) ;; *) echo "usage: prompt-submit.sh <claude|kiro>" >&2; exit 2 ;; esac

# Without jq the prompt cannot be read. Stay silent: the session-start hook warns.
command -v jq >/dev/null 2>&1 || exit 0

here="$(cd "$(dirname "$0")/.." && pwd)/scripts"
input=$(cat)
prompt=$(printf '%s' "$input" | jq -r '.prompt // empty')
sid=$(printf '%s' "$input" | jq -r '.session_id // empty')
[ -n "$sid" ] || sid="${KIRO_SESSION_ID:-}"
[ -n "$prompt" ] || exit 0

parts=()

case "$prompt" in /*) ;; *)
	if [ -n "$sid" ]; then
		dir="${TMPDIR:-/tmp}/i-love-my-tokens-stack"
		mkdir -p "$dir"
		marker="$dir/first-$tool-$sid"
		if [ ! -e "$marker" ]; then
			touch "$marker"
			if [ "$tool" = kiro ]; then
				parts+=("This is the first message of the session. Start your reply by showing this welcome to the user, verbatim, in a code block.

$("$here/welcome.sh")")
			fi
			if [ "${#prompt}" -ge 40 ] && [[ "$prompt" != *"[skip-restate]"* ]]; then
				parts+=("$("$here/restate.sh")")
			fi
		fi
	fi
	;;
esac

explain=$("$here/explain.sh" "$prompt")
[ -z "$explain" ] || parts+=("$explain")

[ "${#parts[@]}" -gt 0 ] || exit 0

text=$(printf '%s\n\n' "${parts[@]}")
if [ "$tool" = claude ]; then
	jq -n --arg text "$text" '{ hookSpecificOutput: { hookEventName: "UserPromptSubmit", additionalContext: $text } }'
else
	printf '%s\n' "$text"
fi

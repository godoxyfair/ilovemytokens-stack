#!/usr/bin/env bash
# Claude Code SessionStart hook. Shows the welcome to the user and gives it to
# the agent as context. Does not read the repo: the agent loads context on demand.
set -euo pipefail

# Without jq the JSON cannot be built safely. Say so instead of failing silently.
if ! command -v jq >/dev/null 2>&1; then
	echo '{"systemMessage":"i-love-my-tokens-stack: jq is not installed, so the session welcome and hooks are off. Install it: brew install jq.","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"jq is not installed. The session welcome is off. Tell the user to install jq (brew install jq)."}}'
	exit 0
fi

text=$("$(cd "$(dirname "$0")/../.." && pwd)/.agents/scripts/welcome.sh")
jq -n --arg text "$text" '{
	systemMessage: $text,
	hookSpecificOutput: { hookEventName: "SessionStart", additionalContext: $text }
}'

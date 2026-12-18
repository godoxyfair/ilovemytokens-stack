#!/usr/bin/env bash
# Prints the instruction the session hooks give the agent on the first task message.
#
# Usage: restate.sh [--full]
#   Default: tell the agent to ask the user whether to explain its understanding first.
#   --full:  print the body of .agents/commands/restate.md (the /restate command).
set -euo pipefail

skill="$(cd "$(dirname "$0")/.." && pwd)/commands/restate.md"

if [ "${1:-}" = "--full" ]; then
	# Drop the front matter.
	awk 'BEGIN { c = 0 } /^---$/ && c < 2 { c++; next } c >= 2' "$skill"
	exit 0
fi

cat <<'MSG'
This is the first task message of the session. Before you read code or change anything, ask the user one question, in the user's language, and wait for the answer:

"Do you want me to first explain what I understood from the task?"

- If the user says yes, follow /restate: understood, plan, not clear, suggested improvements.
- If the user says no, start the work.
- Ask this once. Do not ask it again in this session.
MSG

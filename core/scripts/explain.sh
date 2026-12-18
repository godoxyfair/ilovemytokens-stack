#!/usr/bin/env bash
# Prints the plain-explanation instruction when a prompt asks to explain something.
#
# Usage: explain.sh "<prompt>"
#   Prints nothing when the prompt is not an explain request. A prompt that
#   starts with /, or contains [skip-explain], "подробно" or "in detail", is
#   not treated as one: the user wants the long answer.
set -euo pipefail

prompt="${1:-}"
lower=$(printf '%s' "$prompt" | tr '[:upper:]' '[:lower:]')

case "$lower" in /* | *"[skip-explain]"* | *"подробно"* | *"in detail"*) exit 0 ;; esac

pattern='объясни|объяснить|поясни|растолкуй|расскажи|что такое|что значит|как работает|как это работает|explain|what is |what does|how does|how do |walk me through|eli5'
printf '%s' "$lower" | grep -Eq "$pattern" || exit 0

cat <<'MSG'
The user asks for an explanation. Answer in plain, short words.

- Answer first. No greeting, no recap, no closing offer.
- Short sentences. One idea each. About 120 words, unless the user asks for more.
- No jargon. If you need a term, say what it means in a few words.
- Give one concrete example from this repo.
- Code, commands, paths and error messages stay exact.
- Reply in the user's language.
MSG

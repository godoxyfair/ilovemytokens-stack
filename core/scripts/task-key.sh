#!/usr/bin/env bash
# Prints the task key for the current branch: the ticket id if the branch name
# has one (feature/CFG-123-foo -> CFG-123), else the sanitized branch name.
# Sourced or run by the other scripts so logs and context share one key.
set -euo pipefail

branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo detached)
key=$(printf '%s' "$branch" | grep -oE '[A-Za-z][A-Za-z0-9]*-[0-9]+' | head -1 | tr '[:lower:]' '[:upper:]' || true)
[ -n "$key" ] || key=$(printf '%s' "$branch" | tr -c 'A-Za-z0-9._-\n' '-')
printf '%s\n' "$key"

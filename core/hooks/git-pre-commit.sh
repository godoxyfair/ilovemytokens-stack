#!/usr/bin/env bash
# Git pre-commit: run verify (check mode) for every area that has staged changes and
# no husky hook of its own (Java, Go, Python, or a Node area with lintTooling off).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../scripts/lib/config.sh
. "$here/../scripts/lib/config.sh"
for a in $AREAS; do
	name="${a%%=*}"; path="${a#*=}"
	[ -f "$ROOT/$path/.husky/pre-commit" ] && continue
	[ -n "$(git -C "$ROOT" diff --cached --name-only -- "$path")" ] || continue
	"$here/../scripts/verify.sh" "$name" --check || exit 1
done

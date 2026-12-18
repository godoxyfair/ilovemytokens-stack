#!/usr/bin/env bash
# Run the verification steps of an area, or of every area with changed files.
#
# Usage: verify.sh <area> [--check]
#        verify.sh --changed [--check]
#   Steps come from VERIFY_<area> in .agents/config.env ("name=command;name=command").
#   Each step runs in the area folder. Stops at the first failure, prints the tail
#   of its log, and exits 1. --check uses VERIFY_<area>_CHECK when it is set, so
#   no file changes. --changed prints nothing and exits 0 when no area changed.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/config.sh
. "$here/lib/config.sh"
cd "$ROOT"

check=0
target=""
for arg in "$@"; do
	case "$arg" in
	--check) check=1 ;;
	--changed) target="--changed" ;;
	-h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	-*) echo "error: unknown option: $arg" >&2; exit 2 ;;
	*) target="$arg" ;;
	esac
done
[ -n "$target" ] || { echo "usage: verify.sh <area>|--changed [--check]" >&2; exit 2; }

run_area() {
	local name="$1" path var cv steps step cmd label log
	path=$(area_path "$name")
	[ -n "$path" ] || { echo "error: unknown area: $name" >&2; exit 2; }
	var="VERIFY_${name}"
	if [ "$check" = 1 ]; then
		cv="VERIFY_${name}_CHECK"
		[ -z "${!cv:-}" ] || var="$cv"
	fi
	steps="${!var:-}"
	[ -n "$steps" ] || { echo "no verification set for $name (VERIFY_$name in .agents/config.env)"; return 0; }
	IFS=';' read -ra list <<<"$steps"
	for step in "${list[@]}"; do
		label="${step%%=*}"
		cmd="${step#*=}"
		log=$(mktemp)
		if (cd "$ROOT/$path" && bash -c "$cmd") >"$log" 2>&1; then
			echo "PASS $name:$label"
			rm -f "$log"
		else
			echo "FAIL $name:$label"
			grep -v '(unchanged)' "$log" | tail -n 60
			rm -f "$log"
			exit 1
		fi
	done
}

if [ "$target" = "--changed" ]; then
	ran=0
	for name in $(area_names); do
		path=$(area_path "$name")
		[ -n "$(git status --porcelain -- "$path" 2>/dev/null)" ] || continue
		run_area "$name"
		ran=1
	done
	[ "$ran" = 0 ] || echo "OK all changed areas passed"
else
	run_area "$target"
	echo "OK $target passed"
fi

#!/usr/bin/env bash
# Per-task log of decisions, misreads and repeated ad-hoc work.
#
# Usage:
#   log.sh add <kind> <what> <why> <evidence> <result>
#       kind: decision | misread | correction
#       decision   what=choice made, why=reason, evidence=what proves it, result=outcome
#       misread    what="understood X, user meant Y", why=cause of the gap,
#                  evidence=user's words, result=the solution that was right
#       correction user corrected the agent: what=mistake, why=cause, evidence, result=fix
#   log.sh adhoc <key> <description> <command>
#       Record that you improvised a standard operation. <key> is a short slug
#       (e.g. list-staging-migrations). On the 2nd time the same key appears,
#       in this task or any other, prints an ASK_USER line: relay it to the user.
#   log.sh show [task]    print the log (default: current task) for handoff
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
logs="$here/../logs"
task_key() { (cd "$here" && ./task-key.sh); }

# Cells stay on one line; a leading = + - @ would run as a formula in a
# spreadsheet, so prefix it with a quote.
clean() {
	local v
	v=$(printf '%s' "$1" | tr '\t\n\r' '   ')
	case "$v" in
	=* | +* | -* | @*) printf "'%s" "$v" ;;
	*) printf '%s' "$v" ;;
	esac
}

append() {
	local task file
	task=$(task_key)
	file="$logs/$task/log.tsv"
	mkdir -p "$logs/$task"
	[ -s "$file" ] || printf 'ts\tkind\twhat\twhy\tevidence\tresult\n' >>"$file"
	printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
		"$(clean "$1")" "$(clean "$2")" "$(clean "$3")" "$(clean "$4")" "$(clean "$5")" >>"$file"
	printf 'logged %s in %s\n' "$1" "${file#"$here"/../}"
}

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit "${1:-2}"; }

cmd="${1:-}"
[ $# -gt 0 ] && shift
case "$cmd" in
add)
	[ $# -eq 5 ] || usage
	case "$1" in decision | misread | correction) ;; *) echo "error: kind must be decision, misread or correction" >&2; exit 2 ;; esac
	append "$@"
	;;
adhoc)
	[ $# -eq 3 ] || usage
	append adhoc "$1" "$2" "$3" ""
	count=$(cat "$logs"/*/log.tsv 2>/dev/null | awk -F'\t' -v k="$(clean "$1")" '$2=="adhoc" && $3==k' | wc -l | tr -d ' ')
	if [ "$count" -ge 2 ]; then
		printf 'ASK_USER: "%s" has now been improvised %s times. Ask the user: "Хотите создать для этого скрипт в .agents/scripts/?" Do not create it without a yes.\n' "$1" "$count"
	fi
	;;
show)
	file="$logs/${1:-$(task_key)}/log.tsv"
	[ -s "$file" ] && cat "$file" || echo "no log for ${1:-$(task_key)}"
	;;
-h | --help) usage 0 ;;
*) usage ;;
esac

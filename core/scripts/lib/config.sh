#!/usr/bin/env bash
# Sourced by the agent scripts. Loads .agents/config.env of the repo.
#
# Sets AGENTS_DIR and ROOT. Reads AREAS ("name=path ..."), DOCS ("path|area|description"
# per line), MIGRATIONS_PATH, and VERIFY_<area> / VERIFY_<area>_CHECK ("step=command;step=command").
# Functions: area_names, area_path <name>, area_for_dir <abs-dir>.

AGENTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
ROOT="$(cd "$AGENTS_DIR/.." && pwd -P)"
AREAS=""
DOCS=""
MIGRATIONS_PATH=""
# shellcheck disable=SC1091
[ -f "$AGENTS_DIR/config.env" ] && . "$AGENTS_DIR/config.env"

area_names() {
	local a
	for a in $AREAS; do echo "${a%%=*}"; done
}

area_path() {
	local a
	for a in $AREAS; do
		if [ "${a%%=*}" = "$1" ]; then echo "${a#*=}"; fi
	done
	return 0
}

# The area whose folder contains the directory (longest path wins). Empty for the root.
area_for_dir() {
	local dir="$1" a name path best="" bestlen=0
	for a in $AREAS; do
		name="${a%%=*}"
		path="${a#*=}"
		[ "$path" = "." ] && continue
		case "$dir/" in
		"$ROOT/$path/"*)
			if [ "${#path}" -gt "$bestlen" ]; then best="$name"; bestlen="${#path}"; fi
			;;
		esac
	done
	printf '%s' "$best"
}

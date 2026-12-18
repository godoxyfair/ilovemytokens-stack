#!/usr/bin/env bash
# i-love-my-tokens-stack installer: puts the agent tooling (commands, scripts, hooks) into a repository
# and sets up Claude Code, OpenCode and Kiro for it.
#
# Usage:
#   install.sh detect <repo> [--out FILE]   look at the repo and write answers.json with detected defaults
#   install.sh apply  <repo> [--answers FILE] [--dry-run] [--copy-links] [--regen-config]
#   install.sh update <repo> [--dry-run] [--copy-links]    apply again from <repo>/.agents/answers.json
#   install.sh doctor <repo>                check that the installed tooling runs
#
#   The kit owns commands/, scripts/, hooks/ and README.md in <repo>/.agents/. apply and update
#   replace them. config.env, features.md and answers.json are yours: they are created once and
#   never overwritten (config.env is rewritten only with --regen-config).
#   Needs git and jq. Safe to run again.
set -euo pipefail

KIT="$(cd "$(dirname "$0")" && pwd)"
DRY=0
COPY_LINKS=0
REGEN=0

die() { echo "error: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is required"; }
say() { echo "$*"; }

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit "${1:-2}"; }

# ---------- helpers ----------

# Run a command, or only print it with --dry-run.
act() { if [ "$DRY" = 1 ]; then say "would: $*"; else "$@"; fi; }

# Write stdin to a file (print only with --dry-run).
put() {
	local file="$1"
	if [ "$DRY" = 1 ]; then cat >/dev/null; say "would write: $file"; return; fi
	mkdir -p "$(dirname "$file")"
	cat >"$file"
}

# Shell-safe value for a double-quoted assignment.
q() { printf '%s' "$1" | sed 's/[\\"$`]/\\&/g'; }

abs_repo() {
	local d="${1:-}"
	[ -n "$d" ] || usage
	[ -d "$d" ] || die "not a folder: $d"
	d="$(cd "$d" && pwd)"
	git -C "$d" rev-parse --show-toplevel >/dev/null 2>&1 || die "not a git repository: $d"
	git -C "$d" rev-parse --show-toplevel
}

stack_of() {
	local d="$1"
	if [ -f "$d/package.json" ]; then echo node
	elif [ -f "$d/pom.xml" ]; then echo maven
	elif [ -f "$d/build.gradle" ] || [ -f "$d/build.gradle.kts" ]; then echo gradle
	elif [ -f "$d/go.mod" ]; then echo go
	elif [ -f "$d/pyproject.toml" ] || [ -f "$d/requirements.txt" ]; then echo python
	fi
}

# A TypeScript project: tsconfig.json and typescript in package.json.
ts_project() { [ -f "$1/tsconfig.json" ] && jq -e '((.devDependencies // {}) + (.dependencies // {})) | has("typescript")' "$1/package.json" >/dev/null 2>&1; }

# Package manager of a JS folder, from its lock files: pnpm, yarn (alone or newer than package-lock.json), else npm.
pm_of() {
	local d="$1"
	if [ -f "$d/pnpm-lock.yaml" ] && [ ! -f "$d/package-lock.json" ]; then echo pnpm
	elif [ -f "$d/yarn.lock" ] && { [ ! -f "$d/package-lock.json" ] || [ "$d/yarn.lock" -nt "$d/package-lock.json" ]; }; then echo yarn
	else echo npm; fi
}

# Verification steps ("name=command;..."), run in the area folder. $2 = check mode (no file changes).
steps_for() {
	local d="$1" check="${2:-0}" st s out=""
	st=$(stack_of "$d")
	case "$st" in
	node)
		# a script counts only when it exists and is not the npm placeholder ("no test specified")
		has() { jq -e --arg s "$1" '(.scripts[$s] // "") | . != "" and (contains("no test specified") | not)' "$d/package.json" >/dev/null 2>&1; }
		if [ "$check" = 1 ]; then
			has check && out="check=npm run check"
		else
			has format && out="format=npm run format"
		fi
		for s in lint typecheck test; do has "$s" && out="${out:+$out;}$s=npm run $s"; done
		if ! has typecheck && ts_project "$d"; then
			out="${out:+$out;}typecheck=npx tsc --noEmit"
		elif ! has typecheck && has build; then
			out="${out:+$out;}build=npm run build"
		fi
		# nothing usable yet: the install adds a verify script (lint tooling), so point at it
		[ -n "$out" ] || out="verify=npm run verify"
		;;
	maven)
		if [ -x "$d/mvnw" ]; then out="build=./mvnw -q verify"; else out="build=mvn -q verify"; fi
		;;
	gradle)
		if [ -x "$d/gradlew" ]; then out="build=./gradlew check"; else out="build=gradle check"; fi
		;;
	go) out="vet=go vet ./...;test=go test ./..." ;;
	python) out="test=python -m pytest" ;;
	esac
	printf '%s' "$out"
}

first_heading() { sed -n 's/^# *//p' "$1" | head -1 | cut -c1-80; }

# ---------- detect ----------

cmd_detect() {
	local repo out="" 
	repo=$(abs_repo "${1:-}"); shift || true
	while [ $# -gt 0 ]; do
		case "$1" in
		--out) out="${2:?--out needs a file}"; shift 2 ;;
		*) die "unknown option: $1" ;;
		esac
	done
	[ -n "$out" ] || out="$repo/.agents/answers.json"

	# areas
	local areas='[]' d name st path
	local cands="."
	for d in "$repo"/*/; do
		d="${d%/}"; name=$(basename "$d")
		case "$name" in node_modules | .git | .agents | docs | dist | build | target | vendor) continue ;; esac
		cands="$cands $name"
	done
	for path in $cands; do
		d="$repo/$path"
		[ "$path" = "." ] && d="$repo"
		st=$(stack_of "$d")
		[ -n "$st" ] || continue
		if [ "$path" = "." ]; then name=$(basename "$repo" | tr -c 'A-Za-z0-9\n' '_'); else name=$(printf '%s' "$path" | tr -c 'A-Za-z0-9\n' '_'); fi
		areas=$(printf '%s' "$areas" | jq -c --arg n "$name" --arg p "$path" --arg s "$st" \
			--arg v "$(steps_for "$d" 0)" --arg c "$(steps_for "$d" 1)" \
			'. + [{name:$n, path:$p, stack:$s, verify:$v, verifyCheck:(if $c == $v then "" else $c end), figma:false, lintTooling:($s == "node")}]')
	done

	# migrations
	local mig="" m
	for m in db/migration db/migrations migrations src/main/resources/db/migration src/main/resources/db/changelog; do
		if [ -d "$repo/$m" ]; then mig="$m"; break; fi
		for d in "$repo"/*/; do
			[ -d "${d}$m" ] && { mig="$(basename "${d%/}")/$m"; break 2; }
		done
	done

	# docs
	local docs='[]' f rel area desc n
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		rel="${f#"$repo"/}"
		area=all
		n=$(printf '%s' "$areas" | jq -r 'length')
		if [ "$n" = 1 ]; then area=$(printf '%s' "$areas" | jq -r '.[0].name'); fi
		for path in $(printf '%s' "$areas" | jq -r '.[] | select(.path != ".") | .path'); do
			case "$rel" in "$path"/*) area=$(printf '%s' "$areas" | jq -r --arg p "$path" '.[] | select(.path == $p) | .name') ;; esac
		done
		for path in $(printf '%s' "$areas" | jq -r '.[].name'); do
			case "$(basename "$rel" | tr '[:upper:]' '[:lower:]')" in *"$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')"*) area="$path" ;; esac
		done
		desc=$(first_heading "$f")
		docs=$(printf '%s' "$docs" | jq -c --arg p "$rel" --arg a "$area" --arg d "$desc" '. + [{path:$p, area:$a, description:$d}]')
	done < <(find "$repo" -maxdepth 3 -type f \( -iname 'ARCHITECTURE*.md' -o -iname '*_ARCHITECTURE.md' \) -not -path '*/node_modules/*' -not -path '*/.git/*' | sort | head -8)

	# feature list candidates
	local cand='[]'
	for f in docs/features/README.md FEATURES.md docs/FEATURES.md; do
		[ -f "$repo/$f" ] && cand=$(printf '%s' "$cand" | jq -c --arg f "$f" '. + [$f]')
	done

	# agents
	local ag='[]'
	{ [ -d "$repo/.claude" ] || command -v claude >/dev/null 2>&1; } && ag=$(printf '%s' "$ag" | jq -c '. + ["claude"]')
	{ [ -d "$repo/.opencode" ] || command -v opencode >/dev/null 2>&1; } && ag=$(printf '%s' "$ag" | jq -c '. + ["opencode"]')
	{ [ -d "$repo/.kiro" ] || command -v kiro-cli >/dev/null 2>&1; } && ag=$(printf '%s' "$ag" | jq -c '. + ["kiro"]')
	[ "$ag" != '[]' ] || ag='["claude","opencode"]'

	local sub
	sub=$(printf '%s' "$areas" | jq '[.[] | select(.path != ".")] | length > 0')

	local md=AGENTS.md
	[ -f "$repo/AGENTS.md" ] || [ ! -f "$repo/CLAUDE.md" ] || md=CLAUDE.md

	# context limit: look where the agents keep it. Unknown stays null and /setup-agents asks.
	local ctx_limit="" ctx_src=""
	if [ -n "${AGENT_CONTEXT_LIMIT:-}" ]; then
		ctx_limit="$AGENT_CONTEXT_LIMIT"; ctx_src="env AGENT_CONTEXT_LIMIT"
	else
		local cf m
		for cf in "$repo/.claude/settings.json" "$repo/.claude/settings.local.json" "$HOME/.claude/settings.json"; do
			[ -f "$cf" ] || continue
			m=$(jq -r '.model // empty' "$cf" 2>/dev/null)
			case "$m" in *"[1m]"*) ctx_limit=1000000; ctx_src="$cf (model $m)"; break ;; esac
		done
		if [ -z "$ctx_limit" ]; then
			for cf in "$repo/opencode.json" "$HOME/.config/opencode/opencode.json"; do
				[ -f "$cf" ] || continue
				m=$(jq -r '[.. | objects | .limit?.context? | select(type == "number")] | min // empty' "$cf" 2>/dev/null)
				[ -z "$m" ] || { ctx_limit="$m"; ctx_src="$cf (limit.context)"; break; }
			done
		fi
	fi

	mkdir -p "$(dirname "$out")"
	jq -n --arg ctxl "$ctx_limit" --arg ctxs "$ctx_src" --argjson agents "$ag" --argjson areas "$areas" --arg mig "$mig" --argjson docs "$docs" \
		--argjson cand "$cand" --argjson sub "$sub" --arg md "$md" \
		--arg kiro "$(basename "$repo" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9\n' '-')" '{
		"_help": "Edit, then run: install.sh apply <repo>. Each section answers one question of /setup-agents.",
		agents: $agents,
		startInAreaFolders: $sub,
		areas: $areas,
		migrationsPath: (if $mig == "" then null else $mig end),
		docs: $docs,
		features: { mode: "create", existingFile: null, candidates: $cand },
		agentsMd: { file: $md },
		kiroAgentName: $kiro,
		ignoreLogs: false,
		contextGuard: {
			enabled: true,
			limit: (if $ctxl == "" then null else ($ctxl | tonumber) end),
			limitSource: (if $ctxs == "" then null else $ctxs end),
			warnPct: 80
		}
	}' >"$out"
	say "wrote $out"
	jq -r '"agents: " + (.agents | join(", ")),
		"areas: " + ((.areas | map(.name + " (" + .stack + ", path " + .path + ")")) | join("; ")),
		"migrations: " + (.migrationsPath // "none found"),
		"docs: " + ((.docs | map(.path)) | join(", ")),
		"feature list candidates: " + ((.features.candidates) | join(", ")),
		"context limit: " + (if .contextGuard.limit then ((.contextGuard.limit | tostring) + " tokens, from " + .contextGuard.limitSource) else "not found (ask the user)" end)' "$out"
}

# ---------- apply ----------

managed_block() {
	local file="$1" block="$KIT/templates/agents-block.md" tmp
	if [ ! -f "$file" ]; then
		{ printf '# %s\n\n' "$(basename "$REPO")"; cat "$block"; } | put "$file"
		return
	fi
	if grep -q '<!-- i-love-my-tokens-stack:start -->' "$file"; then
		[ "$DRY" = 1 ] && { say "would update block in: $file"; return; }
		tmp=$(mktemp)
		awk -v blockfile="$block" '
			/<!-- i-love-my-tokens-stack:start -->/ { while ((getline line < blockfile) > 0) print line; skip = 1; next }
			/<!-- i-love-my-tokens-stack:end -->/ { skip = 0; next }
			!skip { print }' "$file" >"$tmp"
		cat "$tmp" >"$file"; rm -f "$tmp"
	else
		[ "$DRY" = 1 ] && { say "would append block to: $file"; return; }
		{ printf '\n'; cat "$block"; } >>"$file"
	fi
}

# Add a hook entry to a Claude Code settings file, replacing earlier kit entries of the same event.
claude_settings() {
	local dir="$1" depth="$2" verify="$3" guard="${4:-false}" prefix="" i file tmp
	for ((i = 0; i < depth; i++)); do prefix="../$prefix"; done
	prefix="\"\$CLAUDE_PROJECT_DIR\"/${prefix}.agents/hooks"
	file="$dir/.claude/settings.json"
	if [ "$DRY" = 1 ]; then say "would merge hooks into: $file"; return; fi
	mkdir -p "$dir/.claude"
	[ -s "$file" ] || echo '{}' >"$file"
	tmp=$(mktemp)
	jq --arg p "$prefix" --argjson verify "$verify" --argjson guard "$guard" '
		def add($ev; $cmd; $timeout):
			.hooks[$ev] = (((.hooks[$ev] // []) | map(select(((.hooks // []) | map(.command // "") | map(contains(".agents/hooks/")) | any) | not)))
				+ [{hooks: [{type: "command", command: $cmd} + (if $timeout > 0 then {timeout: $timeout} else {} end)]}]);
		.hooks = (.hooks // {})
		| add("SessionStart"; $p + "/claude-session-start.sh"; 0)
		| add("UserPromptSubmit"; $p + "/prompt-submit.sh claude"; 0)
		| (if $verify then add("Stop"; $p + "/claude-stop.sh"; 300) else . end)
		| (if $guard then .hooks.Stop = (((.hooks.Stop // []) | map(select(((.hooks // []) | map(.command // "") | map(contains("claude-context-guard")) | any) | not))) + [{hooks: [{type: "command", command: ($p + "/claude-context-guard.sh")}]}]) else . end)' "$file" >"$tmp" || { rm -f "$tmp"; die "cannot merge $file"; }
	cat "$tmp" >"$file"; rm -f "$tmp"
}

link_commands() {
	local tooldir="$1" name="${2:-commands}" target="$REPO/$1/${2:-commands}"
	act mkdir -p "$REPO/$tooldir"
	if [ -L "$target" ]; then
		act rm "$target"
	elif [ -d "$target" ]; then
		act cp -R "$REPO/.agents/commands/." "$target/"
		return
	fi
	if [ "$COPY_LINKS" = 1 ]; then
		act cp -R "$REPO/.agents/commands" "$target"
	else
		act ln -s ../.agents/commands "$target"
	fi
}

cmd_apply() {
	REPO=$(abs_repo "${1:-}"); shift || true
	local answers=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--answers) answers="${2:?--answers needs a file}"; shift 2 ;;
		--dry-run) DRY=1; shift ;;
		--copy-links) COPY_LINKS=1; shift ;;
		--regen-config) REGEN=1; shift ;;
		*) die "unknown option: $1" ;;
		esac
	done
	[ -n "$answers" ] || answers="$REPO/.agents/answers.json"
	if [ ! -f "$answers" ]; then
		say "no answers file; using detected defaults"
		answers=$(mktemp)
		cmd_detect "$REPO" --out "$answers" >/dev/null
	fi
	jq -e . "$answers" >/dev/null 2>&1 || die "answers file is not valid JSON: $answers"

	local A="$REPO/.agents"
	say "installing i-love-my-tokens-stack $(cat "$KIT/VERSION") into $REPO"

	# 1. core files owned by the kit
	act mkdir -p "$A"
	act cp -R "$KIT/core/." "$A/"
	[ "$DRY" = 1 ] || chmod +x "$A"/scripts/*.sh "$A"/hooks/*.sh 2>/dev/null || true
	cat "$KIT/templates/README.md.tmpl" | put "$A/README.md"
	printf '%s\n' "$(cat "$KIT/VERSION")" | put "$A/.kit-version"

	# 2. modules
	local name path
	while IFS=$'\t' read -r name path; do
		[ -n "$name" ] || continue
		act mkdir -p "$REPO/$path/.agents/scripts"
		act cp "$KIT/modules/figma/figma.sh" "$REPO/$path/.agents/scripts/figma.sh"
		[ "$DRY" = 1 ] || chmod +x "$REPO/$path/.agents/scripts/figma.sh"
	done < <(jq -r '.areas[] | select(.figma == true) | [.name, .path] | @tsv' "$answers")

	# 3. config.env (yours: created once)
	if [ ! -f "$A/config.env" ] || [ "$REGEN" = 1 ]; then
		{
			echo "# Generated by i-love-my-tokens-stack. Yours: edit freely. Rewritten only with install.sh apply --regen-config."
			echo "# AREAS: name=path. VERIFY_<name>: steps \"step=command;step=command\", run in the area folder."
			printf 'AREAS="%s"\n' "$(jq -r '[.areas[] | .name + "=" + .path] | join(" ")' "$answers")"
			while IFS=$'\t' read -r name verify check; do
				[ -n "$name" ] || continue
				printf 'VERIFY_%s="%s"\n' "$name" "$(q "$verify")"
				[ -z "$check" ] || printf 'VERIFY_%s_CHECK="%s"\n' "$name" "$(q "$check")"
			done < <(jq -r '.areas[] | [.name, (.verify // ""), (.verifyCheck // "")] | @tsv' "$answers")
			printf 'MIGRATIONS_PATH="%s"\n' "$(q "$(jq -r '.migrationsPath // ""' "$answers")")"
			echo '# Context guard: warn and write a handoff at CONTEXT_WARN_PCT percent of CONTEXT_LIMIT tokens.'
			printf 'CONTEXT_LIMIT="%s"\n' "$(jq -r '.contextGuard.limit // ""' "$answers")"
			printf 'CONTEXT_WARN_PCT="%s"\n' "$(jq -r '.contextGuard.warnPct // 80' "$answers")"
			echo 'DOCS="'"$(jq -r '.docs[] | .path + "|" + .area + "|" + (.description // "")' "$answers" | while IFS= read -r l; do q "$l"; printf '\n'; done)"'"'
		} | put "$A/config.env"
	else
		say "kept $A/config.env (yours). Use --regen-config to rewrite it from the answers."
	fi

	# 4. features.md (yours: created once)
	if [ ! -f "$A/features.md" ]; then put "$A/features.md" <"$KIT/templates/features.md.tmpl"; else say "kept $A/features.md (yours)"; fi

	# 5. answers.json (yours)
	if [ "$answers" != "$A/answers.json" ]; then jq . "$answers" | put "$A/answers.json"; fi

	# 6. AGENTS.md block
	local mdfile
	mdfile="$REPO/$(jq -r '.agentsMd.file // "AGENTS.md"' "$answers")"
	managed_block "$mdfile"

	# 7. agent adapters
	local verify_any agents sub
	verify_any=$(jq '[.areas[] | select((.verify // "") != "")] | length > 0' "$answers")
	agents=$(jq -r '.agents[]' "$answers")
	sub=$(jq -r '.startInAreaFolders' "$answers")
	local guard
	guard=$(jq -r '.contextGuard.enabled // false' "$answers")

	for ag in $agents; do
		case "$ag" in
		claude)
			link_commands .claude
			claude_settings "$REPO" 0 "$verify_any" "$guard"
			if [ "$sub" = true ]; then
				while IFS=$'\t' read -r path depth; do
					[ "$path" = "." ] || claude_settings "$REPO/$path" "$depth" "$verify_any" "$guard"
				done < <(jq -r '.areas[] | [.path, (.path | split("/") | length)] | @tsv' "$answers")
			fi
			if [ "$(basename "$mdfile")" = AGENTS.md ] && [ ! -f "$REPO/CLAUDE.md" ]; then
				printf '@AGENTS.md\n' | put "$REPO/CLAUDE.md"
			fi
			;;
		opencode)
			link_commands .opencode
			printf 'export { SessionStart } from "../../.agents/hooks/opencode-session-start.js";\n' | put "$REPO/.opencode/plugins/session-start.js"
			if [ "$guard" = true ]; then
				printf 'export { ContextGuard } from "../../.agents/hooks/opencode-context-guard.js";\n' | put "$REPO/.opencode/plugins/context-guard.js"
			fi
			if [ "$verify_any" = true ]; then
				printf 'export { VerifyOnIdle } from "../../.agents/hooks/opencode-verify.js";\n' | put "$REPO/.opencode/plugins/verify.js"
			fi
			;;
		kiro)
			link_commands .kiro prompts
			kiro_agent "$answers" "$verify_any"
			# Kiro looks for .kiro/ only in the folder where it starts: link the same prompts and agents into each area.
			if [ "$sub" = true ]; then
				while IFS=$'\t' read -r path depth; do
					[ "$path" = "." ] && continue
					up="../"; for ((i = 0; i < depth; i++)); do up="../$up"; done
					act mkdir -p "$REPO/$path/.kiro"
					for item in prompts agents; do
						if [ -d "$REPO/$path/.kiro/$item" ] && [ ! -L "$REPO/$path/.kiro/$item" ]; then
							say "warning: $path/.kiro/$item is a real folder; left as it is. Copy the kit's files there to use them from $path/."
						else
							act ln -sfn "${up}.kiro/$item" "$REPO/$path/.kiro/$item"
						fi
					done
				done < <(jq -r '.areas[] | [.path, (.path | split("/") | length)] | @tsv' "$answers")
			fi
			;;
		*) say "warning: unknown agent in answers: $ag" ;;
		esac
	done

	# 8. .gitignore
	gitignore_add ".agents/tmp/"
	[ "$(jq -r '.ignoreLogs' "$answers")" != true ] || gitignore_add ".agents/logs/"

	# 9. JS lint tooling (eslint, prettier, husky pre-commit running `npm run verify`) for node areas
	# git has one core.hooksPath, so the first area owns husky and its hook runs the others too
	local owner=""
	while IFS=$'\t' read -r name path; do
		[ -n "$name" ] || continue
		[ -n "$owner" ] || owner="$path"
		ensure_js_tooling "$name" "$path" "$owner"
	done < <(jq -r '.areas[] | select(.stack == "node" and .lintTooling != false) | [.name, .path] | @tsv' "$answers")

	# 10. git pre-commit for areas husky does not cover (non-Node stacks, or lintTooling off)
	if [ "$(jq '[.areas[] | select(.stack != "node" or .lintTooling == false) | select((.verify // "") != "")] | length > 0' "$answers")" = true ]; then
		ensure_git_hook "$answers"
	fi

	say "done. Next: fill .agents/features.md (run /setup-agents), then: $KIT/install.sh doctor $REPO"
}

gitignore_add() {
	local line="$1" gi="$REPO/.gitignore"
	[ "$DRY" = 1 ] && { say "would ensure .gitignore has: $line"; return; }
	[ -f "$gi" ] && grep -qxF "$line" "$gi" && return 0
	printf '\n%s\n' "$line" >>"$gi"
}

kiro_agent() {
	local answers="$1" name file tmp cmd
	name=$(jq -r '.kiroAgentName // "i-love-my-tokens-stack"' "$answers")
	file="$REPO/.kiro/agents/$name.json"
	cmd='bash "$(git rev-parse --show-toplevel)/.agents/hooks/prompt-submit.sh" kiro'
	if [ "$DRY" = 1 ]; then say "would write Kiro agent: $file"; else
		mkdir -p "$(dirname "$file")"
		[ -s "$file" ] || jq -n --arg n "$name" '{name: $n, description: "Agent with session welcome, restate question and plain explanations.", tools: ["*"]}' >"$file"
		tmp=$(mktemp)
		jq --arg c "$cmd" '.hooks = (.hooks // {}) | .hooks.userPromptSubmit = (((.hooks.userPromptSubmit // []) | map(select((.command // "") | contains(".agents/hooks/") | not))) + [{command: $c}])' "$file" >"$tmp" \
			|| { rm -f "$tmp"; die "cannot merge $file"; }
		cat "$tmp" >"$file"; rm -f "$tmp"
	fi
	# Make sure git keeps the agent file and the prompts link when .kiro/ is ignored.
	if [ "$DRY" != 1 ] && git -C "$REPO" check-ignore -q ".kiro/agents/$name.json" 2>/dev/null; then
		if grep -qxE '\.kiro/?' "$REPO/.gitignore" 2>/dev/null; then
			sed -i.bak -E 's#^\.kiro/?$#.kiro/*\n!.kiro/agents/\n!.kiro/prompts#' "$REPO/.gitignore" && rm -f "$REPO/.gitignore.bak"
		else
			say "warning: .kiro/agents/$name.json is git-ignored by a rule I could not change. Add '!.kiro/agents/' to .gitignore."
		fi
	fi
	say "Kiro: start it with: kiro-cli chat --agent $name"
}

# Make sure a node area has eslint, prettier and a husky pre-commit hook that runs `npm run verify`.
# Adds only what is missing; existing configs and scripts win. Does not run npm install.
ensure_js_tooling() {
	local name="$1" path="$2" owner="$3" d="$REPO/$2" up="" seg prepare hook pj tmp added="" is_owner=0
	pj="$d/package.json"
	[ -f "$pj" ] || return 0
	[ "$path" = "$owner" ] && is_owner=1
	has_file() { local g; for g in "$@"; do compgen -G "$d/$g" >/dev/null && return 0; done; return 1; }

	if ! has_file '.prettierrc*' 'prettier.config.*' && ! jq -e '.prettier' "$pj" >/dev/null 2>&1; then
		printf '{\n\t"singleQuote": true\n}\n' | put "$d/.prettierrc.json"; added="$added prettier-config"
	fi
	has_file '.prettierignore' || { printf 'dist\nbuild\ncoverage\n' | put "$d/.prettierignore"; }
	if ! has_file 'eslint.config.*' '.eslintrc*' && ! jq -e '.eslintConfig' "$pj" >/dev/null 2>&1; then
		printf 'import js from "@eslint/js";\nimport globals from "globals";\n\nexport default [\n\t{ ignores: ["dist", "build", "coverage"] },\n\tjs.configs.recommended,\n\t{ languageOptions: { globals: { ...globals.node, ...globals.browser } } },\n];\n' | put "$d/eslint.config.mjs"
		added="$added eslint-config"
	fi

	# husky: hooks run from the git root, so cd into the area first
	if [ "$path" != "." ]; then
		IFS=/ read -ra segs <<<"$path"
		for seg in "${segs[@]}"; do up="../$up"; done
		prepare="cd ${up%/} && husky $path/.husky"
		hook="cd $path && npm run verify"
		other='(cd "$(git rev-parse --show-toplevel)/'"$path"'" && npm run verify) || exit 1'
	else
		prepare="husky"
		hook="npm run verify"
		other='(cd "$(git rev-parse --show-toplevel)" && npm run verify) || exit 1'
	fi
	if [ "$is_owner" = 1 ]; then
		if [ ! -f "$d/.husky/pre-commit" ]; then
			printf '%s\n' "$hook" | put "$d/.husky/pre-commit"
			[ "$DRY" = 1 ] || chmod +x "$d/.husky/pre-commit"
			added="$added husky-pre-commit"
		elif ! grep -q 'verify' "$d/.husky/pre-commit"; then
			say "warning: $path/.husky/pre-commit exists and does not run verify. Add: $hook"
		fi
	else
		# another area owns husky: its hook runs this area's verify too
		local oh="$REPO/$owner/.husky/pre-commit"
		if [ "$DRY" = 1 ]; then say "would add $path to the husky hook of $owner"
		elif [ -f "$oh" ] && ! grep -qF "/$path\" && npm run verify" "$oh"; then printf '%s\n' "$other" >>"$oh"; added="$added husky-hook-of-$owner"; fi
	fi

	if [ "$DRY" = 1 ]; then say "would add eslint, prettier, husky and the verify script to $path/package.json"; return; fi
	tmp=$(mktemp)
	local ts=false; ts_project "$d" && ts=true
	jq --arg prep "$prepare" --argjson owner "$is_owner" --argjson ts "$ts" '
		def real($s): ((.scripts[$s] // "") | . != "" and (contains("no test specified") | not));
		def missing($defaults; $have): $defaults | with_entries(select(.key | in($have) | not));
		.scripts = ((.scripts // {}) as $e | $e + missing({lint: "eslint .", format: "prettier --write .", "format:check": "prettier --check ."}; $e))
		| (if $ts and (.scripts.typecheck // "") == "" then .scripts.typecheck = "tsc --noEmit" else . end)
		| (if $owner == 1 then .scripts.prepare = (if (.scripts.prepare // "") == "" or .scripts.prepare == "husky" then $prep else .scripts.prepare end) else . end)
		| .scripts.verify //= (["npm run format:check", "npm run lint"]
			+ (if real("typecheck") then ["npm run typecheck"] else [] end)
			+ (if real("test") then ["npm run test"] else [] end) | join(" && "))
		| .devDependencies = ((.devDependencies // {}) as $e | $e + missing({"@eslint/js": "^9", eslint: "^9", globals: "^15", prettier: "^3"} + (if $owner == 1 then {husky: "^9"} else {} end); $e) | to_entries | sort_by(.key) | from_entries)' "$pj" >"$tmp" \
		|| { rm -f "$tmp"; die "cannot update $pj"; }
	if cmp -s "$tmp" "$pj"; then rm -f "$tmp"; else cat "$tmp" >"$pj"; rm -f "$tmp"; added="$added package.json"; fi
	if [ "$is_owner" = 1 ]; then
		jq -e '.scripts.prepare | contains("husky")' "$pj" >/dev/null 2>&1 \
			|| say "warning: $path/package.json has its own prepare script without husky. Add '$prepare' to it."
	fi
	local pm; pm=$(pm_of "$d")
	[ -z "$added" ] || say "js tooling in $path:$added. Run: (cd $path && $pm install && $pm run format)"
}

# Run .agents/hooks/git-pre-commit.sh on commit. Goes into an existing husky hook (husky owns
# core.hooksPath), else into .git/hooks/pre-commit. Never replaces a hook it did not write.
ensure_git_hook() {
	local answers="$1" line='"$(git rev-parse --show-toplevel)/.agents/hooks/git-pre-commit.sh" || exit 1' path f hooks_dir
	local found=0
	while read -r path; do
		f="$REPO/$path/.husky/pre-commit"
		[ -f "$f" ] || continue
		found=1
		grep -qF 'git-pre-commit.sh' "$f" || { [ "$DRY" = 1 ] && say "would add the git hook to: $f" || printf '%s\n' "$line" >>"$f"; }
	done < <(jq -r '.areas[] | select(.stack == "node" and .lintTooling != false) | .path' "$answers")
	[ "$found" = 0 ] || return 0
	hooks_dir=$(git -C "$REPO" rev-parse --path-format=absolute --git-path hooks)
	f="$hooks_dir/pre-commit"
	if [ -f "$f" ] && ! grep -qF 'git-pre-commit.sh' "$f"; then
		say "warning: $f exists. Add this line to it: $line"; return 0
	fi
	printf '#!/usr/bin/env bash\n%s\n' "$line" | put "$f"
	[ "$DRY" = 1 ] || chmod +x "$f"
}

# ---------- update / doctor ----------

cmd_update() {
	local repo
	repo=$(abs_repo "${1:-}")
	[ -f "$repo/.agents/answers.json" ] || die "no .agents/answers.json in $repo. Run apply first."
	cmd_apply "$@"
}

cmd_doctor() {
	local repo fails=0 A
	repo=$(abs_repo "${1:-}")
	A="$repo/.agents"
	check() { # name command...
		local n="$1"; shift
		if "$@" >/dev/null 2>&1; then say "PASS $n"; else say "FAIL $n"; fails=$((fails + 1)); fi
	}
	check "config.env loads" bash -c ". '$A/scripts/lib/config.sh' && [ -n \"\$AREAS\" ]"
	check "welcome.sh runs" "$A/scripts/welcome.sh"
	check "feature.sh runs" "$A/scripts/feature.sh"
	check "git-context.sh runs" "$A/scripts/git-context.sh"
	check "scripts have valid syntax" bash -c "for f in '$A'/scripts/*.sh '$A'/scripts/lib/*.sh '$A'/hooks/*.sh; do bash -n \"\$f\" || exit 1; done"
	check "verify.sh --help runs" "$A/scripts/verify.sh" --help
	local name
	for name in $(bash -c ". '$A/scripts/lib/config.sh'; area_names"); do
		check "verification set for area: $name" bash -c ". '$A/scripts/lib/config.sh'; v=\"VERIFY_$name\"; [ -n \"\${!v:-}\" ]"
	done
	local jname jpath
	if [ -f "$A/answers.json" ]; then
		while IFS=$'\t' read -r jname jpath; do
			[ -n "$jname" ] || continue
			check "$jname: prettier config" bash -c "cd '$repo/$jpath' && { compgen -G '.prettierrc*' || compgen -G 'prettier.config.*' || jq -e .prettier package.json; }"
			check "$jname: eslint config" bash -c "cd '$repo/$jpath' && { compgen -G 'eslint.config.*' || compgen -G '.eslintrc*' || jq -e .eslintConfig package.json; }"
			check "$jname: npm script verify" jq -e '.scripts.verify' "$repo/$jpath/package.json"
			pat='^npm run verify'; [ "$jpath" = . ] || pat="$jpath\"? && npm run verify"
			check "$jname: a husky pre-commit runs its verify" bash -c 'cd "$1" && find . -maxdepth 4 -path "*/.husky/pre-commit" -not -path "*/node_modules/*" | xargs grep -qsE -- "$2"' _ "$repo" "$pat"
			check "$jname: husky is active (npm install ran)" bash -c "git -C '$repo' config core.hooksPath | grep -q husky"
		done < <(jq -r '.areas[] | select(.stack == "node" and .lintTooling != false) | [.name, .path] | @tsv' "$A/answers.json")
	fi
	if [ -f "$A/answers.json" ] && [ "$(jq '[.areas[] | select(.stack != "node" or .lintTooling == false) | select((.verify // "") != "")] | length > 0' "$A/answers.json")" = true ]; then
		check "git pre-commit runs the kit hook for non-husky areas" bash -c "cd '$repo' && grep -rqF git-pre-commit.sh \$(git rev-parse --git-path hooks)/pre-commit */.husky/pre-commit .husky/pre-commit 2>/dev/null"
	fi
	check "context guard limit is set (CONTEXT_LIMIT in config.env)" bash -c ". '$A/scripts/lib/config.sh'; [ -n \"\${CONTEXT_LIMIT:-}\" ]"
	check "task-key.sh runs" "$A/scripts/task-key.sh"
	check "explain.sh detects a request" bash -c "[ -n \"\$('$A/scripts/explain.sh' 'explain how it works')\" ]"
	check "explain.sh ignores a task" bash -c "[ -z \"\$('$A/scripts/explain.sh' 'rename the button')\" ]"
	check "prompt-submit.sh claude output is JSON" bash -c "echo '{\"session_id\":\"doctor\",\"prompt\":\"explain how this works please\"}' | '$A/hooks/prompt-submit.sh' claude | jq -e . "
	local f
	for f in "$repo"/.claude/settings.json "$repo"/*/.claude/settings.json; do
		[ -f "$f" ] && check "valid JSON: ${f#"$repo"/}" jq -e . "$f"
	done
	for f in "$repo"/.kiro/agents/*.json; do
		[ -f "$f" ] && check "valid JSON: ${f#"$repo"/}" jq -e . "$f"
	done
	if command -v bun >/dev/null 2>&1; then
		for f in "$repo"/.opencode/plugins/*.js; do
			[ -f "$f" ] && check "plugin loads: ${f#"$repo"/}" bash -c "cd '$(dirname "$f")' && bun -e \"import('./$(basename "$f")').then(m => { if (!Object.keys(m).length) process.exit(1) })\""
		done
	fi
	[ "$fails" = 0 ] && say "all checks passed" || { say "$fails check(s) failed"; exit 1; }
}

# ---------- main ----------

need git
need jq
cmd="${1:-}"
[ $# -gt 0 ] && shift
case "$cmd" in
detect) cmd_detect "$@" ;;
apply) cmd_apply "$@" ;;
update) cmd_update "$@" ;;
doctor) cmd_doctor "$@" ;;
-h | --help) usage 0 ;;
*) usage ;;
esac

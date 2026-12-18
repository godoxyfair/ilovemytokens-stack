#!/usr/bin/env bash
# Install the kit into a scratch Java + Node repository and check the result.
# Usage: tests/run.sh      Exits 1 at the first failed check.
set -euo pipefail

KIT="$(cd "$(dirname "$0")/.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
expect() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
expect_not() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$n"; else ok "$n"; fi; }

R="$T/shop"
mkdir -p "$R/backend/src/main/resources/db/migration" "$R/frontend/src" "$R/docs" "$R/backend/.claude"
cd "$R"
git init -q . && git config user.email t@t && git config user.name Tester
echo '<project/>' >backend/pom.xml
echo 'create table t(id int);' >backend/src/main/resources/db/migration/V1__t.sql
echo '{"name":"web","scripts":{"lint":"echo lint","test":"echo test"}}' >frontend/package.json
printf '# Shop architecture\n' >docs/ARCHITECTURE.md
# an existing hook that must survive the merge
echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo mine"}]}]},"permissions":{"allow":["Bash(ls)"]}}' >backend/.claude/settings.json
git add -A && git commit -qm init

"$KIT/install.sh" detect "$R" >/dev/null
expect "detect finds both areas" jq -e '.areas | length == 2' .agents/answers.json
expect "detect finds maven" jq -e '[.areas[].stack] | contains(["maven"])' .agents/answers.json
expect "detect finds the migrations folder" jq -e '.migrationsPath == "backend/src/main/resources/db/migration"' .agents/answers.json
# no maven here: use a command that exists
jq '(.areas[] | select(.stack == "maven") | .verify) = "build=echo built"' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json

expect "detect writes the context guard section" jq -e '.contextGuard | has("limit") and .warnPct == 80 and .enabled == true' .agents/answers.json
jq '.contextGuard.limit = 1000 | .contextGuard.warnPct = 50' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json

"$KIT/install.sh" apply "$R" >/dev/null
expect "config.env has the context limit" grep -qx 'CONTEXT_LIMIT="1000"' .agents/config.env
expect "claude guard hook is in the root settings" jq -e '[.hooks.Stop[].hooks[].command] | any(contains("claude-context-guard.sh"))' .claude/settings.json
expect "claude guard hook climbs one level in an area" jq -e '[.hooks.Stop[].hooks[].command] | any(contains("/../.agents/hooks/claude-context-guard.sh"))' backend/.claude/settings.json
expect "existing Stop hook still kept with the guard" jq -e '[.hooks.Stop[].hooks[].command] | any(. == "echo mine")' backend/.claude/settings.json
expect "opencode guard plugin is written" test -f .opencode/plugins/context-guard.js
tr_=$(mktemp); echo '{"message":{"usage":{"input_tokens":600}}}' >"$tr_"
expect_not "guard blocks above the configured percent" bash -c "echo '{\"transcript_path\":\"$tr_\",\"session_id\":\"t1-$$\"}' | .agents/hooks/claude-context-guard.sh"
expect "guard fires only once per session" bash -c "echo '{\"transcript_path\":\"$tr_\",\"session_id\":\"t1-$$\"}' | .agents/hooks/claude-context-guard.sh"
echo '{"message":{"usage":{"input_tokens":100}}}' >"$tr_"
expect "guard stays quiet below the percent" bash -c "echo '{\"transcript_path\":\"$tr_\",\"session_id\":\"t2-$$\"}' | .agents/hooks/claude-context-guard.sh"

expect "frontend gets eslint config" test -f frontend/eslint.config.mjs
expect "frontend gets prettier config" test -f frontend/.prettierrc.json
expect "husky pre-commit cds into the area and runs verify" grep -qx 'cd frontend && npm run verify' frontend/.husky/pre-commit
expect "verify script chains the existing scripts" jq -e '.scripts.verify == "npm run format:check && npm run lint && npm run test"' frontend/package.json
expect "existing lint script kept" jq -e '.scripts.lint == "echo lint" and .scripts.prepare == "cd .. && husky frontend/.husky"' frontend/package.json
expect "dev dependencies added" jq -e '.devDependencies | has("eslint") and has("prettier") and has("husky")' frontend/package.json
expect_not "backend gets no js tooling" test -e backend/.husky
expect "monorepo: frontend husky hook also runs the kit hook for the backend" grep -qF 'git-pre-commit.sh' frontend/.husky/pre-commit
expect_not "doctor fails until npm install activates husky" "$KIT/install.sh" doctor "$R"
git config core.hooksPath frontend/.husky/_   # what `npm install` does through the prepare script
cp frontend/package.json p.tmp; "$KIT/install.sh" apply "$R" >/dev/null
expect "js tooling is idempotent" cmp -s p.tmp frontend/package.json; rm -f p.tmp
expect "doctor passes" "$KIT/install.sh" doctor "$R"
expect "existing Stop hook kept" jq -e '[.hooks.Stop[].hooks[].command] | any(. == "echo mine")' backend/.claude/settings.json
expect "existing permissions kept" jq -e '.permissions.allow == ["Bash(ls)"]' backend/.claude/settings.json
expect "kit Stop hook added" jq -e '[.hooks.Stop[].hooks[].command] | any(contains("claude-stop.sh"))' backend/.claude/settings.json
expect "area hook path climbs one level" jq -e '[.hooks.SessionStart[].hooks[].command] | any(contains("/../.agents/hooks/"))' backend/.claude/settings.json
expect "AGENTS.md has the block" grep -q 'i-love-my-tokens-stack:start' AGENTS.md
expect "CLAUDE.md points to AGENTS.md" grep -q '@AGENTS.md' CLAUDE.md
expect "commands are linked" test -L .claude/commands
expect "Kiro prompts are linked" test -L .kiro/prompts
expect "Kiro prompt files resolve" test -s .kiro/prompts/handoff.md
expect "Kiro prompts reachable from an area folder" test -s frontend/.kiro/prompts/handoff.md
expect "Kiro agent reachable from an area folder" bash -c "ls frontend/.kiro/agents/*.json"
expect ".agents/tmp is ignored" grep -qxF '.agents/tmp/' .gitignore

# idempotent: a second apply changes nothing that matters
before=$(cat .claude/settings.json backend/.claude/settings.json AGENTS.md .agents/config.env | shasum)
"$KIT/install.sh" apply "$R" >/dev/null
after=$(cat .claude/settings.json backend/.claude/settings.json AGENTS.md .agents/config.env | shasum)
[ "$before" = "$after" ] && ok "apply twice gives the same files" || bad "apply twice gives the same files"
expect "no duplicate kit hooks" jq -e '[.hooks.Stop[].hooks[].command | select(contains("claude-stop.sh"))] | length == 1' backend/.claude/settings.json

# yours files survive an update
printf '| `orders` | backend | Orders | `backend/src/main/java/shop/orders/` | `docs/ARCHITECTURE.md` |\n' >>.agents/features.md
echo 'echo changed' >>.agents/scripts/welcome.sh
"$KIT/install.sh" update "$R" >/dev/null
expect "features.md kept on update" grep -q '`orders`' .agents/features.md
expect "kit-owned script restored on update" bash -c '! grep -q "echo changed" .agents/scripts/welcome.sh'

# scripts
mkdir -p backend/src/main/java/shop/orders && echo 'class A {}' >backend/src/main/java/shop/orders/A.java
git add -A && git commit -qm feat
expect "feature.sh explains a feature" bash -c '.agents/scripts/feature.sh orders | grep -q "author (first commit): Tester"'
expect_not "feature.sh rejects an unknown key" .agents/scripts/feature.sh nope
expect "welcome in root lists the feature" bash -c '.agents/scripts/welcome.sh | grep -q "backend: orders"'
expect "welcome scoped to frontend hides it" bash -c '! .agents/scripts/welcome.sh frontend | grep -q "orders"'
expect "welcome picks the area from the folder" bash -c 'cd frontend && ../.agents/scripts/welcome.sh | head -1 | grep -q "shop frontend"'
expect "git-context shows migrations" bash -c '.agents/scripts/git-context.sh | grep -q "migrations changed"'
echo 'x' >>frontend/src/app.ts
expect "verify --changed passes" .agents/scripts/verify.sh --changed
jq '.scripts.lint = "exit 3"' frontend/package.json >p.tmp && mv p.tmp frontend/package.json
expect_not "verify --changed fails on a failing step" .agents/scripts/verify.sh --changed
expect_not "stop hook blocks on failure" bash -c 'echo "{}" | .agents/hooks/claude-stop.sh'
expect "stop hook allows when stop_hook_active" bash -c 'echo "{\"stop_hook_active\": true}" | .agents/hooks/claude-stop.sh'
.agents/scripts/log.sh add decision a b c d >/dev/null
expect "log writes under the task key" test -s ".agents/logs/main/log.tsv"
echo 'handoff body' | .agents/scripts/handoff.sh save >/dev/null
expect "handoff round trip" bash -c '.agents/scripts/handoff.sh show | grep -q "handoff body"'
expect "welcome mentions the handoff" bash -c '.agents/scripts/welcome.sh | grep -q "Handoff saved"'

# single-area repo: the project itself is the frontend (no monorepo)
S="$T/solo"; mkdir -p "$S" && cd "$S"
git init -q . && git config user.email t@t && git config user.name Tester
echo '{"name":"solo","scripts":{"build":"echo b"}}' >package.json
git add -A && git commit -qm init
"$KIT/install.sh" detect "$S" >/dev/null
jq '.contextGuard.limit = 1000' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json
"$KIT/install.sh" apply "$S" >/dev/null
expect "root project gets eslint config" test -f eslint.config.mjs
expect "root hook runs verify without cd" grep -qx 'npm run verify' .husky/pre-commit
expect "root prepare is plain husky" jq -e '.scripts.prepare == "husky" and (.scripts.verify | contains("npm run lint"))' package.json
git config core.hooksPath .husky/_
expect "doctor passes for a root project" "$KIT/install.sh" doctor "$S"
cd "$R"

# backend-only repo: plain git hook, blocks a commit when verify fails
B="$T/api"; mkdir -p "$B" && cd "$B"
git init -q . && git config user.email t@t && git config user.name Tester
echo '<project/>' >pom.xml
git add -A && git commit -qm init
"$KIT/install.sh" detect "$B" >/dev/null
jq '.areas[0].verify = "build=test ! -e BREAK" | .areas[0].verifyCheck = "" | .contextGuard.limit = 1000' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json
"$KIT/install.sh" apply "$B" >/dev/null
expect "backend-only: git pre-commit hook installed" test -x .git/hooks/pre-commit
expect_not "backend-only: no husky" test -e .husky
echo x >f.txt; git add f.txt
expect "backend-only: commit passes when verify passes" git commit -qm ok
touch BREAK; echo y >f.txt; git add f.txt
expect_not "backend-only: commit blocked when verify fails" git commit -qm no
expect "backend-only: doctor passes" "$KIT/install.sh" doctor "$B"
cd "$R"

# two JS areas: one husky owner whose hook runs both; npm placeholder test is skipped
M="$T/duo"; mkdir -p "$M/client" "$M/server" && cd "$M"
git init -q . && git config user.email t@t && git config user.name Tester
echo '{"name":"c","scripts":{"lint":"echo l","prepare":"husky"}}' >client/package.json
echo '{"name":"s","scripts":{"test":"echo \"Error: no test specified\" && exit 1"}}' >server/package.json
git add -A && git commit -qm init
"$KIT/install.sh" detect "$M" >/dev/null
jq '.contextGuard.limit = 1000' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json
expect "npm placeholder test is not a verify step" jq -e '(.areas[] | select(.name == "server") | .verify) == "verify=npm run verify"' .agents/answers.json
"$KIT/install.sh" apply "$M" >/dev/null
expect "existing plain husky prepare gets the monorepo form" jq -e '.scripts.prepare == "cd .. && husky client/.husky"' client/package.json
expect "second area has no husky of its own" bash -c '! test -e server/.husky && jq -e "(.scripts.prepare // null) == null and (.devDependencies | has(\"husky\") | not)" server/package.json'
expect "owner hook runs both areas" bash -c 'grep -q "cd client && npm run verify" client/.husky/pre-commit && grep -q "/server\" && npm run verify" client/.husky/pre-commit'
expect "server verify skips the placeholder test" jq -e '.scripts.verify == "npm run format:check && npm run lint"' server/package.json
expect "eslint config knows node globals" grep -q 'globals.node' server/eslint.config.mjs
cp client/.husky/pre-commit h.tmp; "$KIT/install.sh" apply "$M" >/dev/null
expect "owner hook is not duplicated" cmp -s h.tmp client/.husky/pre-commit; rm -f h.tmp
git config core.hooksPath client/.husky/_
expect "doctor passes for two JS areas" "$KIT/install.sh" doctor "$M"
cd "$R"

# a branch with more than 40 commits ahead of its base must not trip pipefail (SIGPIPE from head)
G="$T/long"; mkdir -p "$G" && cd "$G"
git init -q -b main . && git config user.email t@t && git config user.name Tester
echo '<project/>' >pom.xml && git add -A && git commit -qm base && git branch origin/main 2>/dev/null; git update-ref refs/remotes/origin/main HEAD
for i in $(seq 1 45); do echo "$i" >f$i.txt; done; git add -A && git commit -qm many
for i in $(seq 1 45); do echo "x$i" >>g$i.txt; git add g$i.txt; git commit -qm "c$i"; done
for i in $(seq 1 50); do echo u >u$i.txt; done
"$KIT/install.sh" detect "$G" >/dev/null
jq '.contextGuard.limit = 1000' .agents/answers.json >a.tmp && mv a.tmp .agents/answers.json
"$KIT/install.sh" apply "$G" >/dev/null
expect "git-context.sh survives 40+ commits and 40+ changed files" .agents/scripts/git-context.sh
expect "doctor passes on a long branch" "$KIT/install.sh" doctor "$G"
cd "$R"

[ "$fails" = 0 ] && echo "all tests passed" || { echo "$fails test(s) failed"; exit 1; }

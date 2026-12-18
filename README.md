# i-love-my-tokens-stack

Tooling that makes coding agents work the same way in any repository. It installs commands, scripts and hooks for Claude Code, OpenCode (Lumen) and Kiro.

## What the agent gets

| Piece | What it does |
|---|---|
| Welcome | Shows the task, the feature keys, the commands and the scripts at session start. |
| `/restate` | On the first task message the agent asks whether to explain what it understood: plan, open questions, suggested improvements. |
| Plain explanations | A prompt that asks to explain gets a short answer without jargon. |
| `/feature <key>` | Entry files, docs, author and last changes of a feature, read from git. |
| `/handoff`, `/resume` | Save the state of a task and continue it in another session. |
| `log.sh` | Per-task log of decisions, misunderstandings and corrections. Suggests a script when the agent improvises the same operation twice. |
| `verify.sh` | Runs the verification steps of each area. A Stop hook runs it for the areas with changed files and sends a failure back to the agent. |
| JS lint tooling | For each Node area (`lintTooling` in `answers.json`, default true) `apply` adds what is missing: eslint and prettier configs, a husky `pre-commit` that runs `npm run verify`, and the `verify`, `lint`, `format`, `prepare` scripts and dev dependencies. Existing configs and scripts are kept. Then run `npm install && npm run format` in the area. `doctor` checks it. |
| Git pre-commit | Areas husky does not cover (Java, Go, Python, or Node with `lintTooling: false`) get a pre-commit that runs `verify.sh <area> --check` when the area has staged changes. It goes into the husky hook when there is one, else into `.git/hooks/pre-commit`. An existing hook is never replaced: the installer prints the line to add. |
| `/technical-writing` | Writing standard for docs, tickets, PRs and commits. |

Everything deterministic is a script. The agent only does what needs judgment.

Every command, script, hook and setting is listed in the [command reference](docs/commands.md).

## Install

1. Open an agent in this folder and run `/setup-agents <path-to-repo>`. It asks what is specific to the project (areas, verification commands, migrations, architecture doc, feature list), then installs and checks.
2. Without an agent:

```sh
./install.sh detect <repo>      # writes <repo>/.agents/answers.json with detected defaults
$EDITOR <repo>/.agents/answers.json
./install.sh apply <repo> --dry-run
./install.sh apply <repo>
./install.sh doctor <repo>
```

Needs `git` and `jq`. Detected stacks: Node, Maven, Gradle, Go, Python. A repo can have several areas, for example a Java `backend/` and a Node `frontend/`.

## What is yours and what is the kit's

| In `<repo>/.agents/` | Owner | On update |
|---|---|---|
| `config.env`, `features.md`, `answers.json` | repo | Kept. |
| `commands/`, `scripts/`, `hooks/`, `README.md` | kit | Replaced. |
| `logs/` | generated | Kept. |

Outside `.agents/`, the installer merges hooks into `.claude/settings.json` (your own hooks and permissions stay), adds a managed block to `AGENTS.md`, writes `.opencode/plugins/*.js` and a Kiro agent in `.kiro/agents/`. It never deletes a file.

Update the repo later with `./install.sh update <repo>`. Use `--copy-links` on Windows, where symlinks can break.

## Tests

`tests/run.sh` installs the kit into a scratch Java and Node repo and checks the result: detection, merge of existing settings, idempotence, update, and every script and hook.

## Known limits

- The hooks follow the APIs of Claude Code, OpenCode 1.19 and Kiro as tested on one machine. Check them in a live session after you install.
- Claude Code reads hooks only from the folder where it starts. The installer writes a copy of the settings into each area folder when `startInAreaFolders` is true.
- Kiro runs the hook only for its own agent. Start it with `kiro-cli chat --agent <name>`. The slash commands work with any Kiro agent: the installer links `.kiro/prompts` to `.agents/commands`. Kiro looks for `.kiro/` only in the folder where it starts, so the installer also links `prompts` and `agents` into each area folder.

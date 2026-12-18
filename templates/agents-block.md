<!-- i-love-my-tokens-stack:start -->
## Agent tooling

A session starts with a short welcome (task, feature keys, commands, scripts). Repo context loads on demand. Prefer a script in `.agents/scripts/` over doing a step by hand. See `.agents/README.md`.

- Task or user names a feature: run `/feature <key>`. Features are listed in `.agents/features.md`.
- Starting or taking over a task: run `.agents/scripts/git-context.sh`, or `/resume` when a handoff exists.
- Before you stop, run `/handoff` if the work continues in another session.
- Writing docs, a README, an ADR, a ticket, a PR description or a commit message: read `.agents/commands/technical-writing.md` first and follow it.
- Log with `.agents/scripts/log.sh add decision ...` when you choose between real options. Log with `log.sh add misread ...` when the user shows you understood them wrongly: what you understood, what they meant, the solution that was right. Log with `log.sh add correction ...` when they correct a mistake.
- When you improvise a standard operation, call `log.sh adhoc <key> ...`. If it prints `ASK_USER:`, ask the user whether to create a script. Do not create it without a yes.
- Before you finish, run `.agents/scripts/verify.sh <area>` for each area you changed. Hooks run it for you when the agent stops.
<!-- i-love-my-tokens-stack:end -->

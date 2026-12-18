---
description: Continue a task from its saved handoff.
argument-hint: [task-key]
---

<!-- i-love-my-tokens-stack:command -->

Run `.agents/scripts/handoff.sh show $ARGUMENTS` from the repository root.

- If it prints `no handoff`, say so and ask the user for the task. Do not guess one.
- Otherwise read the handoff and the section `git since the handoff`. If commits or uncommitted files changed since it was saved, say what changed.
- Answer in four lines: the goal, the state, the open questions for the user, and your next step.
- Ask the user the open questions first. Then do the next step.
- Do not read more of the repo than the next step needs.

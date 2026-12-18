---
description: Explain a feature. Entry files, docs, author, last changes.
argument-hint: <feature-key>
---

<!-- i-love-my-tokens-stack:command -->

Run `.agents/scripts/feature.sh $ARGUMENTS` from the repository root.

- If the output lists feature keys, ask which one the user means.
- Otherwise read the entry files and the docs it prints, then answer in a few lines: what the feature does, where to start, who wrote it, what changed last.
- Do not read more of the repo than the task needs.

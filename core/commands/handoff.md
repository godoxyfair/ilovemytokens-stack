---
description: "Write a handoff so a new session continues this task from the same point. Use for /handoff, before you stop, switch session, or when context is full."
---

<!-- i-love-my-tokens-stack:command -->

# Handoff

Write for an agent that has none of this chat. It will read the handoff first and then continue. Do not retell the chat. Write the state.

Do not repeat what git shows. The script adds the branch, commits, changed files and migrations. Add what git cannot show.

Write these sections. Keep each short. Use the real file, symbol and command names.

## Goal

The task in one or two sentences, and what counts as done. Include the task key and the feature keys.

## State

Bullets. Start each with one tag: `[done]`, `[in progress]`, `[blocked]` or `[not started]`. Name the file or folder.

## Decisions

Each decision the user or you made, with the reason. Skip a decision the code already shows.

## Do not repeat

Misunderstandings and corrections from this session: what was wrong, and what is right. Dead ends that were tried and why they failed.

## Open questions

Questions for the user that are still unanswered, with the assumption you would make if they stay unanswered.

## Next step

One concrete action. Name the file and the command.

## How to check

The commands that prove the work (`npm run verify`, a test file, a URL), and the last result you saw.

## Save

Pipe the sections to `.agents/scripts/handoff.sh save <task>`. Use the task key the user gave you, else the one from the welcome. Then tell the user the file path and the line to type in the new session: `/resume <task>`.

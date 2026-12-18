---
description: "Say what you understood, your plan, what is unclear, and suggested improvements. Run before any work. At the first task message the hook asks the user first."
---

<!-- i-love-my-tokens-stack:command -->

# Restate the task

Do this before you change any file. The user asked for it, by answering yes to the first-message question or by running `/restate`. Do not guess. A guess you did not state is a decision the user never made.

First read what the repo can answer. Run `/feature <key>` for a feature the task names. Run `.agents/scripts/git-context.sh` if the task has a branch. Ask the user only what the repo cannot answer.

Reply in exactly these four sections. Keep each short.

## 1. Understood

The goal and the problem, in one or two sentences, in your own words. Name the feature keys involved.

## 2. Plan

Bullets. Each bullet is one change: what, and in which entry file or folder. Name the checks that prove it works.

## 3. Not clear

A numbered list of what the task does not say and the repo does not answer. For each item, write the question, and the assumption you would make if the user does not answer. If nothing is unclear, write `Nothing unclear.`

## 4. Suggested improvements to the task

What the task misses, from your own knowledge of this system. Look for acceptance criteria, edge cases, access and permission rules, data migrations, events and their consumers, compatibility with existing data and published contracts, and scope that is too big. Each item is a suggestion. It is not in scope until the user agrees. If you have none, write `None.`

## Then

- If section 3 has questions, stop and wait. Do not start the plan.
- If section 3 is `Nothing unclear.`, start the plan.
- When the user's answer shows you understood wrongly, log it: `.agents/scripts/log.sh add misread "<what you understood; what they meant>" "<why>" "<their words>" "<the right solution>"`.

---
name: pr-description
description: Write the pull request title and description for SkyesWoWAddons. Use for every PR opened in this repo, and when updating a PR description after new commits change scope, version, or test status.
---

# PR description conduct — SkyesWoWAddons

The PR description is the owner's merge decision record. He is the
sole dev and merges himself; the description must let him decide
without reading the diff first, and must never overclaim. Write it
in plain English, facts first, no marketing, no filler.

## Title

- Imperative, specific, one line: what changed, not how.
  Good: `Fix blank minimap icons, Pig/collector support, RFA bg default 15%`
  Bad: `Updates`, `Various fixes`, `WIP`.
- Prefix docs/tooling-only PRs with `Docs:` / `CI:` / `Chore:` so
  the owner sees at a glance that no release follows.

## Required structure

```markdown
Version: <MAJOR|MINOR|PATCH|no bump> (<one-line reason>) -> VERSION x.y.z -> a.b.c, <Addon> x.y.z -> a.b.c. Merging auto-tags vA.B.C + releases.   (or: no release)

## What changed
- <user-visible change, per addon>
- <internal/tooling change, if any>

## Why
<root cause or motivation, 1-3 lines. For fixes: what was broken,
how it was confirmed (screenshot, log, folder listing), not guesses.>

## Test status
- Automated: <exact commands run + result, e.g. build-validate
  --require-lint passed, luacheck 0 warnings, zips listed>
- In game: <tested by owner / NOT tested - owner to test: exact steps>
- CI: <green / pending / known failure + cause>

## Migration / user impact
<settings preserved or reset, folders to delete, new dependency,
SavedVariables changes, default changes - or "none">

## Follow-ups / manual steps
<anything the PR does not do: workflow file edits (connector cannot
push .github/workflows/*), CurseForge upload/dependency, deletions,
approval waits - with exact paths/commands>
```

Omit a section only when it is truly empty; never omit **Version**
or **Test status**.

## Rules

1. **Version line first, always.** Classification per
   `.agents/skills/version-bump/SKILL.md`: level + reason + every
   version number that changes (root `VERSION`, each changed
   addon's `.toc`). Docs/CI/skills/tooling-only = `no bump`, say so.
2. **Honest test status.** Never claim in-game verification that did
   not happen. "Validated locally" means build-validate/luacheck/
   zip listing only - name the commands. If the owner tested, say
   who/when ("owner confirmed in game 2026-12-12"). Untested =
   say NOT tested and give the exact test steps (branch checkout,
   `deploy-test` command, full client restart when TOC/new files,
   what to look at).
3. **Root cause for fixes.** State the confirmed cause and the
   evidence. If the cause is a hypothesis, label it as one and say
   how the fix would prove/disprove it.
4. **Name the blast radius.** Which addons/folders change, whether
   settings/SavedVariables survive, default changes and who they
   affect (new installs vs existing saved settings), anything users
   must delete or install (e.g. core dependency, old folders).
5. **Manual steps are part of the PR.** Anything the agent could
   not do (workflow files, binary files, CurseForge, branch
   deletion, moderator approval) goes in Follow-ups with exact
   file paths, values, or paste-ready commands - never buried in
   chat only. One-shot batches preferred: do not list 20 per-file
   approvals when one commit/command can do it.
6. **Release consequence.** If merging bumps `VERSION`, say merging
   auto-tags + publishes the release and which zips. If not, say
   no release.
7. **Update on scope change.** New commits that change version,
   behavior, or test status (e.g. owner in-game test passed, CI
   fixed) require updating the description in the same session -
   a stale description is a wrong description.
8. **No secrets, no codes.** Never paste credentials, one-time
   codes, tokens, or private paths beyond repo-relative ones.
9. **Short.** Bullets over paragraphs. If it needs scrolling, it is
   carrying detail that belongs in code comments, CHANGELOG, or
   docs - link those instead.

## Worked example (real, PR #13 shape)

```markdown
Version: MINOR (RFA default background opacity 45% -> 15% for new
installs) -> VERSION 0.5.1 -> 0.6.0, RFA 0.5.1 -> 0.6.0,
TAD PATCH 0.3.0 -> 0.3.1. Merging auto-tags v0.6.0 + releases.

## What changed
- Minimap buttons are named frames so Pig/collectors list them.
- deploy-test auto-renders icon.tga when missing, fails loud.
- RFA warning background default opacity 15%.

## Why
Blank gold rings in game: icon.tga is gitignored/generated and a
fresh-clone deploy copied no icon (confirmed by AddOns folder
listing). Unnamed buttons were invisible to Pig.

## Test status
- Automated: build-validate --require-lint passed, luacheck 0.
- In game: NOT tested - owner: checkout branch, deploy-test,
  full restart, check icons + Pig single entry each.
- CI: pending.

## Migration / user impact
Existing saved settings unchanged; /rfa bg 15 adopts new default.

## Follow-ups / manual steps
None.
```

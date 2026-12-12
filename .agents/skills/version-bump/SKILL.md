---
name: version-bump
description: Decide whether and how to bump versions in SkyesWoWAddons (root VERSION file and addon .toc Versions) following Semantic Versioning / npm principles. Use on every PR that changes addon behavior, and whenever asked to release, bump patch/minor/major, or edit VERSION or a .toc Version.
---

# Version bumping — SkyesWoWAddons

Follows **Semantic Versioning 2.0.0** (semver.org), the same scheme
npm uses: `MAJOR.MINOR.PATCH`, where each number communicates the
kind of change, not the size of the diff or the effort spent.

## What the numbers mean here

There is no public API in the npm sense; the "API" is everything a
user depends on: settings and their defaults, SavedVariables format,
slash commands, supported locales, supported client/interface
version, and observable behavior.

| Bump | Meaning | Examples in this repo |
|---|---|---|
| **MAJOR** `X.0.0` | Breaking change: users must adapt, reconfigure, or lose something | SavedVariables format changes incompatibly (settings reset/lost); a slash command or setting is removed/renamed; a supported locale or client version is dropped; default behavior changes so existing users get a materially different addon without opting in; addon folder/TOC name changes (breaks installs/updaters) |
| **MINOR** `x.Y.0` | New functionality, backwards compatible | New setting or feature (background opacity/color); new locale; new addon in the repo; new slash command; new warning type; opt-in behavior that defaults to the old behavior |
| **PATCH** `x.y.Z` | Bug fix / correction, no new functionality | Fix a warning not firing; fix a translation; fix icon texture; performance fix; correct a tooltip/README-shipped-in-zip text; adjust a threshold to match documented behavior |

Reset rules: MINOR bump resets PATCH to 0 (`0.5.1 → 0.6.0`).
MAJOR bump resets MINOR and PATCH to 0 (`0.6.2 → 1.0.0`).
Never skip numbers, never reuse a version, never move/recreate a tag.

## Pre-1.0 rules (current phase: 0.x)

Semver/npm treat `0.y.z` as initial development: anything may change,
and npm's caret ranges (`^0.5.1` := `>=0.5.1 <0.6.0`) treat MINOR as
the breaking slot. This repo's convention while on 0.x:

- **MINOR** = feature **or** breaking change (either one).
- **PATCH** = fix/correction only.
- **MAJOR stays 0** until the owner declares 1.0.0 (stable settings
  format, tested in game, published listing). Agents must not bump
  to 1.0.0 on their own; propose it and let the owner decide.
- After 1.0.0, the table above applies strictly: breaking = MAJOR.

## When NOT to bump (no release)

Do not touch `VERSION` for changes users never receive in a zip:
docs/README/AGENTS/skills, CI/workflow tweaks, test-deploy tooling,
comments, refactors with zero behavior change, repo housekeeping.
Merging such a PR must not trigger a release — that is by design
(the release workflow only fires when `VERSION` changes on `main`).

Exception: if such a change is bundled in a PR that also ships addon
changes, the addon change decides the bump; docs ride along.

## Two version numbers: root VERSION vs addon .toc

- Root **`VERSION`** (`X.Y.Z`, one line) is the **repo release
  version**. Merging a PR that changes it to `main` auto-tags
  `vX.Y.Z` and publishes a GitHub Release with all three zips
  (core + both modules).
  It is the only thing that triggers a release.
- Each addon's **`.toc` `## Version:`** is that addon's own version
  and names its zip (`Skyes_RangeFacingAlert-1.0.0.zip`).
- Bump rule for a PR:
  1. Classify the change per addon (patch/minor/major, or none).
  2. Bump each **changed** addon's `.toc` Version by its own level,
     from its own current version. Unchanged addons keep theirs.
  3. Bump root `VERSION` by the **highest** level among the changed
     addons, from its current value. (One minor + one patch = minor.)
  4. Root VERSION and a `.toc` Version may legitimately differ
     (e.g. release 0.6.0 containing RFA 0.6.0 + TAD 0.3.2). Do not
     force them equal; only the bump *level* must match the change.
- Format is strict `X.Y.Z` digits only — no `v` prefix in files, no
  pre-release/build suffixes (`-beta`, `+build`); the release
  workflow and `tools/validate.py` reject them.

## Decision procedure (run on every PR)

1. Does the PR change anything inside an addon folder that ships in
   the zip (`.lua`, `.toc`, `Locales/`, `icon.*`)?
   - No → **no bump**. Stop.
2. Could an existing user lose settings, a command, a locale, or get
   materially different default behavior?
   - Yes → **MINOR** while 0.x (MAJOR after 1.0; if unsure whether
     it's breaking, treat it as breaking and say why in the PR).
3. Does it add any user-visible capability, setting, locale, or
   command (even small, even opt-in)?
   - Yes → **MINOR**.
4. Otherwise (fix/correction only) → **PATCH**.
5. Multiple changes in one PR: the highest level wins; do not bump
   once per commit.
6. Check the target tag does not already exist
   (`git ls-remote --tags origin` or the Releases page). If
   `vX.Y.Z` is taken (e.g. by an earlier trial), bump to the next
   free number at the same level — never reuse or move a tag.
7. Apply: edit root `VERSION`, changed addons' `.toc` Versions, and
   add a `CHANGELOG.md` heading in each changed addon matching its
   new `.toc` version, with the date and user-visible changes.
8. State the classification in the PR description, e.g.
   "Version: MINOR (new background settings, backwards compatible)
   → VERSION 0.5.1 → 0.6.0, RFA 0.5.1 → 0.6.0, TAD unchanged."
   If you chose no bump, say "Version: no bump (docs/CI only)".

## Worked examples

- Background opacity/color settings added, defaults unchanged
  → MINOR. (Shipped as 0.5.1 only because the 0.5.0 tag was already
  used by a trial release; do not copy that as precedent.)
- TankAggro overlay not showing solo due to a default
  → PATCH (fix), unless the fix changes defaults for existing users
  in a way they'd notice → then MINOR and call it out.
- New zhTW locale → MINOR. Fixing one zhTW string → PATCH.
- Renaming `/rfa bg` to `/rfa background` without keeping the old
  command → breaking → MINOR on 0.x, MAJOR after 1.0.
- Settings panel label rewording with same meaning → PATCH.
- Dropping Forever Interface 16001 for a newer client, breaking
  current users → breaking.
- README/skill/CI-only PR → no bump, no release.

## Never

- Bump "because it's been a while" or to make numbers look rounder.
- Bump PATCH for a feature, or MINOR for a pure fix, to be safe —
  the number is a signal; keep it truthful.
- Edit `VERSION` without the corresponding `.toc`/CHANGELOG updates,
  or vice versa.
- Create/move/delete tags manually to fix a wrong bump; instead bump
  again in a follow-up PR and explain.

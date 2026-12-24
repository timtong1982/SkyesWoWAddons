---
name: build-and-validate
description: Build, lint and validate SkyesWoWAddons locally before opening or updating a PR. Use after any code, locale, TOC or tooling change, and whenever asked to build, lint, validate, format, or check whether the repo passes. Covers build_locales, validate.py (incl. TOC lint), luacheck, StyLua formatting, zip build and test deploy.
---

# Build & validate locally — SkyesWoWAddons

CI (`.github/workflows/validate.yml`) runs validate + luac + luacheck
on every push/PR. Run the same checks locally first; a PR that only
fails in CI wastes a review cycle. Never claim a check passed if the
tool was missing locally — say it was skipped and CI will run it.

## The standard sequence

From the repo root, in order:

```sh
python3 tools/build_locales.py   # only if locales/*.json changed
python3 tools/validate.py        # parity, generated sync, TOC lint
luacheck Skyes_WoWAssistant Skyes_RangeFacingAlert Skyes_TankAggroDisplay Skyes_DeathLog dev
python3 tools/build_zips.py --out dist   # if addon files changed
```

All must pass before opening/updating a PR. Docs/skills/CI-only
changes still run `validate.py` (cheap) but need no locale build,
luacheck, or zips.

Installs (once): run `./env-setup.sh` (macOS) or `.\env-setup.ps1`
(Windows) — installs Python 3, Pillow, Lua 5.1, luacheck, StyLua
and smoke-tests. `--check`/`-Check` reports missing tools without
installing. The one-command local run is `./build-validate.sh` /
`.\build-validate.ps1` (add `--zips`, `--require-lint`,
`--deploy-dry-run` as needed); it wraps the sequence above.

## Lint rules agents must follow (luacheck)

Config: `.luacheckrc` (Lua 5.1 std, max line 120, generated
`Locales/*.lua` excluded). Warnings fail CI — fix the code, not the
config, unless the warning is a false positive you can justify in
the PR description.

- **Undefined global** → almost always a typo or a missing `local`.
  Only add to `read_globals` in `.luacheckrc` (and mirror in
  `.luarc.json` + `.vscode/settings.json`) if it is a real WoW API
  global — verify on warcraft.wiki.gg first. Keep lists alphabetical.
- **Defined global** → allowed only for SavedVariables, `SLASH_*`
  registrations, and TOC-named Addon Compartment callbacks, all
  listed in `.luacheckrc` `globals`. Everything else: `local` or the
  addon namespace table (`local addonName, ns = ...`).
- **Unused variable/argument, shadowing** → remove or rename; do not
  silence with ignore comments unless the signature is imposed by
  Blizzard callbacks (then `_` prefix where Lua allows).
- **Line too long (>120)** → wrap. No exceptions for strings; split
  or shorten.
- Never add blanket `ignore`/`exclude_files` entries to make a PR
  pass. Narrow, commented exceptions only, called out in the PR.

## Formatting (StyLua, format on save)

VS Code is configured (`.vscode/settings.json`) to format on save:
StyLua for Lua (`.stylua.toml`: 4 spaces, double quotes, width 100),
built-in formatters for JSON/YAML/Python. Agents editing without
VS Code must match that style manually — 4-space indent, double
quotes, trailing commas in multi-line tables where StyLua puts them —
and run `stylua Skyes_WoWAssistant Skyes_RangeFacingAlert
Skyes_TankAggroDisplay Skyes_DeathLog dev` if available
before pushing. Do not reformat generated `Locales/*.lua` by hand;
regenerate via `build_locales.py`.

## validate.py — what it checks, how to fix failures

- **Key parity / placeholders**: a locale JSON is missing/extra keys
  vs `en-US.json`, or `%s`/`%d` mismatch → fix JSON in *every*
  locale (see add-locale-support skill).
- **Generated Lua stale** → run `build_locales.py`, commit JSON and
  generated Lua together. Never hand-edit `Locales/*.lua`.
- **Chinese in core** → move the string to locale JSON, use `T()`.
- **TOC lint**: Interface 16001; Title/Author/Version present,
  Version strict `X.Y.Z`; TOC filename = folder name; no duplicate
  entries; `Locales\*.lua` listed before main Lua; every listed file
  exists and every `.lua` is listed; `SavedVariables` and
  `AddonCompartmentFunc*` globals actually defined in Lua;
  `IconTexture` = `Interface\AddOns\<Addon>\icon` with an icon
  source present (`icon.svg`, or `assets/skye.webp` for the core);
  `Dependencies` name real sibling addons; `X-Curse-Project-ID`
  numeric when present. Fix the TOC or the Lua so they agree — TOC
  changes need a
  full client restart to test in game.
- **VERSION** must be strict `X.Y.Z` (see version-bump skill for
  when to change it; docs/tooling PRs do not bump).

## Zip + deploy sanity (addon changes)

```sh
python3 tools/build_zips.py --out dist
python3 tools/deploy_test.py all --dry-run
```

Check zip listings: TOC + main Lua + `Locales/*.lua` + `icon.tga`
only — no `locales/*.json`, no `icon.svg`, no docs. `icon.tga` is
gitignored and rendered by `tools/make_icons.py`; build_zips fails
hard if missing, which means run make_icons first (needs Pillow).

## Reporting

In the PR description, state exactly what ran and the result, e.g.
"build_locales + validate + luacheck passed locally; zips built and
listed; in-game test pending." If luacheck/luac/stylua was not
installed locally, say so explicitly — CI is the first real run.
Never write "lint clean" or "validated" for checks you did not run.

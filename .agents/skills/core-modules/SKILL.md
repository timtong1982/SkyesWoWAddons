---
name: core-modules
description: Work within the SkyesWoWAddons core + child-module architecture. Use when adding a new module addon, adding/changing a module setting or settings tab, touching the minimap button, tabbed settings window, shared language, slash commands, SavedVariables, or deciding whether code belongs in the Skyes_WoWAssistant core or a Skyes_* module.
---

# Core + modules architecture — SkyesWoWAddons

Since 1.0.0 the repo is **one core addon + separate module addons**,
not standalone addons and not one merged addon. Users install the
core (required) plus whichever modules they want; each module is its
own folder, zip, and CurseForge project. Do not revive the pre-1.0.0
standalone shape (own minimap button / native settings panel /
language pack per addon).

```
SkyesWoWAddons/
  Skyes_WoWAssistant/        CORE (required dependency)
    Skyes_WoWAssistant.toc   SavedVariables: Skyes_WoWAssistantDB
    Skyes_WoWAssistant.lua   shell: minimap, settings, language, /skye
    locales/*.json           core strings (source of truth)
    Locales/*.lua            generated, never hand-edit
  Skyes_RangeFacingAlert/    MODULE (id "rfa", /rfa)
    Skyes_RangeFacingAlert.toc
      ## Dependencies: Skyes_WoWAssistant
      ## X-Curse-Project-ID: 1870711
      ## SavedVariables: RangeFacingAlertDB   (pre-1.0.0 name, kept)
  Skyes_TankAggroDisplay/    MODULE (id "tad", /tad)
      ## Dependencies: Skyes_WoWAssistant
      ## X-Curse-Project-ID: 1870720
      ## SavedVariables: TankAggroDisplayDB    (pre-1.0.0 name, kept)
  Skyes_DeathLog/            MODULE (id "deathlog", /deathlog, /dl)
      ## Dependencies: Skyes_WoWAssistant
      ## SavedVariables: DeathLogDB   (no CurseForge project yet)
  dev/SkyeWoWProbe/          diagnostic, not a module, no core dep
```

## What the core owns (modules must not duplicate)

- **The one minimap button**: named frame
  `Skyes_WoWAssistantMinimapButton`, mascot icon, drag-to-move
  (angle in core DB), left-click opens settings, tooltip lists each
  module's `statusText()`. The frame **must stay named**:
  minimap-button collectors (Pig, MBB) find buttons by name.
  **Never register with LibDBIcon** — collectors already collect the
  named button, so registering creates a duplicate icon in Pig
  (verified in game 2026-12-12). No unnamed buttons either.
- **The tabbed settings window**: General tab (language cycle,
  minimap toggle, per-module enable toggles) + one tab per
  registered module. Custom widgets, no FrameXML templates
  (template availability on Forever is unverified). The core also
  registers the only native Settings category entry (guarded
  `pcall`; button opens the tabbed window) and the only Addon
  Compartment entry (`Skyes_WoWAssistant_OnAddonCompartment*` in the
  core TOC).
- **The shared language engine**: core DB `language`
  (`auto|en|zhCN|zhTW`, default `auto` = client locale) drives
  every module. Modules translate via
  `Skyes_WoWAssistant:Translate(ns, key)` against their own bundled
  locale tables. There is no per-module language setting:
  `/rfa lang` and `/tad lang` set the **core** setting (via
  `NormalizeLanguage` + `SetLanguage`), same as `/skye lang`.
- **`/skye` slash command**: `/skye` opens settings, `/skye <id>`
  deep-links a module tab (`/skye rfa`, `/skye tad`,
  `/skye deathlog`), plus
  `lang`, `minimap`, `help`.
- **Core SavedVariables** `Skyes_WoWAssistantDB`: `language`,
  `showMinimapButton`, `minimapAngle`, `modules` (module id ->
  enabled; nil = enabled).

## Module contract

A module **keeps**: its own folder/TOC/zip/CurseForge project, its
own SavedVariables, its own slash command, its own bundled locales,
its feature logic and frames. A module **never creates**: a minimap
button, a native Settings panel/category, an Addon Compartment
entry, or its own language resolution. Settings UI is a tab inside
the core window, built with core helpers (below).

Registration (exact current API — check
`Skyes_WoWAssistant.lua` "Public API for modules" before changing):

```lua
Skyes_WoWAssistant:RegisterModule({
    id = "rfa",              -- stable id; also /skye <id> deep-link
    ns = ns,                 -- module namespace (locale tables)
    title = function() return T("settings.title") end,
    buildTab = BuildSettingsTab,  -- function(parent, helpers)
    setEnabled = function(enabled) ... end,  -- optional
    isEnabled = function() ... end,          -- optional
    statusText = function() ... end,         -- optional, tooltip
})
```

- Register at file scope / `ADDON_LOADED` of the module. The TOC
  `## Dependencies: Skyes_WoWAssistant` guarantees the core global
  `Skyes_WoWAssistant` exists; still, modules keep a local
  `coreEnabled` flag seeded from
  `Skyes_WoWAssistant:IsModuleEnabled("<id>")` and updated by
  `setEnabled`, and gate their feature on
  `db.enabled and coreEnabled` (module master switch AND core
  General-tab toggle). `setEnabled(false)` must hide/stop the
  module's visible output immediately.
- `title`/`statusText` are functions, not strings, so they follow
  language changes. Never hardcode user-facing strings; use `T()`
  with locale keys (see add-locale-support skill).
- Other core API (colon calls): `OpenSettings(tabId)`,
  `Translate(ownerNs, key)`, `NormalizeLanguage(arg)`,
  `SetLanguage(lang)`, `GetLanguage()`, `IsModuleEnabled(id)`,
  `SetModuleEnabled(id, enabled)`, `SetMinimapShown(bool)`,
  `IsMinimapShown()`, `RefreshSettings()`, and
  `Skyes_WoWAssistant.version` (core version string). Adding to
  this API is a core change; modules must not reach into core
  locals or core DB fields directly.

### Settings tab helpers

`buildTab(parent, helpers)` is called once when the window is first
built (wrapped in `pcall` by the core; an error prints a chat
message and leaves an empty tab — test your tab). Helpers lay out
controls top-down and auto-refresh labels/values on language or
slash-command changes. All label/tooltip text is locale keys
resolved against the module's `ns`:

- `helpers.Header({ key = "..." })` — section header (`textFn`
  alternative).
- `helpers.Note({ key = "..." })` / `({ textFn = fn })` — wrapped
  note; hidden when text is `""`/nil (e.g. impact warnings).
- `helpers.Checkbox({ key, tooltipKey, get, set })` —
  `get()`/`set(value)` read/write module DB; apply side effects in
  `set`.
- `helpers.Slider({ key, tooltipKey, min, max, step, format, get,
  set })` — `format` is a `string.format` pattern; `"%.0f%%"` is
  special-cased to show `value * 100` as a percent.
- `helpers.Button({ key, buttonKey, tooltipKey, onClick })` —
  label + button (`buttonTextFn` alternative for dynamic text);
  core refreshes all widgets after `onClick`.

Adding a setting to an existing module = DB default + one helper
call in its `BuildSettingsTab` + locale keys in **all** locale JSONs
+ slash subcommand if it has one + README/CHANGELOG. No core change
needed. If the setting affects gameplay visibility (like the RFA
background opacity), include an impact note/warning like the
existing `bgImpact` pattern.

## Adding a new module (checklist)

1. **Folder/TOC**: `Skyes_<Name>/Skyes_<Name>.toc` (folder name =
   TOC name, `Skyes_` prefix always), `## Interface: 16001`,
   Title/Notes/Author/Version/Category, `## Dependencies:
   Skyes_WoWAssistant`, `## IconTexture:
   Interface\AddOns\Skyes_<Name>\icon`, own
   `## SavedVariables: <Name>DB`. File list: `Locales\*.lua`
   before the main Lua. No compartment fields.
2. **Lua**: `local addonName, ns = ...`; defaults + DB load on
   `ADDON_LOADED`; `T(key)` via core `Translate`; feature logic
   (secret-value guards, no combat-log parsing, display/remind
   only); `BuildSettingsTab(parent, helpers)`; `RegisterModule`
   per contract above; own slash command (`/xxx` opens core
   settings at its tab via `OpenSettings("<id>")`; `lang`/`minimap`
   subcommands delegate to core). Only globals allowed:
   SavedVariables + `SLASH_*` registrations.
3. **Locales**: `locales/en-US.json`, `zh-CN.json`, `zh-TW.json`
   (full key parity), `locales/README.md`; run
   `tools/build_locales.py` (it auto-discovers `*/locales/en-US.json`)
   and commit JSON + generated `Locales/*.lua` together.
4. **Icon**: `icon.svg` source (circular-safe); add a renderer to
   `tools/make_icons.py` `ADDONS` dict. `icon.png`/`icon.tga` are
   generated + gitignored; zips carry the `.tga`. A missing
   `icon.tga` at deploy time = blank gold ring in game.
5. **Tooling registration points** (grep an existing module name
   and mirror every hit):
   - `tools/build_zips.py` `ADDONS`, `tools/deploy_test.py`
     `ADDONS` + picker aliases + `all` list,
     `tools/build_validate.py` `ADDON_DIRS`,
     `tools/make_icons.py` `ADDONS` (`build_locales.py` and most
     of `validate.py` auto-discover; check `validate.py` TOC-lint
     special cases, e.g. the core mascot icon exception).
   - `.luacheckrc` `globals` (SavedVariables, `SLASH_*`),
     `.luarc.json` + `.vscode/settings.json` globals (mirror,
     alphabetical), `.vscode/tasks.json` luacheck path list,
     AGENTS.md/README luacheck command lines.
   - CI: `.github/workflows/validate.yml` + `release.yml`
     luacheck/find path lists. **The GitHub connector cannot push
     workflow files** — prepare the exact edit and flag it for the
     owner / web-editor commit in the PR description; CI fails
     until it lands.
6. **Docs**: module `README.md` + `CHANGELOG.md`, root README
   addons table + install/deploy lists, this skill if the contract
   changed.
7. **CurseForge**: new project for the module (Forever 1.60.1,
   MIT), then add `## X-Curse-Project-ID: <id>` to its TOC and set
   **Skye's WoW Assistant as Required Dependency** (Default
   Relations) once the core project is approved/indexed — the
   relation search cannot find unapproved projects. Core project:
   Skye's WoW Assistant ID 1870952 (its TOC ID line is still
   pending approval as of 2026-12-12; modules already carry
   theirs). Description/changelog must state the core requirement
   until the relation exists.
8. **Version**: new module = MINOR for root `VERSION` (see
   version-bump skill); module TOC starts at its own `X.Y.Z`.

## Versioning / compatibility

- Root `VERSION` is the repo release version; merging a PR that
  changes it auto-tags + publishes **all** zips. Each addon's TOC
  `## Version:` is its own; bump changed addons by their own level,
  root by the highest level in the PR. Docs/skills-only PRs bump
  nothing and trigger no release.
- The core registration/API surface above is a compatibility
  contract: renaming/removing API fields, module ids, SavedVariables
  names, slash commands, or folder names is **MAJOR** (breaks
  installed modules/settings). Additive API (new optional field,
  new helper) is MINOR. If a module ever needs a minimum core
  version, compare against `Skyes_WoWAssistant.version` and warn in
  chat instead of erroring; do not silently break older cores.
- Never rename existing SavedVariables (`RangeFacingAlertDB`,
  `TankAggroDisplayDB`, `DeathLogDB`, `Skyes_WoWAssistantDB`) —
  settings carry
  over from pre-1.0.0 installs precisely because names were kept.

## Deploy / test

- `.\deploy-test.ps1` / `./deploy-test.sh` pickers: `all` (core +
  modules), `core`, `rfa`, `tad`, `deathlog`, `probe`; picking a
  module pulls
  in the core automatically. `--remove-legacy` deletes the
  pre-1.0.0 `RangeFacingAlert`/`TankAggroDisplay` folders and the
  retired language pack. Deploy auto-renders missing `icon.tga`
  and fails loud if it cannot.
- New folder/TOC/file-list changes need a **full client restart**;
  Lua-only edits reload with `/reload`. In-game checks for shell
  changes: single mascot icon on minimap **and** single entry in
  Pig, tabs for installed modules only, General-tab toggles
  stop/start modules, language switch relabels everything,
  settings preserved from previous install.
- Local gate before PR: `./build-validate.sh --require-lint`
  (build-and-validate skill). Never claim in-game verification
  that did not happen on a real Forever client.

## Common mistakes

- LibDBIcon registration or unnamed minimap button (duplicate /
  invisible in Pig). The core button is the only one.
- Module creating its own minimap button, native Settings panel,
  compartment entry, or language setting.
- Hardcoded UI strings, Chinese text in main Lua / `en-US.json`,
  or hand-editing generated `Locales/*.lua` (edit JSON, rebuild).
- Renaming SavedVariables, module ids, slash commands, or folders
  as a "cleanup" — all are user-facing compatibility breaks.
- Forgetting a tooling registration point (zip/deploy/lint/CI), so
  the module ships without icon, zip, or lint coverage.
- Assuming modules load without the core, or core loads modules:
  dependency direction is module → core only; core must work with
  zero modules installed.
- Bumping `VERSION` for docs/skills-only changes (triggers a
  release) or forgetting it for behavior changes (no release).

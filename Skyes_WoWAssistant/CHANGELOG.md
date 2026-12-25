# Changelog

## 1.4.0 — 2026-12-25

- General tab: always-visible Links section with copyable
  CurseForge project and GitHub repository links (plain
  informational links; addons cannot open URLs). The links box
  also lists not-installed modules with download pointers when
  any are missing, replacing the old missing-modules-only button.
- Separate "Copy CurseForge link" and "Copy GitHub link"
  buttons, each opening the links box with only that site's
  URL (plus its download pointer when modules are missing).
- Links popup fix: solid bordered backdrop centered on the
  settings window at a frame level above it (it previously
  rendered behind the panel, showing only the link text), height
  fitted to the number of lines.

## 1.3.0 — 2026-12-24

- Settings helpers: `Button` accepts `primary = true` for an
  accent-gold, larger call-to-action button (used by Death Log's
  "Open Death Log" button).

## 1.2.0 — 2026-12-24

- Module discovery: the General tab lists known modules that are
  not installed (Range & Facing Alert, Tank Aggro Display, Death
  Log) with a copyable download-links box (CurseForge search names
  + GitHub releases), so a core-only install can find the modules.

## 1.1.0 — 2026-12-24

- Module version check: modules may declare `minCoreVersion` in
  `RegisterModule`; the core warns at login when a module needs a
  newer core than the one installed.
- `CloseSettings` API for modules that open their own window
  (used by the new Skyes_DeathLog module).

## 1.0.1 — 2026-12-13

- Add `X-Curse-Project-ID: 1870952` now that the CurseForge
  project is approved, so addon managers can track updates.

## 1.0.0 — 2026-12-12

- First release of the **core addon**. Owns the shared shell for
  Skye's module addons: one mascot minimap button (named frame for
  Pig/collectors, no LibDBIcon), one tabbed settings window
  (General + one tab per module), shared en/zhCN/zhTW language
  setting, `/skye` slash command with module deep-links
  (`/skye rfa`, `/skye tad`), addon-compartment entry, and a native
  Settings entry that opens the tabbed window when available.
- Range & Facing Alert and Tank Aggro Display become module addons
  (`Skyes_RangeFacingAlert`, `Skyes_TankAggroDisplay`) depending on
  this core. Their settings/SavedVariables are preserved.

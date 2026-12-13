# Changelog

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

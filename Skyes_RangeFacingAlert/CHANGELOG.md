# Changelog

## 1.0.0 — 2026-12-12

- Now a **module of Skye's WoW Assistant**: folder renamed to
  `Skyes_RangeFacingAlert`, depends on the `Skyes_WoWAssistant` core
  (required). Delete the old `RangeFacingAlert` folder when
  upgrading; settings are preserved (SavedVariables unchanged).
- Settings moved to this module's tab in the core tabbed window
  (`/rfa` or `/skye rfa`); the shared mascot minimap button and
  language setting live in the core. All settings and defaults
  (only-in-combat on, background 15% + color + impact warnings,
  per-warning toggles, size/duration/sound, unlock drag) unchanged.
- TOC: `X-Curse-Project-ID: 1870711` added.

## 0.6.0 — 2026-12-12

- Minimap button is now a **named frame**
  (`RangeFacingAlertMinimapButton`) so button collectors (Pig, MinimapButtonBag, ...)
  can find it and show it in their panel.
- Warning background **default opacity is now 15%** (was 45%).
  Existing saved settings are unchanged; use `/rfa bg 15` or the
  slider to adopt it, `/rfa reset` for all defaults.

## 0.5.1 — 2026-12-12

- Warning **background opacity and color** settings: opacity slider
  (0% transparent – 100% solid, default 45% black as before), RGB
  sliders, and a native color-picker button when the client provides
  it. Live preview while adjusting.
- **Gameplay-impact warning** in the settings panel, preview and chat
  when the background is nearly solid (blocks the fight), nearly
  transparent (text hard to read), or a bright color at real opacity
  (flashes / washes out the warning text).
- `/rfa bg <0-100>` sets opacity, `/rfa bg RRGGBB` sets color.

## 0.4.0 — 2026-12-11

- All supported locales are now **bundled in the addon**: English,
  Simplified Chinese (zhCN) and Traditional Chinese (zhTW, Taiwan,
  new). Settings, warnings and chat switch automatically with the
  client locale — no separate install.
- The **SkyesWoWAddons_zhCN** language-pack addon is retired; you can
  delete its folder from `Interface\AddOns\`.
- `/rfa lang auto|en|zhCN|zhTW` override (legacy `zh` still works and
  means zhCN).
- Own **minimap button** (click for settings, drag to move, on by
  default; toggle in settings or `/rfa minimap`) in addition to the
  addon-compartment entry, which may not surface on Forever.

## 0.3.1 — 2026-12-11

- Icon texture now ships as uncompressed TGA (RLE TGA can fail to
  load in the client, leaving a blank compartment/addon-list icon).

## 0.3.0 — 2026-12-11

- Moved into the **Skye's WoW Addons** monorepo.
- English is now the base language; Chinese UI text moved to the
  separate **SkyesWoWAddons_zhCN** language-pack addon. Install it
  alongside for Chinese; without it the addon is fully English.
- Locale strings now live in `locales/en-US.json` / `locales/zh-CN.json`
  (source of truth) and are built into Lua by `tools/build_locales.py`.
  Error-detection patterns for all locales stay in core, so failures are
  still detected on a Chinese client even without the pack.
- Settings registration delayed to `PLAYER_LOGIN` so language-pack
  translations apply to panel labels.

## 0.2.2 — 2026-12-11

- New setting **Only in combat** (仅战斗中), **on by default**: warnings
  only fire while fighting. Toggle in settings or with `/rfa combat`.
  `/rfa test` previews and `/rfa debug` output are not gated.

## 0.2.1 — 2026-12-11

- Icon redesigned circular-safe for the minimap addon compartment grid
  (full-bleed background, gold ring aligned with the circular mask).
- TOC: added `Category: Combat`; compartment tooltip callback fixed to the
  `(addonName, menuButtonFrame)` signature.

## 0.2.0 — 2026-12-11

- Settings panel (Esc → Options → AddOns → Range & Facing Alert), opened by
  `/rfa` or the minimap addon compartment: enable, sound, per-warning
  toggles, text size, duration, debug.
- Addon icon (bear paw in a warning triangle) in the addon list and
  compartment; vector source `icon.svg`, renderer `tools/make_icon.py`.
- `/rfa lang auto|en|zh` warning-language override.
- Repository prepared for GitHub (README, MIT license, changelog).

## 0.1.0 — 2026-12-11

- First version: big centre-screen warning + throttled sound when an
  ability fails for range, facing, too-close, or behind-position, via
  `UI_ERROR_MESSAGE` matched against Blizzard global strings with an
  English/Chinese substring fallback.
- Slash commands: test, unlock/lock, size, sound, on/off, debug, reset.

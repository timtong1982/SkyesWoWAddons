# Changelog

## 0.3.1 — 2026-12-12

- Minimap button is now a **named frame**
  (`TankAggroDisplayMinimapButton`) and registers with LibDBIcon
  when present, so button collectors (Pig, MinimapButtonBag, ...)
  can find it and show it in their panel.

## 0.3.0 — 2026-12-11

- All supported locales are now **bundled in the addon**: English,
  Simplified Chinese (zhCN) and Traditional Chinese (zhTW, Taiwan,
  new). Settings and chat switch automatically with the client
  locale — no separate install.
- The **SkyesWoWAddons_zhCN** language-pack addon is retired; you can
  delete its folder from `Interface\AddOns\`.
- `/tad lang auto|en|zhCN|zhTW` override (legacy `zh` still works and
  means zhCN).
- Own **minimap button** (click for settings, drag to move, on by
  default; toggle in settings or `/tad minimap`) in addition to the
  addon-compartment entry, which may not surface on Forever.

## 0.2.1 — 2026-12-11

- Only-in-group now defaults **off** (existing installs migrated):
  with it on, solo testing showed nothing and the addon looked dead.
- New `/tad debug`: prints settings gates, visible plate count, and
  whether target threat answers are readable or secret.
- Icon texture now ships as uncompressed TGA.

## 0.2.0 — 2026-12-11

- Moved into the **Skye's WoW Addons** monorepo.
- English is now the base language; Chinese UI text moved to the
  separate **SkyesWoWAddons_zhCN** language-pack addon. Install it
  alongside for Chinese; without it the addon is fully English.
- Locale strings now live in `locales/en-US.json` / `locales/zh-CN.json`
  (source of truth) and are built into Lua by `tools/build_locales.py`.
- Settings registration delayed to `PLAYER_LOGIN` so language-pack
  translations apply to panel labels.

## 0.1.0 — 2026-12-11

- First release: green/yellow/red aggro state on enemy nameplates
  (shield icon + colored health-bar border), settings panel,
  addon-compartment icon, EN/zh UI. Only-in-combat and only-in-group
  default on.

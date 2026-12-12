# Changelog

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

# Skyes_WoWAssistant (core) locales

Strings live here as JSON — the source of truth. WoW cannot read JSON
at runtime, so `tools/build_locales.py` (repo root) converts these
files into generated Lua in `../Locales/`, bundled inside the addon.
Never edit the generated Lua.

Supported: `en-US.json` (English, base/fallback), `zh-CN.json`
(Simplified Chinese, client locale `zhCN`), `zh-TW.json` (Traditional
Chinese — Taiwan, client locale `zhTW`). The core language setting
(`/skye lang auto|en|zhCN|zhTW`, auto = follow client) drives the
core and every module.

Full guide: [docs/localization.md](../../docs/localization.md)

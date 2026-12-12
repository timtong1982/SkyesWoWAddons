# Skyes_RangeFacingAlert locales

Strings live here as JSON — the source of truth. WoW cannot read JSON at
runtime, so `tools/build_locales.py` (repo root) converts these files
into generated Lua in `../Locales/`, bundled inside the addon. There is
no separate language-pack addon. Never edit the generated Lua.

Supported: `en-US.json` (English, base/fallback), `zh-CN.json`
(Simplified Chinese, client locale `zhCN`), `zh-TW.json` (Traditional
Chinese — Taiwan, client locale `zhTW`). The shared core language follows
`GetLocale()` automatically; `/rfa lang auto|en|zhCN|zhTW` overrides.

Full guide: [docs/localization.md](../../docs/localization.md)

Briefly, to add a locale:

1. Copy `en-US.json` to `<language>-<REGION>.json` (e.g. `de-DE.json`).
2. Set `meta.locale` and `meta.clientLocales` (WoW codes like `deDE`).
3. Translate values only, never keys; keep `%s`/`%d` placeholders identical.
4. Fill `detection` with that client language's Blizzard error substrings
   (capture them in game with `/rfa debug`).
5. Add the generated `Locales\<language>-<REGION>.lua` to the `.toc`
   file list and teach the core's `ResolveLocale()`/`NormalizeLanguage()`
   in `Skyes_WoWAssistant.lua` the new code.
6. Run `python3 tools/build_locales.py` and `python3 tools/validate.py`
   from the repo root; commit JSON + generated Lua together.

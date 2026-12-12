# RangeFacingAlert locales

Strings live here as JSON — the source of truth. WoW cannot read JSON at
runtime, so `tools/build_locales.py` (repo root) converts these files
into generated Lua: English UI + all-locale detection patterns into the
core addon, other languages' UI strings into a language-pack addon
(e.g. `locales/zhCN/SkyesWoWAddons_zhCN/` at the repo root).
Never edit the generated Lua.

Full guide: [docs/localization.md](../../docs/localization.md)

Briefly, to add a locale:

1. Copy `en-US.json` to `<language>-<REGION>.json` (e.g. `de-DE.json`).
2. Set `meta.locale` and `meta.clientLocales` (WoW codes like `deDE`).
3. Translate values only, never keys; keep `%s`/`%d` placeholders identical.
4. Fill `detection` with that client language's Blizzard error substrings
   (capture them in game with `/rfa debug`).
5. Run `python3 tools/build_locales.py` and `python3 tools/validate.py`
   from the repo root; commit JSON + generated Lua together.

# Localization guide

How language support works in Skye's WoW Addons, and how to add a new
locale.

## The model

- **English is the base language.** Core addons
  (`RangeFacingAlert`, `TankAggroDisplay`) contain no non-English UI
  strings. Without a language pack they are fully English and fully
  functional on any client.
- **Translations ship as separate language-pack addons**, one per
  language, covering all core addons. Packs live under
  `locales/<clientLocale>/` in this repo: e.g.
  `locales/zhCN/SkyesWoWAddons_zhCN/` contains the Chinese strings for
  both addons (the addon folder name stays `SkyesWoWAddons_zhCN`, so
  in-game install is unchanged). A pack detects the client locale and
  does nothing on clients it doesn't serve.
- **JSON is the source of truth.** Each addon keeps its strings in
  `<Addon>/locales/<language>-<REGION>.json` (`en-US.json`,
  `zh-CN.json`, ...). WoW addons cannot read JSON at runtime — there is
  no file I/O in the addon sandbox and the `.toc` is the only loader —
  so `tools/build_locales.py` converts the JSON into generated Lua.
  Edit the JSON, run the build, commit both.
- **Detection strings stay in core.** RangeFacingAlert matches the
  game's localized error text to detect range/facing failures. Those
  patterns (`detection` in the JSON) are merged from *all* locales into
  the core addon, so detection works on any client with or without a
  language pack. Only UI text (`ui` in the JSON) goes into the pack.

## JSON layout

```json
{
  "meta": { "locale": "zh-CN", "clientLocales": ["zhCN"] },
  "ui": {
    "common":     { "on": "开", "off": "关" },
    "settings":   { "title": "...", "onlyInCombat.label": "...",
                    "onlyInCombat.tooltip": "..." },
    "warnings":   { "range": "...", "facing": "..." },
    "compartment":{ "tooltip": "..." },
    "messages":   { "loaded": "...", "onlyInCombat": "仅战斗中：%s。" },
    "commands":   { "title": "命令：", "openSettings": "打开设置" }
  },
  "detection": {
    "close":  ["目标太近", "距离太近"],
    "facing": ["面朝错误", "必须在你面前"],
    "behind": ["目标背后"],
    "range":  ["超出范围", "距离太远"]
  }
}
```

- Keys are stable dotted IDs (`settings.onlyInCombat.label`), never
  English text — rewording English must not break translations.
- Sections: `common`, `settings`, `warnings`, `compartment`,
  `messages`, `commands`. TankAggroDisplay has no `warnings` and no
  `detection` (it doesn't match error text).
- `meta.clientLocales` lists the WoW client locale codes this file
  serves (`GetLocale()` values: `enUS`, `enGB`, `zhCN`, `zhTW`,
  `deDE`, `koKR`, ...).

## Client locale mapping

| Client locale (`GetLocale()`) | Locale file |
|---|---|
| `enUS`, `enGB` | `en-US` (base, in core) |
| `zhCN` | `zh-CN` (via `locales/zhCN/SkyesWoWAddons_zhCN`) |
| `zhTW` | falls back to `zh-CN` until a `zh-TW.json` exists |
| anything else | `en-US` |

Runtime lookup in each core addon is `T("settings.title")`: language
pack string if present, else the English string, else the key itself —
a missing translation is never blank. `/rfa lang en` / `/tad lang en`
forces English even with a pack installed; `lang zh` without the pack
prints a note and stays in English.

## Adding a locale to an existing language pack

Example: adding Traditional Chinese (`zh-TW`) strings, or filling in
missing keys in `zh-CN`.

1. In each addon, copy `locales/en-US.json` to
   `locales/<language>-<REGION>.json` (e.g. `zh-TW.json`).
2. Set `meta.locale` to the file's locale and `meta.clientLocales` to
   the WoW codes it serves (e.g. `["zhTW"]`).
3. Translate the **values only** — never the keys. Keep placeholders
   (`%s`, `%d`) identical in count and meaning to the English string.
4. Fill in `detection` (RangeFacingAlert only) with substrings of that
   client language's actual Blizzard error messages. To capture them:
   in game, run `/rfa debug`, deliberately trigger each failure
   (too far / wrong facing / too close / must be behind), and copy the
   printed error lines. Pick short, distinctive substrings — they are
   matched case-insensitively, in the order close → facing → behind →
   range.
5. Run `python3 tools/build_locales.py`. It validates key parity
   against `en-US.json` (missing keys fall back to English and are
   reported; extra keys and placeholder mismatches are reported too)
   and regenerates the Lua.
6. Run `python3 tools/validate.py` and commit the JSON **and** the
   generated Lua together.

## Adding a whole new language pack

Example: German (`de-DE`).

1. Add `locales/de-DE.json` to each addon as above
   (`meta.clientLocales: ["deDE"]`).
2. Run `python3 tools/build_locales.py` — it creates
   `locales/deDE/SkyesWoWAddons_deDE/Locales/<Addon>.de-DE.lua`
   automatically.
3. Create `locales/deDE/SkyesWoWAddons_deDE/SkyesWoWAddons_deDE.toc`
   modeled on the
   zhCN pack's: `Interface: 16001`, a `Title`, `Version`,
   `OptionalDeps: RangeFacingAlert, TankAggroDisplay` (so the pack
   loads after the cores and can inject its strings), and the generated
   `Locales\*.lua` files in the file list.
4. Add the pack to `tools/build_zips.py` (name -> `locales/deDE/SkyesWoWAddons_deDE`), write its README, and
   add it to the root README addon table.
5. `python3 tools/validate.py`, then commit everything.

## How injection works (for the curious)

Each core addon exposes an empty registry table as a global
(`RangeFacingAlert_Locale`, `TankAggroDisplay_Locale`). Because the
pack declares the cores in `OptionalDeps`, its files run after theirs;
each generated pack file checks the client locale, then copies its
strings into the matching registry — or does nothing if that core addon
isn't installed. Core addons register their settings panel at
`PLAYER_LOGIN`, after injection, so panel labels come out localized.

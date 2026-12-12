# Localization guide

How language support works in Skye's WoW Addons, and how to add a new
locale.

## The model

- **All supported locales are bundled in each addon.** There is no
  separate language-pack addon (the old `SkyesWoWAddons_zhCN` pack is
  retired — delete its folder if you still have it). Installing
  RangeFacingAlert or TankAggroDisplay installs every language.
- **Supported:** English (`en-US`, base/fallback), Simplified Chinese
  (`zh-CN`, client locale `zhCN`), Traditional Chinese — Taiwan
  (`zh-TW`, client locale `zhTW`).
- **Automatic by client locale.** At runtime each addon resolves its
  language from `GetLocale()`: `zhCN` → Simplified, `zhTW` →
  Traditional, anything else → English. Settings panel labels,
  warnings and chat messages all follow.
- **Manual override:** `/rfa lang auto|en|zhCN|zhTW` /
  `/tad lang auto|en|zhCN|zhTW`. `auto` (default) follows the client;
  legacy saved value `zh` is migrated to `zhCN`. Note the settings
  panel is registered at `PLAYER_LOGIN`, so after changing language
  the panel labels update on the next login/reload; warnings and chat
  switch immediately.
- **JSON is the source of truth.** Each addon keeps its strings in
  `<Addon>/locales/<language>-<REGION>.json` (`en-US.json`,
  `zh-CN.json`, `zh-TW.json`). WoW addons cannot read JSON at runtime
  — there is no file I/O in the addon sandbox and the `.toc` is the
  only loader — so `tools/build_locales.py` converts the JSON into
  generated Lua in `<Addon>/Locales/`, listed in the `.toc` before the
  main Lua file. Edit the JSON, run the build, commit both.
- **Detection strings are bundled too.** RangeFacingAlert matches the
  game's localized error text to detect range/facing failures. Those
  patterns (`detection` in the JSON) are merged from *all* locales
  into `Locales/detection.lua`, so detection works whatever language
  the client runs.

## JSON layout

```json
{
  "meta": { "locale": "zh-TW", "clientLocales": ["zhTW"] },
  "ui": {
    "common":     { "on": "開", "off": "關" },
    "settings":   { "title": "...", "onlyInCombat.label": "...",
                    "onlyInCombat.tooltip": "..." },
    "warnings":   { "range": "...", "facing": "..." },
    "compartment":{ "tooltip": "..." },
    "messages":   { "loaded": "...", "onlyInCombat": "僅限戰鬥中：%s。" },
    "commands":   { "title": "指令：", "openSettings": "開啟設定" }
  },
  "detection": {
    "close":  ["目標太近", "距離太近"],
    "facing": ["面向錯誤", "必須在你面前"],
    "behind": ["目標背後"],
    "range":  ["超出範圍", "距離太遠"]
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
  `deDE`, `koKR`, ...). The first code is the key the generated Lua
  registers under (`ns.Locales["zhTW"]`).
- Every locale must have **full key parity** with `en-US.json` and
  identical placeholders (`%s`, `%d`); `tools/validate.py` enforces
  both.

## Client locale mapping

| Client locale (`GetLocale()`) | Locale file | Registered as |
|---|---|---|
| `enUS`, `enGB`, anything else | `en-US` | `ns.Locales["enUS"]` |
| `zhCN` | `zh-CN` | `ns.Locales["zhCN"]` |
| `zhTW` | `zh-TW` | `ns.Locales["zhTW"]` |

Runtime lookup in each core addon is `T("settings.title")`: resolve the
active locale (override, else client locale), look the key up in that
table, fall back to English, then to the key itself — a missing
translation is never blank. Generated locale files only register
their table; they contain no `GetLocale()` gating.

## Adding a locale

Example: German (`de-DE`).

1. In each addon, copy `locales/en-US.json` to
   `locales/<language>-<REGION>.json` (e.g. `de-DE.json`).
2. Set `meta.locale` to the file's locale and `meta.clientLocales` to
   the WoW codes it serves (e.g. `["deDE"]`).
3. Translate the **values only** — never the keys. Keep placeholders
   (`%s`, `%d`) identical in count and meaning to the English string.
   Use the target region's real WoW terminology (e.g. Taiwan:
   設定 not 設置, 預設, 介面, 姓名板, 血條, 仇恨).
4. Fill in `detection` (RangeFacingAlert only) with substrings of that
   client language's actual Blizzard error messages. To capture them:
   in game, run `/rfa debug`, deliberately trigger each failure
   (too far / wrong facing / too close / must be behind), and copy the
   printed error lines. Pick short, distinctive substrings — they are
   matched case-insensitively, in the order close → facing → behind →
   range.
5. Run `python3 tools/build_locales.py`. It validates key parity
   against `en-US.json` and generates `<Addon>/Locales/de-DE.lua`
   registering `ns.Locales["deDE"]`.
6. Add `Locales\de-DE.lua` to each addon's `.toc` file list (before
   the main Lua) and teach `ResolveLocale()` / `NormalizeLanguage()`
   in each main Lua file the new code, plus the `/lang` help text.
7. Run `python3 tools/validate.py` and commit the JSON, the generated
   Lua, and the `.toc`/core changes together.

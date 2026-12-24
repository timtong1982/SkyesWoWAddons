---
name: add-locale-support
description: Add or update locale/language support in SkyesWoWAddons (WoW Forever addons). Use when adding a new language (e.g. deDE, koKR), adding new UI strings that need translation, fixing translations, or touching locales/*.json, Locales/*.lua, ResolveLocale, or detection patterns.
---

# Add locale support — SkyesWoWAddons

Read `docs/localization.md` first for the full model. This skill is the
executable checklist; where they disagree, the code in
`tools/build_locales.py` + `tools/validate.py` wins — update both docs.

## Hard rules (never break)

1. **JSON is the source of truth.** Edit `<Addon>/locales/*.json` only.
   `<Addon>/Locales/*.lua` is generated — never hand-edit it.
2. **All locales are bundled in each addon.** No separate language-pack
   addon (the old `SkyesWoWAddons_zhCN` pack is retired; do not revive).
3. **Full key parity.** Every locale file in an addon must have exactly
   the same UI keys as that addon's `en-US.json`, with identical
   placeholders (`%s`, `%d`, `%%`) in count and meaning.
4. **Keys are stable dotted IDs**, never English text
   (`settings.onlyInCombat.label`). Rewording English must not rename keys.
5. **No hardcoded user-visible strings** in core Lua. Every label,
   tooltip, warning, chat and help line goes through `T("...")`.
   Core main `.lua` and `Locales/en-US.lua` must contain zero Chinese
   characters (validate.py enforces).
6. **Commit JSON + generated Lua together.** CI fails on stale
   generated files.
7. Supported today: `en-US` (base/fallback), `zh-CN` (client `zhCN`),
   `zh-TW` (client `zhTW`, Taiwan terminology). Runtime resolves via
   `GetLocale()`; manual override `/skye lang …` (module `/rfa lang`
   / `/tad lang` set the same core setting), `auto` default,
   legacy `zh` = `zhCN`.

## Workflow A — add/change a UI string (existing locales)

1. Add the key to **every** locale JSON of the addon
   (`en-US.json`, `zh-CN.json`, `zh-TW.json`) in the right `ui`
   section: `common`, `settings`, `warnings` (RFA only),
   `compartment`, `messages`, `commands`.
   Settings controls need both `<key>.label` and `<key>.tooltip`.
2. Translate values properly — do not leave English in zh files.
   Taiwan terms: 設定 not 設置, 預設, 介面, 姓名板, 血條, 仇恨,
   小地圖, 除錯, 指令. Simplified: 设置, 默认, 界面, 姓名板, 血条, 仇恨.
3. Reference it in Lua only via `T("section.key")`.
4. Run, in order:
   ```sh
   python3 tools/build_locales.py
   python3 tools/validate.py
   ```
   Both must pass. Fix parity/placeholder errors in JSON, never in Lua.
5. If the string is user-facing behavior, update the addon
   `README.md` + `CHANGELOG.md`, bump the addon `.toc` Version and
   root `VERSION` if this PR should release (merge to main with a
   VERSION change auto-tags + publishes; see README).

## Workflow B — add a whole new locale (e.g. German deDE)

Example uses `de-DE` / client code `deDE`; substitute the real codes.
WoW `GetLocale()` codes: `enUS enGB deDE esES esMX frFR itIT koKR
ptBR ruRU zhCN zhTW`.

1. For **each** addon (Skyes_WoWAssistant core,
   Skyes_RangeFacingAlert, Skyes_TankAggroDisplay,
   Skyes_DeathLog):
   copy `locales/en-US.json` → `locales/de-DE.json`.
2. Set `meta.locale` = `"de-DE"`, `meta.clientLocales` = `["deDE"]`.
   The first client code is the registration key
   (`ns.Locales["deDE"]`); generated files contain no `GetLocale()`
   gating.
3. Translate **values only**. Keep keys, placeholders, and section
   structure byte-identical in shape. Use the region's real WoW
   terminology; when unsure of a game term, keep the English game
   term rather than inventing a translation, and flag it in the PR.
4. **Detection patterns (Skyes_RangeFacingAlert only):** fill `detection`
   (`close`/`facing`/`behind`/`range`) with short, distinctive
   substrings of that client language's actual Blizzard error text.
   Capture in game: `/rfa debug`, trigger each failure (too far /
   wrong facing / too close / must be behind), copy the printed
   lines. Matching is case-insensitive substring, order
   close → facing → behind → range, so "too close" patterns must not
   also match range text. Patterns from all locales merge into
   `Locales/detection.lua`; core/TankAggro have no detection.
   If exact Blizzard strings are unverified, say so in the PR —
   primary detection is exact-match on Blizzard global strings
   (`ERR_OUT_OF_RANGE` etc.), patterns are only the fallback.
5. `python3 tools/build_locales.py` — generates
   `<Addon>/Locales/de-DE.lua` (and refreshes `detection.lua`).
6. Wire the runtime in the **core** (`Skyes_WoWAssistant.lua`) —
   modules delegate translation/language to it:
   - `ResolveLocale()`: map the client code (`deDE` → `"deDE"`) and
     the manual override value.
   - `NormalizeLanguage()`: accept the slash input (lowercased,
     e.g. `dede`) and return the canonical saved value.
   - Update `/lang` usage/help strings in all locale JSONs
     (`messages.langUsage`, `commands.lang`) and re-run build.
7. Add `Locales\de-DE.lua` to each addon's `.toc` file list (core + modules),
   **before** the main Lua file. TOC changes need a full client
   restart to test (not just `/reload`).
8. Update `docs/localization.md` (supported list + mapping table),
   per-addon `locales/README.md` if present, root `README.md`
   language mentions, addon `CHANGELOG.md`; bump `.toc` Versions and
   root `VERSION` if releasing.
9. `python3 tools/validate.py` must pass, then build zips and check
   contents include the new `Locales/de-DE.lua` and no `locales/*.json`:
   ```sh
   python3 tools/build_zips.py --out dist
   ```

## Workflow C — fix a translation only

Edit the value in the one JSON, run build + validate, commit JSON and
generated Lua together. No version bump needed unless releasing.

## Verification checklist (report honestly)

- [ ] `build_locales.py` + `validate.py` pass; quote the parity line.
- [ ] Generated Lua diff contains only the intended keys/locales.
- [ ] Zip listing checked (new locale Lua in, JSON/SVG out).
- [ ] State in-game test status truthfully: settings labels register
      at `PLAYER_LOGIN`, so after `/lang` change labels refresh on
      reload; warnings/chat switch immediately. If not tested on a
      real client of that locale, say "not verified in game" —
      especially detection patterns and region terminology.
- [ ] PR description lists: locales touched, keys added, detection
      pattern source (captured vs translated guess), test status.

## Common mistakes

- Editing `Locales/*.lua` directly (overwritten next build; CI diff fails).
- Adding a key to en-US only (parity failure), or translating the key.
- Dropping/duplicating a `%s` placeholder in translation.
- Putting Chinese (or any non-English UI text) in core Lua instead of JSON.
- Forgetting the `.toc` entry for a new locale (file never loads;
  silently falls back to English).
- Forgetting `ResolveLocale`/`NormalizeLanguage` wiring (same symptom).
- Shipping `locales/*.json` in the release zip (build_zips excludes
  them; don't add them back).
- Reviving a separate language-pack addon.

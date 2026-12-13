# <img src="icon.svg" width="40" alt=""> Range & Facing Alert

> ⚠️ **Requires [Skye's WoW Assistant](https://www.curseforge.com/wow/addons/skyes-wow-assistant) (core addon).** Install the core first — this module will not load without it.

Big centre-screen warning when an ability fails because of **range or
facing** — so you see it instantly instead of reading the small red
error text while tanking.

Module of [Skye's WoW Assistant](../Skyes_WoWAssistant/) for
**World of Warcraft: Forever** (Interface 16001) — the core addon is
required. English, Simplified Chinese (zhCN) and Traditional Chinese
(zhTW, Taiwan) are bundled; the shared core language follows your
client locale automatically.

## Purpose

You press a skill, nothing happens. Was the target too far? Too close
(Feral Charge minimum range)? Were you facing the wrong way, or do you
need to be behind it? The game already knows — it prints a small red
error message — but in a pull, with nameplates and spell effects
everywhere, that line is easy to miss. This addon turns that error into
a big pulsing warning (plus an optional sound):

| Warning | Color | Meaning |
|---|---|---|
| `TOO FAR - MOVE CLOSER` | red | Target out of range / too far away |
| `WRONG WAY - FACE THE TARGET` | yellow | Facing the wrong way / target must be in front of you |
| `TOO CLOSE - BACK UP` | blue | Target too close (e.g. Feral Charge minimum range) |
| `WRONG POSITION - GET BEHIND` | yellow | You must be behind your target |

## Install

1. Install the core first: unzip `Skyes_WoWAssistant-<version>.zip`
   into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Unzip `Skyes_RangeFacingAlert-<version>.zip` (or copy this folder)
   alongside it so you have
   `Interface\AddOns\Skyes_RangeFacingAlert\Skyes_RangeFacingAlert.toc`.
   Upgrading from the standalone addon? Delete the old
   `RangeFacingAlert` folder — your settings are preserved
   (SavedVariables name unchanged).
3. Fully restart the client (new folders and `.toc` changes are only
   picked up at startup), then enable **Skye's WoW Assistant** and
   **Range & Facing Alert** on the character screen.
4. That's it — English / zhCN / zhTW are bundled and follow your
   client locale. Override with `/rfa lang auto|en|zhCN|zhTW`
   (sets the shared core language).

## How to use

Nothing to press during a fight: fail an ability for range/facing and
the warning appears. Settings live on this module's tab in the core
window — click the mascot minimap button, type `/rfa` or `/skye rfa`.
Enable/disable the whole module on the core's General tab.

| Setting | Default | Notes |
|---|---|---|
| Enabled | on | Master switch |
| Only in combat | **on** | Out-of-combat failures (e.g. a pull that is out of range) stay quiet |
| Play sound | on | Raid-warning sound, throttled so it can't spam |
| Warn: too far / wrong facing / too close / wrong position | all on | Per-warning toggles |
| Text size | 44 | Slider 24–72 |
| Show for (seconds) | 1.4 | Slider 0.6–3.0 |
| Background opacity | 15% | Slider 0% (transparent) – 100% (solid), live preview |
| Background color | black | RGB sliders + color-picker button when available |

> **Background warning:** the settings panel, live preview and chat warn
> you when the background may hurt gameplay — nearly solid (≥80% opacity,
> blocks your view of the fight), nearly transparent (≤10%, warning text
> hard to read), or a bright color at real opacity (flashes and washes
> out the warning text).
| Debug: print error messages | off | See Troubleshooting |

### Slash commands

| Command | What it does |
|---|---|
| `/rfa` | Open settings |
| `/rfa test [range\|facing\|close\|behind]` | Preview a warning |
| `/rfa unlock` / `/rfa lock` | Drag the warning to a new position, then lock it (saved) |
| `/rfa combat` | Toggle only-in-combat |
| `/rfa sound` | Toggle sound |
| `/rfa size <24-72>` | Warning text size |
| `/rfa bg <0-100>` / `/rfa bg RRGGBB` | Background opacity % / background color |
| `/rfa minimap` | Toggle the shared core minimap button |
| `/rfa lang auto\|en\|zhCN\|zhTW` | Warning/settings language (`auto` follows the client locale; legacy `zh` = zhCN) |
| `/rfa on` / `/rfa off` | Enable / disable |
| `/rfa debug` | Print every UI error message to chat |
| `/rfa reset` | Back to defaults |
| `/rfa help` | List commands |

## Troubleshooting

A failure that should warn but doesn't? Run `/rfa debug`, trigger the
failure once, and copy the printed chat line — that is the exact error
text your client used, and it can be added to the detection patterns
(see Development). Remember only-in-combat is on by default: an
out-of-combat failure is supposed to stay quiet.

## How it works

The game fires `UI_ERROR_MESSAGE` with a localized string when an
ability fails. The addon matches that string first against Blizzard's
own global-string constants (`ERR_OUT_OF_RANGE`,
`ERR_BADATTACKFACING`, `SPELL_FAILED_TOO_CLOSE`, …), which the client
has already localized, then against substring fallback patterns for
all supported locales (`Locales/detection.lua`, generated — checked in
the order close → facing → behind → range). If the message itself is
a secret value it is never compared; the addon asks the game for the
plain text for that message type instead. No combat-log parsing, no
range polling, no protected calls — it displays and reminds, it never
casts or decides for you.

## Development

Repo root is one level up; run tools from there.

- **Strings:** edit `locales/en-US.json` / `zh-CN.json` / `zh-TW.json`
  (source of truth — see [locales/README.md](locales/README.md) and
  [docs/localization.md](../docs/localization.md)), then
  `python3 tools/build_locales.py`. Never edit generated
  `Locales/*.lua`. All locales' UI strings and detection patterns are
  bundled in the addon.
- **Validate:** `python3 tools/validate.py` — locale parity,
  generated-file freshness, TOC checks, no Chinese text in core code
  or English strings.
  CI runs it (plus `luac5.1` syntax) on every PR.
- **Icon:** `python3 tools/make_icons.py` renders `icon.png` /
  `icon.tga` from `icon.svg` (binaries are gitignored; zips carry the
  `.tga`). The icon is circular-safe for the addon list. This
  module has no minimap button or compartment entry of its own —
  the core `Skyes_WoWAssistant` owns the shared mascot button.
- **Release zip:** `python3 tools/build_zips.py`.
- **Version bump:** `## Version:` in `Skyes_RangeFacingAlert.toc` + a
  `CHANGELOG.md` entry, together.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../LICENSE](../LICENSE).

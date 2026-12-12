# <img src="icon.svg" width="40" alt=""> Range & Facing Alert

Big centre-screen warning when an ability fails because of **range or
facing** — so you see it instantly instead of reading the small red
error text while tanking.

Part of [Skye's WoW Addons](../README.md) for **World of Warcraft:
Forever** (Interface 16001). English, Simplified Chinese (zhCN) and
Traditional Chinese (zhTW, Taiwan) are bundled — the UI follows your
client locale automatically, nothing extra to install.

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

1. Unzip `RangeFacingAlert-<version>.zip` (or copy this folder) into
   `World of Warcraft\_forever_\Interface\AddOns\` so you have
   `Interface\AddOns\RangeFacingAlert\RangeFacingAlert.toc`.
2. Fully restart the client (new folders and `.toc` changes are only
   picked up at startup), then enable **Range & Facing Alert** on the
   character screen.
3. That's it — English / zhCN / zhTW are bundled and follow your
   client locale. Override with `/rfa lang auto|en|zhCN|zhTW`.

## How to use

Nothing to press during a fight: fail an ability for range/facing and
the warning appears. Settings live in the native panel —
**Esc → Options → AddOns → Range & Facing Alert** — or click the
bear-paw minimap button (or the addon-compartment entry), or type
`/rfa`.

| Setting | Default | Notes |
|---|---|---|
| Enabled | on | Master switch |
| Only in combat | **on** | Out-of-combat failures (e.g. a pull that is out of range) stay quiet |
| Play sound | on | Raid-warning sound, throttled so it can't spam |
| Warn: too far / wrong facing / too close / wrong position | all on | Per-warning toggles |
| Text size | 44 | Slider 24–72 |
| Show for (seconds) | 1.4 | Slider 0.6–3.0 |
| Background opacity | 45% | Slider 0% (transparent) – 100% (solid), live preview |
| Background color | black | RGB sliders + color-picker button when available |

> **Background warning:** the settings panel, live preview and chat warn
> you when the background may hurt gameplay — nearly solid (≥80% opacity,
> blocks your view of the fight), nearly transparent (≤10%, warning text
> hard to read), or a bright color at real opacity (flashes and washes
> out the warning text).
| Show minimap button | on | Click for settings, drag along the minimap edge to move |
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
| `/rfa minimap` | Toggle the minimap button |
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
  `.tga`). The icon is circular-safe for the minimap addon
  compartment grid.
- **Release zip:** `python3 tools/build_zips.py`.
- **Version bump:** `## Version:` in `RangeFacingAlert.toc` + a
  `CHANGELOG.md` entry, together.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../LICENSE](../LICENSE).

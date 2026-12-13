# <img src="icon.svg" width="40" alt=""> Tank Aggro Display

> ⚠️ **Requires [Skye's WoW Assistant](https://www.curseforge.com/wow/addons/skyes-wow-assistant) (core addon).** Install the core first — this module will not load without it.

Shows, on every enemy nameplate, whether that enemy is actually on
you — the question every tank asks mid-pull and can't answer from the
health bars alone.

Module of [Skye's WoW Assistant](../Skyes_WoWAssistant/) for
**World of Warcraft: Forever** (Interface 16001) — the core addon is
required. English, Simplified Chinese (zhCN) and Traditional Chinese
(zhTW, Taiwan) are bundled; the shared core language follows your
client locale automatically.

## Purpose

While tanking a pack you often can't tell which mobs are hitting you,
which are about to peel onto the healer, and which you never had.
This addon puts the answer on each enemy's nameplate health bar: a
shield/warning icon to the left of the bar plus a colored border
around it.

| Indicator | Meaning |
|---|---|
| Green shield + green border | On you, secure |
| Yellow shield + yellow border | On you, but someone is close to pulling it off you |
| Red mark + red border | **Not on you** — lost it, or never had it |

## Install

1. Install the core first: unzip `Skyes_WoWAssistant-<version>.zip`
   into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Unzip `Skyes_TankAggroDisplay-<version>.zip` (or copy this folder)
   alongside it so you have
   `Interface\AddOns\Skyes_TankAggroDisplay\Skyes_TankAggroDisplay.toc`.
   Upgrading from the standalone addon? Delete the old
   `TankAggroDisplay` folder — your settings are preserved
   (SavedVariables name unchanged).
3. Fully restart the client (new folders and `.toc` changes are only
   picked up at startup), then enable **Skye's WoW Assistant** and
   **Tank Aggro Display** on the character screen.
4. Turn enemy nameplates on: Options → Interface → Nameplates, or
   press **V**. No nameplates, nothing to draw on.
5. That's it — English / zhCN / zhTW are bundled and follow your
   client locale. Override with `/tad lang auto|en|zhCN|zhTW`
   (sets the shared core language).

## How to use

Pull a pack in a group and read the colors: green is fine, yellow
means build threat on that mob now, red means taunt or go get it.
Settings live on this module's tab in the core window — click the
mascot minimap button, type `/tad` or `/skye tad`. Enable/disable the
whole module on the core's General tab.

| Setting | Default | Notes |
|---|---|---|
| Enabled | on | Master switch |
| Only in combat | **on** | Only show while you are fighting |
| Only in a group | off | Solo, everything targets you anyway; on = hide the indicator when solo |
| Show green when secure | on | Off = only yellow/red warnings |
| Colored border | on | Border around the enemy health bar |
| Icon size | 20 | Slider 12–40 |

### Slash commands

| Command | What it does |
|---|---|
| `/tad` (or `/tankaggro`) | Open settings |
| `/tad on` / `/tad off` | Enable / disable |
| `/tad combat` | Toggle only-in-combat |
| `/tad group` | Toggle only-in-group |
| `/tad minimap` | Toggle the shared core minimap button |
| `/tad lang auto\|en\|zhCN\|zhTW` | UI language (`auto` follows the client locale; legacy `zh` = zhCN) |
| `/tad reset` | Back to defaults |
| `/tad help` | List commands |

## Troubleshooting

No indicators? Check, in order: enemy nameplates are on (V), you are
in combat (only-in-combat is on by default), and the addon is enabled
on the character screen. Run `/tad debug` while targeting an enemy in
combat for a full gate/threat readout. Idle mobs that aren't in combat
intentionally show nothing.

## How it works

`UnitThreatSituation("player", unit)` returns the threat status per
nameplate (3 = tanking securely, 2 = tanking insecurely, 0–1 = not
tanking, nil = not on its threat table). The detailed threat numbers
are secret values on Forever and are never read; the status code is
guarded with `issecretvalue()` / `canaccessvalue()` before any
comparison, and a secret status hides the indicator instead of
erroring. As a cross-check, the enemy's target (`unit.."target"`) is
compared with the player when that answer is readable. The addon
draws its own overlay frame next to the health bar and never modifies
Blizzard's nameplate widgets; visible plates are polled a few times a
second. No combat-log parsing; it never casts, targets, or taunts
for you.

## Development

Repo root is one level up; run tools from there.

- **Strings:** edit `locales/en-US.json` / `zh-CN.json` / `zh-TW.json`
  (source of truth — see [locales/README.md](locales/README.md) and
  [docs/localization.md](../docs/localization.md)), then
  `python3 tools/build_locales.py`. Never edit generated
  `Locales/*.lua`. All locales' UI strings are bundled in the addon;
  this addon has no detection patterns.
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
- **Version bump:** `## Version:` in `Skyes_TankAggroDisplay.toc` + a
  `CHANGELOG.md` entry, together.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../LICENSE](../LICENSE).

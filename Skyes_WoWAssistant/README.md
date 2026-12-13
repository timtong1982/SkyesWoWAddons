# Skye's WoW Assistant (core)

**Modules:** [Range & Facing Alert](https://www.curseforge.com/wow/addons/range-facing-alert) · [Tank Aggro Display](https://www.curseforge.com/wow/addons/tank-aggro-display) — install at least one module; the core alone only provides the shared shell.

Shared core for Skye's module addons on **World of Warcraft: Forever**
(Interface 16001). It owns the shell so modules don't each need one:

- **One minimap button** — the border-collie mascot, named frame
  `Skyes_WoWAssistantMinimapButton` so collectors (Pig, ...) find it.
  Click for settings, drag along the minimap edge to move. Tooltip
  shows each installed module's on/off state. No LibDBIcon
  registration (collectors already collect the named button;
  registering would duplicate it).
- **One tabbed settings window** — General tab (language, minimap
  button, module enable toggles) plus one tab per installed module.
  `/skye` opens it; `/skye rfa` / `/skye tad` jump to a module tab.
  Esc → Options → AddOns also has an entry that opens the window
  when the client provides the settings-button API.
- **Shared language** — English / Simplified Chinese (zhCN) /
  Traditional Chinese (zhTW, Taiwan) bundled; follows the client
  locale, override with `/skye lang auto|en|zhCN|zhTW` (module
  `/rfa lang` / `/tad lang` set the same shared setting).
- Addon-compartment entry.

## Modules

| Module | What it does | Command |
|---|---|---|
| [Skyes_RangeFacingAlert](../Skyes_RangeFacingAlert/) | Big warning on range/facing ability failures | `/rfa` |
| [Skyes_TankAggroDisplay](../Skyes_TankAggroDisplay/) | Green/yellow/red aggro state on enemy nameplates | `/tad` |

Modules declare `## Dependencies: Skyes_WoWAssistant` and will not
load without the core. Install the core plus whichever modules you
want; each module keeps its own SavedVariables and settings.

## Install

Unzip `Skyes_WoWAssistant-<version>.zip` plus the module zips you
want into `World of Warcraft\_forever_\Interface\AddOns\`, fully
restart the client, enable on the character screen. Upgrading from
the pre-1.0.0 standalone addons: delete the old `RangeFacingAlert`
and `TankAggroDisplay` folders (settings are preserved — module
SavedVariables names are unchanged).

## Icon

The mascot icon is rendered by `tools/make_icons.py` from
`assets/skye.webp` (head crop, circular mask, gold ring) — there is
deliberately no `icon.svg`; the webp is the source of truth.
`icon.png` / `icon.tga` are generated and gitignored; release zips
carry the `.tga`.

## Development

Strings: `locales/*.json` (source of truth) → generated `Locales/*.lua`
via `python3 tools/build_locales.py`; never edit generated Lua.
Validate/lint/zip from the repo root: `./build-validate.sh --zips
--require-lint`. Module registration API: `Skyes_WoWAssistant:RegisterModule`
in `Skyes_WoWAssistant.lua` (id, title, buildTab, setEnabled,
isEnabled, statusText); tab widget helpers (Checkbox/Slider/Header/
Note/Button) are built by the core and passed to `buildTab`.

## License

MIT — see [../LICENSE](../LICENSE).

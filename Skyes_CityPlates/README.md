# <img src="icon.svg" width="40" alt=""> City Plates

> ⚠️ **Requires [Skye's WoW Assistant](https://www.curseforge.com/wow/addons/skyes-wow-assistant) (core addon).** Install the core first — this module will not load without it.

In a capital city, especially near the auction house, hundreds of
nameplates — players, pets, minions, NPCs — can make the game very
laggy. City Plates turns nameplates **off** when you enter a major
city and **restores your previous settings** when you leave.

Module of [Skye's WoW Assistant](../Skyes_WoWAssistant/) for
**World of Warcraft: Forever** (Interface 16001) — the core addon is
required. English, Simplified Chinese (zhCN) and Traditional Chinese
(zhTW, Taiwan) are bundled; the shared core language follows your
client locale automatically.

## How it works

- **Capital cities:** Stormwind, Orgrimmar, Ironforge, Thunder Bluff,
  Darnassus, Undercity, The Exodar, Silvermoon, Shattrath, Dalaran
  (detected by map ID, with zone-name fallback in en/zhCN/zhTW).
- On entering, your current nameplate settings (all/enemy/friendly
  plates, pets, minions, guardians, totems, minus mobs, friendly
  NPCs) are saved, then set to off. Saved values persist in
  SavedVariables, so logging out or `/reload` inside a city still
  restores correctly when you eventually leave.
- On leaving, each setting is restored **only if it still holds the
  off value we set** — if you changed a nameplate setting yourself
  while in the city, your change wins and is never overwritten.
- **Transport-proof:** one reconcile step runs on every zone change,
  loading screen, login and taxi landing, and state always follows
  your *current* zone. Walking, flight paths, portals, hearthstone,
  mage portals, warlock/meeting-stone summons, boats/zeppelins,
  entering/leaving an instance and releasing to a graveyard all
  reconcile the same way. Flying **over** a city on a taxi changes
  nothing; leaving by taxi restores on landing, not takeoff.
- Secure nameplate CVars cannot change in combat, so a switch that
  lands during combat waits until combat ends.
- Event-driven only: no polling, no per-frame work.
- **Restore nameplates now** (settings button or
  `/cityplates restore`) restores immediately and pauses until you
  leave and re-enter a capital city.
- Turning the module off (its own toggle or the core General-tab
  toggle) restores your nameplates immediately.
- A center-screen **heads-up message** (on by default, separate
  toggle) shows "Nameplates OFF" with the city name when plates
  turn off and "Nameplates ON" when they are restored — only on an
  actual switch, never while flying over a city.

## Settings

In the core settings window (`/skye cityplates` or `/cityplates`):
an intro explaining why and how, enable toggle (on by default),
private chat-line and heads-up message toggles, current zone/state
line, and the restore-now button.

## Commands

| Command | What |
|---|---|
| `/cityplates` | Open City Plates settings |
| `/cityplates on` / `off` / `toggle` | Enable/disable (disabling restores plates) |
| `/cityplates status` | Current zone and state |
| `/cityplates restore` | Restore nameplates now, pause until re-entry |
| `/cityplates debug` | Zone/mapID and each CVar's current/saved value |
| `/cityplates lang auto\|en\|zhCN\|zhTW` | Shared core language |

## Notes

- Forever map IDs and CVar names are not fully verified yet;
  `/cityplates debug` in a city shows what the client reports.
  Unknown CVars are skipped, never errored on.
- Nothing is announced to other players; the only chat output is a
  private line you can turn off.

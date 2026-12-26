# <img src="icon.svg" width="40" alt=""> City Plates

> ⚠️ **Requires [Skye's WoW Assistant](https://www.curseforge.com/wow/addons/skyes-wow-assistant) (core addon).** Install the core first — this module will not load without it.

In a capital city, especially near the auction house, hundreds of
overhead names — players, pets, minions, NPCs — are the root cause
of the lag. City Plates turns **names off** when you enter a
capital city and **restores your previous settings** when you
leave. Nameplate bars are left completely untouched.

Module of [Skye's WoW Assistant](../Skyes_WoWAssistant/) for
**World of Warcraft: Forever** (Interface 16001) — the core addon is
required. English, Simplified Chinese (zhCN) and Traditional Chinese
(zhTW, Taiwan) are bundled; the shared core language follows your
client locale automatically.

> **Tip:** keep overhead names **shown** in the game settings while
> you are out in the field — names on makes for a better gaming
> experience. With this addon enabled, names turn off automatically
> in capital cities (no lag), and come back on by themselves when
> you return to the field.

## How it works

- **Capital cities:** Stormwind, Orgrimmar, Ironforge, Thunder Bluff,
  Darnassus, Undercity, The Exodar, Silvermoon, Shattrath, Dalaran
  (detected by map ID, with zone-name fallback in en/zhCN/zhTW).
- On entering, your current overhead-name settings (friendly/enemy
  player, pet, minion, guardian and totem names, NPC and
  non-combat creature names, guild and PvP titles) are saved,
  then set to off. Nameplate-bar settings are never touched.
  Interactive and special friendly NPC names (vendors, quest
  givers, flight masters) and your own name stay visible, so the
  city remains navigable. Saved values persist in
  SavedVariables, so logging out or `/reload` inside a city still
  restores correctly when you eventually leave.
- On leaving, each setting is restored **only if it still holds the
  off value we set** — if you changed a name setting yourself
  while in the city, your change wins and is never overwritten.
- **Transport-proof:** one reconcile step runs on every zone change,
  loading screen, login and taxi landing, and state always follows
  your *current* zone. Walking, flight paths, portals, hearthstone,
  mage portals, warlock/meeting-stone summons, boats/zeppelins,
  entering/leaving an instance and releasing to a graveyard all
  reconcile the same way. Flying **over** a city on a taxi changes
  nothing; leaving by taxi restores on landing, not takeoff.
- Secure name CVars cannot change in combat, so a switch that
  lands during combat waits until combat ends.
- Event-driven only: no polling, no per-frame work.
- **Restore names now** (settings button or
  `/cityplates restore`) restores immediately and pauses until you
  leave and re-enter a capital city.
- Turning the module off (its own toggle or the core General-tab
  toggle) restores your names immediately.
- A center-screen **heads-up message** (on by default, separate
  toggle) shows "Names OFF" with the city name when they turn
  off and "Names ON" when restored — only on an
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
| `/cityplates on` / `off` / `toggle` | Enable/disable (disabling restores names) |
| `/cityplates status` | Current zone and state |
| `/cityplates restore` | Restore names now, pause until re-entry |
| `/cityplates debug` | Zone/mapID and each CVar's current/saved value |
| `/cityplates lang auto\|en\|zhCN\|zhTW` | Shared core language |

## Notes

- Forever map IDs and CVar names are not fully verified yet;
  `/cityplates debug` in a city shows what the client reports.
  Unknown CVars are skipped, never errored on.
- Nothing is announced to other players; the only chat output is a
  private line you can turn off.

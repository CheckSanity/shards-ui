# Shards UI

All-in-one World of Warcraft UI replacement: unit and group frames, action bars, nameplates, cast bars, auras, bags, loot,
chat, quests, minimap, tooltips and Blizzard's windows, with **no dependencies** and full **gamepad** support.

Client: `_forever_` (interface `16001`). Retail comes later.

> Status: before the first release; most of it is built and is being checked in game. What is left: [docs/PLAN.md](docs/PLAN.md).

## Install for development

```powershell
.\scripts\link.ps1
```

This creates a junction in `World of Warcraft\_forever_\Interface\AddOns` for `Shards/` (the core)
and every `Shards_*` pack folder in this repo. Packs are load-on-demand: Shards loads one only when a
module in it is switched on. Edit files here, then `/reload` in game. New files (Lua, fonts, textures,
`Bindings.xml`), any `.toc` change and a new pack folder need a full game restart.
Use `-Flavor _retail_` or `-WowPath <path>` for other installs.

## Usage

| Command | Action |
|---|---|
| `/shards` | Open the settings |
| `/shards setup` | The first-run questions again |
| `/shards move` | Edit layout: grid, snapping, Save / Cancel (Desktop) |
| `/shards lock` | Save the layout and leave edit mode |
| `/shards preview` | Show sample data on unit frames and cast bars |
| `/shards size [monitor\|laptop\|handheld]` | With a gamepad: show or pick the screen size (each has its own layout; reloads) |
| `/shards screen [deck\|ally\|1280x800\|off]` | Play in a window the size of a handheld's screen |
| `/shards reload` | Reload the UI (a "Reload UI" key binding is under Key Bindings > AddOns) |
| `/shards reset <key\|all>` | Reset frame positions |
| `/shards modules` | List modules |
| `/shards enable <module>` / `disable <module>` | Toggle a module (reload) |
| `/shards profile [name]` | Show or switch profile |
| `/shards wipe` | Delete everything Shards saved |
| `/shards debug` | Toggle debug output |
| `/shards errors [clear]` | Show or clear the error log |
| `/shards help` | All commands |

With Blizzard's "Gamepad UI" option on, every window works with the pad: the D-pad moves, **A** acts, **B** goes back.

## Checks

No Lua is needed, only Node:

```powershell
node scripts/luacheck.js <files>
```

```powershell
node scripts/check-pad.js
```

```powershell
node scripts/check-setup.js
```

```powershell
node scripts/check-api.js <wow-ui-source>
```

Syntax and globals; the gamepad rules; the onboarding's rows; the game functions and events we use against a checkout of
Blizzard's UI source (`wow-ui-source`, branch `forever`).

## Docs

| | |
|---|---|
| [PLAN](docs/PLAN.md) | what is left |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | how the core and modules fit together |
| [MODULES](docs/MODULES.md) | packs, settings schema, rules between modules |
| [DESIGN](docs/DESIGN.md) | colours, type, sizes, states |
| [MODES](docs/MODES.md) | Desktop, gamepad, screen sizes, what is saved |
| [WINDOWS](docs/WINDOWS.md) | where windows open |
| [ONBOARDING](docs/ONBOARDING.md) | the first run, reset and delete |
| [REFACTOR](docs/REFACTOR.md) | Desktop base, gamepad in files of its own: the rules |
| [GAMEPAD](docs/GAMEPAD.md) | the client's gamepad UI, our bars, taint |
| [PAD_FLOW](docs/PAD_FLOW.md) | every window with a pad |
| [GAMEPAD_BINDING](docs/GAMEPAD_BINDING.md) | the gamepad bar editor |
| [GROUP_FRAMES](docs/GROUP_FRAMES.md) | party, raid, click casting, Group Mode |
| [SPELLBOOK](docs/SPELLBOOK.md) | the spellbook |

# Contributing

Bugs and ideas: [README](README.md#something-is-broken). This page is for changing the addon itself.

## Before you start

- A small fix: just send it.
- Something bigger (a new part, a new look, a new setting): [open an idea](https://github.com/CheckSanity/shards-ui/issues/new/choose) first, so
  nobody works for nothing. [docs/PLAN.md](docs/PLAN.md) lists what is known and planned.

## Setup

You need the game, Git and [Node](https://nodejs.org) (for the checks). No Lua, no packages to install.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\link.ps1   # or double-click scripts\link.cmd
```

This links the core (`Shards/`) and every `Shards_*` folder into `World of Warcraft\_forever_\Interface\AddOns`, so the game runs your
working copy. (Windows blocks scripts by default; the flag allows this one run.) `-WowPath <path>` if the game is elsewhere.

After an edit: `/reload`. New files, a changed `.toc` and a new folder need a full restart of the game.

| Command | For |
|---|---|
| `/shards errors [clear]` | the error log |
| `/shards preview` | sample data on frames and cast bars |
| `/shards modules`, `enable <module>`, `disable <module>` | parts on and off |
| `/shards screen deck` | the game in a window the size of a handheld's screen (`off` goes back) |
| `/shards meter sim <name>`, `loot rolls 3`, `chat test`, `plates test` | made-up fights, rolls, chat, nameplates |
| `/shards debug` | debug output |

## Rules that matter most

The full list is in [CLAUDE.md](CLAUDE.md), with the reasons in `docs/`. In short:

- **With every part off, the game looks and behaves like stock.** Code that changes Blizzard's UI lives in a module
- **No libraries** (no Ace3, LibStub, oUF)
- **Secret values:** health, power, aura times and more can be shown, not compared or calculated with
- **Never touch protected frames in a fight;** no `Hide()` on Blizzard's Edit Mode frames
- **Desktop code and gamepad code are in separate files** (`Shards_Gamepad/`)
- **Colours, sizes and fonts** come from [docs/DESIGN.md](docs/DESIGN.md): no borders, no blue or purple theme colours
- **Every setting** has a label and a description in plain English

## Checks

```powershell
node scripts/release.js check
```

Syntax, globals, the gamepad rules, the setup's questions, versions, links. GitHub runs it on every pull request. If you call a game function you
haven't used before, also check it against Blizzard's own source (`wow-ui-source`, branch `forever`):

```powershell
node scripts/check-api.js <folder of wow-ui-source>
```

The scripts can't see the game. Try your change there, with mouse and keyboard and, if it has a gamepad side, with Gamepad UI on.

## Pull requests

- One change per pull request, with what it does and how you tried it
- A screenshot, before and after, if it can be seen
- A line under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) if players notice it, in plain words. If it changes an answer in [FAQ.md](FAQ.md), change that too

## Licence of what you send

What you contribute is under the project's [licence](LICENSE.md), like the rest. By sending it you also allow CheckSanity to license it on other
terms as part of Shards UI; otherwise nobody could ever agree to a use the licence doesn't cover. You keep the copyright to your work.

## Documentation

| | |
|---|---|
| [ARCHITECTURE](docs/ARCHITECTURE.md) | how the core and modules fit together: start here |
| [MODULES](docs/MODULES.md) | packs, settings schema, rules between modules |
| [DESIGN](docs/DESIGN.md) | logo, colours, type, sizes, states |
| [MODES](docs/MODES.md) | Desktop, gamepad, screen sizes, what is saved |
| [WINDOWS](docs/WINDOWS.md) | where windows open |
| [ONBOARDING](docs/ONBOARDING.md) | the first run, reset and delete |
| [REFACTOR](docs/REFACTOR.md) | Desktop base, gamepad in files of its own: the rules |
| [GAMEPAD](docs/GAMEPAD.md) | the client's gamepad UI, our bars, taint |
| [PAD_FLOW](docs/PAD_FLOW.md) | every window with a pad |
| [GAMEPAD_BINDING](docs/GAMEPAD_BINDING.md) | the gamepad bar editor |
| [GROUP_FRAMES](docs/GROUP_FRAMES.md) | party, raid, click casting, Group Mode |
| [SPELLBOOK](docs/SPELLBOOK.md) | the spellbook |
| [LOOKS](docs/LOOKS.md) | the skins of the HUD, making a new one |
| [FAQ](FAQ.md) | players' questions, addons we work with |
| [PLAN](docs/PLAN.md) | what is left |
| [store/README](store/README.md) | screenshots, the CurseForge page, changelog and releases |

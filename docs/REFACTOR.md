# Desktop base, gamepad on top

How pad code is kept apart from the rest. Built in eight stages, 2026-12-23 and 24 (`git log`); 29 exceptions are left in
`scripts/pad-exceptions.json`, all in the core. Section numbers are kept: code refers to them.

1. Blizzard's "Gamepad UI" option alone decides Desktop or Gamepad.
2. Gamepad has three screen sizes: Monitor, Laptop, Handheld.
3. Desktop is the base. Gamepad adds controls and takes things away, in files of its own.
4. Gamepad has a short list of settings and no layout editing.
5. One way for windows to look, move focus and scroll with a pad. The character and camera stay still meanwhile.

Read from Blizzard's source: wow-ui-source, branch `forever`, 1.60.1 (71619).

## 2. What Blizzard gives us

| Need | Blizzard's API | Use |
|---|---|---|
| Which input | `C_InputInterfaceStyle.GetCurrentStyle()`; event `INPUT_DEVICE_INTERFACE_TRANSITION` (new, old); CVar `InputDeviceInterfaceStyle` at load | The only source of the mode |
| Handheld or not | `PlatformIsHandheld()` (Blizzard's own default for the option) | First guess of the size |
| Taking a stick | `EnableGamePadStick(true)` and `OnGamePadStick(self, stick, x, y)`. The sticks are named `"Movement"` and `"Camera"`. Returning `false` means handled, `true` passes it on | Our list movement. `InputAxisBinding.lua` and `SoftCursor.lua` do exactly this |
| After a stick changes owner | Blizzard swallows it until it is back in the middle (`waitForCentering`) | Same rule, so closing a window doesn't make the character jump |
| Window focus | `FrameControlsManager`: `isUIFocused`, `focusedFrame`, wrapped `FrameShown` / `FrameHidden` | As now |
| Window open, player walking | `ToggleUIFocus` clears `isUIFocused`, the window stays | We release sticks and keys then |

Blizzard blocks only the D-pad and face buttons while a window has focus. It takes the right stick only over a
scroll frame, and never takes the left one: walking with a window open is its normal behaviour. Holding the
character still is our addition.

`EnableGamePadStick` is protected in combat, as `Hide` is. Checked in game: returning `false` for `"Movement"` stops the character.

## 3. The model

```
ns.Input:IsPad()     Blizzard's option, fixed at load
ns.Input:Size()      "desktop" | "monitor" | "laptop" | "handheld"
```

- **Input** is not a Shards setting. If the option changes in play, we ask to reload; frames are built at login.
- **Size** exists only with a pad. The first guess is Handheld when `PlatformIsHandheld()`, else Monitor.
  The game can't tell a laptop from a monitor, so Laptop is picked by hand.
- **Data** for a size falls back: `handheld → laptop → monitor → desktop`. A module writes only what differs.
- In code: `ns.Input:Layout()` and `only = ...` (docs/MODES.md).

### Settings

Desktop values stay where they are. The pad has its own small tree, `profile.pad`. A row says what it is there:

| Row | With a pad |
|---|---|
| no tag | not shown; the module's pad default applies, whatever Desktop has |
| `pad = "own"` | shown; its own value |
| `pad = "shared"` | shown; the same value as Desktop (a habit, not a look: auto turn-in, sell junk) |
| `pad = "follow"` | not shown; Desktop's value applies (chat keywords, never-sell list) |

No tag is the safe case: a new desktop setting can't change the gamepad by accident.

Positions with a pad come from code, one table per size. Edit Mode, "Edit layout", "Reset layout" and the
window-position rows are Desktop only. `/shards move` says so.

## 4. The code

### Files

```
Shards/Core/Input.lua          input and size
Shards_Gamepad/Core/Bridge.lua  the only file that touches FrameControlsManager and SmartNavigation
Shards_Gamepad/Core/Sticks.lua  takes the sticks while a window has focus
Shards_Gamepad/Core/Keys.lua  bindings, secure clicks
Shards_Gamepad/Core/Focus.lua  marker, window glow, tooltip place
Shards_Gamepad/Core/Hints.lua  glyphs, legend, hint bar
Shards_Gamepad/Core/Walk.lua  focus over our elements
Shards_Gamepad/Core/Window.lua  the one entry point: ns.Pad:Attach(frame, spec)
Shards_Gamepad/Core/Combat.lua  a fight starts: every window closes
Shards_Gamepad/Core/Panels.lua  the focus button with no window open: loot feed, quest list
Shards_Gamepad/Core/Profile.lua  the pad's settings
Shards_Gamepad/Core/Adapt.lua  what the core does differently with a pad
Shards_Gamepad/Config/*.lua        the pad's settings window and its steps of the first run
Shards_Gamepad/Bars/*.lua          Gamepad Bars, Rings, Hints
Shards_Gamepad/Modules/<Module>Pad.lua   the pad's part of a module
Shards_<Pack>/<Module>/<Module>.lua      base: desktop, complete on its own
```

### How a pad file changes its module

All of it is one pack, `Shards_Gamepad`, loaded after the others and only while the game's Gamepad UI is on, so Desktop never
reads it. A module's pack may be off: the guard covers that too. (Turned on in play, the pack is loaded for the "reload"
question only, `Input:PadLive`: the guard keeps the modules as they are.)

```lua
local ns = Shards
if not ns.Input:IsPad() or not ns:GetModule("Merchant") then return end
local M = ns:GetModule("Merchant")

local build = M.BuildRow
function M:BuildRow(...)            -- add to a step of the base
  local row = build(self, ...)
  row.padActions = rowActions
  return row
end
function M:BuildSearch() end        -- take a step away
```

The base is cut into small named steps (`BuildHeader`, `BuildSearch`, `BuildRow`, `RowHint`, `ShowTooltip`...)
so the pad file has something to hold. No plugin system, just methods.

### The other way round

What is Desktop's only is small: Action Bars and Emotes. Their files stop after `ns:NewModule` with
`if not ns.Input:Fits("desktop") then return end`: with a pad only the settings stay in memory, so they are saved right.

### Rules, checked by a script

`node scripts/check-pad.js`, run with `luacheck.js`:

1. A base file has no pad check and no `ns.Pad` call. A list of today's exceptions may only shrink.
2. A pad file starts with the guard above.
3. Every method a pad file replaces exists in the base; one it adds has "Pad" in its name (`PadItems`). Renaming a desktop method then fails the check
   instead of breaking the gamepad silently.
4. Only `Bridge.lua` names Blizzard's gamepad globals. `GamepadBars`, `GamepadRings` and `GamepadHints` are allowed too.

### One window contract

`ns.Pad:Attach(frame, spec)`. `drive = "ours"` (Walk): anything Shards draws. `drive = "blizzard"` (Dress and Window): where Blizzard's code must do the work (talents, Legacy,
the map, the bags' secure item buttons). The chat keyboard keeps its own keys.

| Input | In every window |
|---|---|
| D-pad, left stick | move focus; hold repeats; the list follows |
| Right stick | scroll the list or text under focus |
| A | main action |
| B | one step back, then close |
| X | second action |
| Y | more |
| LB / RB | tabs |
| LT / RT | previous / next window |

The same for all: gold marker, hint bar, no cross, no search box, tooltip beside the window, no mouse words.
A window gives its lists and actions; it doesn't draw or bind any of this itself.

**Sticks** (`Shards_Gamepad/Core/Sticks.lua`). One frame of ours takes both while a Shards window has focus. A stick changes hands
only in the middle: one already pushed when a window opens stays the game's until it is let go, one still pushed
when it closes stays ours until then. It lets go when the player goes back to walking (`isUIFocused` off), when a Blizzard window has focus, and when
combat starts: bindings can't change then, and the player must be able to move.

**Nothing polls while the pad plays the game.** Blizzard's `Gamepad.RefreshFrameFocus` and our own `ns.Pad:Changed()`
(`Bridge.lua`; `Pad:Hold` and our keys call it) wake the sticks and the driver of `Window.lua`; both sleep again when no
window has the focus. The hint bar and the keys follow at once after a change, else four times a second: code that changes
what a key does or says without moving the focus calls `ns.Pad:Changed()` if that is too slow.

**A fight closes every window** (`Shards_Gamepad/Core/Combat.lua`, user's call 2026-12-24: always, no setting). In the last moment
before the combat rules hold; Shards windows as B closes them, Blizzard's through a secure snippet.

## 5. On the screen with a pad

| Module | With a pad |
|---|---|
| Action Bars, Click Casting, Emotes | off: Desktop only |
| Gamepad Bars, Rings, Hints | on; no size setting |
| Chat | small at rest, an on-screen keyboard while writing; text size and keyboard are settings |
| Unit and Group Frames, Cast Bars, Auras, Breath | same look; no fade "until hovered": there is no hover |
| Nameplates, Combat Text | same look; of Nameplates who gets a plate, how far, and the game's names over heads are in the settings |
| Meter, Loot feed, Quest Tracker | always readable without hover; their small buttons live in Settings |
| Buff Reminders | shown; casting from an icon needs a mouse |
| Minimap, Top Strip | no hover menu, no tray |
| Tooltips, Item Tooltips | fixed spot, prompt line |

Windows: PAD_FLOW.md 3. The base keeps small steps to hold (`Row`, `RowEnter`, `RowLeave`, `BuildSkin`, `Build`, `Update` /
`Refresh`), and the module's table is the module itself (`local M = ns:NewModule(...)`), so the pad file reaches it.
Moving code and changing what it does are two steps: first the move, then the change.

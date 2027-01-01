# Shards UI — Architecture

## Layout

```
Shards/                 the core addon: always loaded, changes nothing in Blizzard's UI by itself
  Shards.toc            load order lives here
  Bindings.xml          key bindings (reload, settings, emotes, next missing buff, weapons after fishing)
  Locales/enUS.lua      ns.L strings (other locales fall back to enUS)
  Core/
    Init.lua            namespace, print/debug, error log, event dispatcher, callbacks
    Compat.lua          client flavor, secret values (IsSecret / Plain), aura reads, addon loading
    Utils.lua           table helpers, formatting, combat queue
    Catalogue.lua       every module: label, summary, category, pack, what it replaces, class
    Settings.lua        settings schema: defaults, get/set/reset, reload tracking
    Input.lua           gamepad or not, the screen size, whose layout (docs/MODES.md)
    Database.lua        SavedVariables, defaults, profiles
    Packs.lua           loads the packs this character needs; module state for the UI
    Profiles.lua        a profile as one string: export, import
    CVars.lua           CVar guard: keeps pre-Shards values, restores them when a module is off
    Theme.lua           colors, fonts, textures, frame/bar factories
    Look.lua            the skins of the HUD, drawn from Looks/<Name>.lua (docs/LOOKS.md)
    Fade.lua            one idle behaviour (chat, quest list, loot, meter...): opacity, delay, eye button
    Combo.lua           combo point pips (target frame, player frame, nameplates)
    Tips.lua, TipsBlizzard.lua   the only code that shows, times or fades a tooltip; Blizzard's tooltips through it
    Hint.lua, Kit.lua   small hint tooltip; widget kit (buttons, menus, dropdowns, windows)
    Skin.lua            Blizzard-window skin API + registry (skins are registered by modules)
    Role.lua            what you play (tank, healer, damage), one answer for every module
    Gear.lua            upgrade verdict engine (no UI)
    Inventory.lua       bag / bank / mail / auction data for every character (no UI)
    ItemTile.lua        item tile + item tooltip data (used by bags, loot, links)
    Tooltip.lua         the Shards tooltip panel (auras, action buttons, items, reminders)
    Modules.lua         module registry and lifecycle, reload tracking, preview mode
    Context.lua         solo / party / raid, and where: world, dungeon, raid, battleground
    Movers.lua          mover registry, saved positions, smart anchors
    Windows.lua         the window row (docs/WINDOWS.md); closing every open window
    Cover.lua           our window over Blizzard's, with a switch between the two
    EditMode.lua        layout editor: grid, snapping, guides, save/cancel/undo (Desktop)
    Gamepad.lua         short names of the pad's buttons, is Blizzard's gamepad UI live (the rest: Shards_Gamepad)
    Screen.lua          play in a window the size of a handheld's screen
    Popup.lua           questions: Blizzard's dialog, or with a pad a window of ours
    Reset.lua           reset a profile or a character, delete everything
    Commands.lua        /shards
    Bootstrap.lua       startup wiring, UI scale linked to the game (ns.Scale)
  Config/
    Widgets.lua         controls: switch, segments, range, chips, input, badge
    Words.lua           shorter words for rows shown away from their own page
    Page.lua            renders a settings schema into rows
    Config.lua          the settings window: Home, General, module pages, Profiles, Advanced, search
    Setup*.lua, Tour.lua, PanelPreview.lua, LookPreview.lua   the first run (docs/ONBOARDING.md)
  Media/                textures and fonts shipped with the addon

Shards_<Pack>/          load-on-demand packs (## Dependencies: Shards, ## LoadOnDemand: 1)
  Shards_Frames         Unit Frames, Group Frames, Click Casting, Cast Bars, Breath Bar, Auras (+ BarFX)
  Shards_ActionBars     Action Bars, and the button both kinds of bars are made of
  Shards_Nameplates     Nameplates
  Shards_Combat         Combat Text, Damage Meter, Buff Reminders
  Shards_Items          Bags, Vendor, Loot, Merchant, Mailbox, Fishing
  Shards_Interface      Top Strip, Minimap, Tooltips, Item Tooltips, Group Mode, Graphics Tweaks, Blizzard Windows (skins),
                        Character, Inspect, Spellbook, Professions, Trainer
  Shards_Social         Chat (+ link window, on-screen keyboard), Chat Bubbles, Emotes
  Shards_Quests         Quest Windows, Quest Tracker, World Map
  Shards_Hunter         Hawk Tracker (hunters only)
    <Module>.lua        the base: Desktop, complete on its own
  Shards_Gamepad        everything with a gamepad; loaded only while the game's Gamepad UI is on, after the other packs
    Core/*.lua          windows with a pad (what is where: top of Bridge.lua), questions, /shards pad
    Config/             the settings with a pad (one short window), the pad's steps of the first run
    Bars/               Gamepad Bars (with rings), Gamepad Hints
    Modules/<Module>Pad.lua   what a gamepad adds to a module or takes away (docs/REFACTOR.md)
```

Core files start with `local addonName, ns = ...`; pack files start with
`local ns = Shards` (a pack is its own addon, so it reaches the core through
the `Shards` global). Category (where a module shows in the settings window)
and pack (which addon holds its code) are independent: Item Tooltips is listed
under Items but lives in the Interface pack.

## Startup sequence

1. Core files load in TOC order. Nothing touches Blizzard's UI.
2. `ADDON_LOADED` (ours, on a frame of its own because loading packs fires
   ADDON_LOADED again):
   1. `Input:Resolve()` — gamepad or not, and the screen size. With Shards_Gamepad missing or
      off in the AddOns list: Desktop, and a line in the chat says why (`Input.missing`).
   2. `Packs:LoadEnabled()` — for every pack with a module switched on in the
      active profile (and the right class), `C_AddOns.LoadAddOn`. Pack files run
      now; modules register with `ns:NewModule`. Status per pack: loaded, off,
      class, disabled (AddOns list), missing, failed.
   3. With a gamepad `Input:LoadPad()` — the pack Shards_Gamepad (its files change the modules
      that are there), then `ns.Pad:Adapt()`, the core's own steps.
   4. `Database:Init()` — defaults from every registered module are merged in.
   5. `module:OnInitialize()` for every registered module.
3. `PLAYER_LOGIN` → UI scale → `CVars:RestoreDisabled()` (game settings changed
   by modules that are now off go back) → `module:OnEnable()` for enabled modules
   (catalogue order) → movers restored.
4. `PLAYER_LOGOUT` → defaults stripped from SavedVariables. Settings of modules
   whose pack wasn't loaded are kept as they are.

## Modules

```lua
local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
local M = ns:NewModule("CastBars", {  -- label, summary, order: Core/Catalogue.lua
  settings = {
    { section = "Player", toggle = "player.enabled" },
    { key = "player.icon", type = "toggle", label = "Spell icon", default = true },
    { key = "hideBlizzard", type = "toggle", label = "Hide Blizzard's cast bars", default = true,
      desc = "Turning it back on needs a reload.", reload = true },
  },
  presets = { desktop = { player = { width = 260 } }, handheld = { player = { width = 300 } } },
})

function M:OnInitialize() end              -- always runs (pack loaded), db ready
function M:OnEnable() end                  -- only when enabled: the only place that touches Blizzard
function M:OnSettingChanged(key, value) end -- a live setting changed on the settings page
```

- `self.db` is the module's slice of the active profile (`profile.modules[Name]`).
- Turning a module on or off saves the switch and needs a reload (the pack loads
  at startup, and replacing Blizzard frames can't be undone live). The settings
  window shows a banner while anything waits for a reload (`ns.Reload`).
- A module's settings page is its schema (`Core/Settings.lua` documents every
  field). It is shown only while the module runs; otherwise the window shows an
  overview card (what it does, what the game uses instead, Turn on).
- `self:SetCVar(name, value)` changes a game setting through the guard.
- Another module may be off or in an unloaded pack: `ns:IsModuleActive(id)`,
  `ns.Database:ModuleSetting(id, key, default)`; `ns:GetModule(id)` may be nil.
- All lifecycle calls go through `ns:SafeCall`, which logs errors to
  `ShardsDB.global.errors` instead of throwing.

## Database & profiles

```
ShardsDB = {
  global      = { errors = {...}, debug = false, editMode = {...}, inventory = {...},
                  cvarBackup = { [cvar] = { value = <before Shards>, owner = "<Module>" } },
                  cvarKept = { [cvar] = { value, owner, ours = {...}, used } },  -- graphics, Core/CVars.lua "Kept settings"
                  chatGroupBackup = { ["<frame>:<group>"] = "<Module>" } },
  profileKeys = { ["Name - Realm"] = "Default" },
  profiles    = { Default = { general = {...}, theme = {...}, positions = {...}, modules = {...} } },
}
ShardsCharDB = { MissingBuffs = {...} }   -- per-character settings (schema rows with scope = "char")
```

- Defaults are deep-merged into the active profile on load and stripped on logout.
- `ns.db.profile` always points at the active profile; switching profiles fires
  the `PROFILE_CHANGED` callback and requests a reload.
- A new character plays on Default until the onboarding has asked: share a profile, copy one or start fresh (docs/ONBOARDING.md).
- Sharing (`Core/Profiles.lua`): `"!SHARDS<format>!" .. checksum .. base64(serialized)`. Only values
  that differ from the defaults, without session state (chat history, pinned quests...). Importing
  never runs code; a newer format is refused ("update Shards"); keys this
  version doesn't know are ignored.

**Layouts** (docs/MODES.md): `ns.Input:Layout()` is `desktop` or `handheld`. A module passes
`presets = { desktop = {...}, handheld = {...} }` to `ns:NewModule`; the layout's values lie over the module's
defaults, so anything the user changes is an override that survives. Code-only layout data (unit frame sizes, default
mover points) is keyed by `ns.Input:Layout()`. `Database:ResetLayout()` wipes saved positions and every
preset-controlled setting, then reloads.

## Callbacks (addon-internal messages)

`ns:RegisterCallback(name, owner, fn)` / `ns:FireCallback(name, ...)`.
Current messages: `FADE_CHANGED`, `GAMEPAD_CHANGED`, `GROUP_CONTEXT_CHANGED`, `MODULE_TOGGLED`, `MOVERS_TOGGLED`, `PREVIEW_CHANGED`,
`PROFILE_CHANGED`, `PROFILES_CHANGED`, `RELOAD_PENDING`, `ROLE_CHANGED`, `SETTING_CHANGED`, `UNIT_FRAME_ADDED`. A theme change: `Theme:OnChange(fn)`.

**Preview mode:** `ns:SetPreview(true|false)` (`/shards preview`, Edit Mode, config pages)
fires `PREVIEW_CHANGED`; modules show sample data. It is switched off when combat starts.

## Movers

`ns.Movers:Register(frame, key, label, defaultPoint)` creates a mover box the
frame is anchored to. Positions live in `profile.positions[key] = { point, relPoint, x, y }`;
when saved from Edit Mode the anchor is chosen from the screen third the frame
sits in (e.g. `BOTTOM`, `TOPRIGHT`), so layouts survive resolution/scale changes.

**Edit Mode** (`Core/EditMode.lua`, `/shards move` or General > Edit layout):
hides our config window, dims the screen, draws a grid centered on the screen
and shows a toolbar. Dragging is done by hand (not `StartMoving`) so frames can
snap live: screen center/edges first, then other movers (edges and centers),
then grid lines, within 6px; Shift disables snapping. Positions are snapshotted
on enter: Save keeps, Cancel/Esc restores; Undo and Reset work per change.
Entering combat saves and exits. `MOVERS_TOGGLED` fires on enter/exit (cast
bars use it to show previews).

The toolbar sits between the Top Strip's menu row and the Buff Reminders strip by default;
dragged elsewhere it stays there (`global.editMode.toolbarPos`). **Clicking a frame** opens its
settings under the toolbar: every schema row or section tagged `layout = "<moverKey>"` (or a
prefix such as `"unit:"`) from every running module, after `module:OnLayoutSelect(moverKey)` picks
the frame (one unit, one bar). Frames show sample data in Edit Mode, so changes are seen at once.
Those rows are left off the module's settings page (which links to Edit Mode instead); a part's
on/off switch (section `toggle`) stays on the page. Panel changes save as they are made: Cancel
only puts positions back. `ns.EditMode:Enter(module, tag)` opens with that frame selected.

## Gamepad

WoW's native gamepad mode (`GamePadEnable` CVar) handles movement, targeting
and bindings. Shards adds:

- `ns.Gamepad:IsEnabled()` and a `GAMEPAD_CHANGED` callback for layout tweaks.
- **Focus navigation** for windows: `ns.Pad:Attach(frame, spec)` from the module's pad file
  (`Shards_Gamepad/Core/Window.lua`, docs/REFACTOR.md).
- Keybind text abbreviation for pad buttons (`ns.Gamepad:FormatBinding`).
- `IsBlizzardPadUI()` (Blizzard's console UI is on), `GlyphAtlas(key)` (button art for the active
  controller), `/shards pad [watch]` probe. What the client has: `docs/GAMEPAD.md`.

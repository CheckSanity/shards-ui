# Modules, packs and settings

What a module may rely on and what it must not touch. Lifecycle and startup: `ARCHITECTURE.md`.

**The rule:** with every pack off, the game looks and behaves like stock Blizzard UI, plus a "Shards" way in and `/shards`.

## Packs

A pack is a load-on-demand addon beside `Shards/` (`## Dependencies: Shards`, `## LoadOnDemand: 1`, `## X-Shards-Pack`). The
core loads it only when a module in it is on, and a class pack only for its class; otherwise none of its code runs. A player
may also untick a pack in Blizzard's AddOns list; its modules then say so. Nine packs instead of an addon per module: they
group what shares code or sits together on the screen. The tenth, `Shards_Gamepad`, is loaded by the input and not by a module:
last, and only while the game's Gamepad UI is on (REFACTOR.md 4). `uses` in the catalogue: another pack a module's code needs.

`Shards/Core/Catalogue.lua` lists every module (label, summary, category, pack, what it replaces, class), so the settings
window can show modules whose pack isn't loaded. Category (where it shows) and pack (where its code is) are independent.

A module that is off is an overview card: what it does, what the game uses instead, the switch. None of its settings run.

## Settings schema

One table gives defaults, the page, search and reset. Every field is documented at the top of `Shards/Core/Settings.lua`.

```lua
settings = {
  { section = "Layout" },
  { key = "columns", type = "range", min = 6, max = 20, step = 1, default = 10, label = "Columns", desc = "Item slots per row." },
  { key = "replaceBlizzard", type = "toggle", default = true, reload = true, label = "...", desc = "..." },
}
```

- Every row has a label and a plain-English description.
- Size and look of a frame: `layout = "<moverKey>"`, edited on the frame in Edit Mode.
- With a pad: `pad = "own" | "shared" | "follow"` (MODES.md "What is saved"); no tag, not shown.

## Game settings (CVars)

`module:SetCVar(name, value)` keeps the value from before Shards the first time (`ShardsDB.global.cvarBackup`) and puts it back
at login when the module is off. The same for chat message groups and colours. Advanced lists them with Restore.

**Kept settings** (`ns.CVars:Keep` / `Write` / `PutBack`, used by Graphics Tweaks) are stricter, for what a player tuned by hand:
nothing is written until their value is in the saved file, it goes back at every logout and reload, and what they change in the
game's options meanwhile stays. Why and how: `Shards/Core/CVars.lua` "Kept settings".

An experimental module says `experimental = true, default = false` in the catalogue (a badge in the settings) and is left out of the
onboarding.

## Rules between modules

| What | Who owns it |
|---|---|
| Blizzard's menu row, XP / reputation bar | hidden only when **Top Strip** is on; the bag bar only when **Bags** is on |
| `BuffFrame` | **Auras**; your debuffs are a frame of their own, `DebuffFrame`: Unit Frames |
| Mail icon | Minimap; Top Strip when Minimap is off |
| Zone name | Top Strip; Minimap when Top Strip is off or doesn't show it |
| Spots next to another module's frame | anchored to its mover when it exists, else a spot of its own |
| Blizzard's quest tracker look | Blizzard Windows, unless Quest Tracker hides it |
| Tooltip panel, item data, gear verdict, role, context | the core: no module reads another one for these |

Another module may be off or in an unloaded pack: `ns:IsModuleActive(id)`, `ns.Database:ModuleSetting(id, key, default)`;
`ns:GetModule(id)` can be nil. Never write another module's saved settings: give it a temporary override it reads (Group Mode).

**UI scale:** another scale breaks lines elsewhere. What is laid out by `GetStringHeight` and can be open while the scale changes lays itself out again on
the callback `SCALE_CHANGED` (`Scale:Announce` in `Core/Bootstrap.lua`); settings pages do it by themselves.

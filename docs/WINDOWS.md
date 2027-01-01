# Windows: what opens where

How Shards places the windows you open and close. One rule set for every
window, so any combination behaves the same way. Code: `Shards/Core/Windows.lua`
(the row), `Shards_Interface/Strip/OneWindow.lua` (one menu window at a time).

## Kinds of window

| Kind | Windows | How many at once |
|---|---|---|
| **Menu** (yours, opened from the top menu, a key or a link) | Character, Spellbook, Talents, Professions, Legacy / Achievements, Friends, Guild, Group finder, PvP, Collections, Journal | One. Opening another closes it (Top strip setting "One window at a time"). |
| **NPC** (opened by talking to someone or using something in the world) | Vendor, Trainer, Mailbox, Bank, NPC dialogue (gossip), Quest window, Books and letters; Inspect (another player) | One. The game's own panel manager does this: each one replaces the last. |
| **Bags** | Bags | Own spot, bottom right. Not in the row. |
| **Left alone** | World map and quest log, game menu, Blizzard settings, Shards settings, shop, Help, loot window, Auction House | Blizzard's (or their own) placement. |

So at most two windows are in the row: one NPC window and one menu window.

## The row

Windows in the row sit side by side along the top of the screen, left to right,
starting at the row's start (desktop 40, -100; handheld 12, -48). They can't be
dragged and keep no saved spot. The gap between them is 12 px.

1. **First window**: opens at the start of the row.
2. **A window of the other kind**: opens to the right of the one already there.
3. **A window of the same kind**: takes the place of the one it replaces. Nothing
   else moves (no blink).
4. **A window closes**: its place is kept for a moment (0.25 s). A window of the
   same kind opening in that moment takes it (dialogue to vendor, quest to
   quest). After that the windows to its right slide left to close the gap.
5. **Doesn't fit**: a window that would go past the right edge of the screen
   stops at the edge, over part of its neighbour. The row never moves because
   of the bags.
6. **Width changes** (spellbook width, a tab that resizes): the row re-lines on the
   next frame, never from inside the window's own resize. A window growing taller
   (dialogue fitting its text) moves nothing. A slot is only re-anchored when its
   place changes: re-anchoring it while the window lays out left the window's pages
   without a size (empty dialogue, empty Character tab).
7. **Combat**: windows open, close and replace as usual, but if a window in the
   row is a protected frame, the row only moves once combat ends. "One window at
   a time" doesn't close anything in combat either, so two menu windows can share
   the row then: the second one opens to the right. With a gamepad every open
   window closes when a fight starts (`Shards_Gamepad/Core/Combat.lua`).
8. **Escape**: closes them all (Blizzard's).
9. **A spell waiting for its target** (an enchant made in Professions opens
   Character to pick the item): "One window at a time" closes nothing, since
   closing Professions would cancel the enchant. Character opens to its right.
10. **Hidden and shown in the same frame** is not an opening: Blizzard does it to the
   spellbook to minimize it when another panel opens. It closes nothing.

## Ours or Blizzard's

Professions, Spellbook, Trainer, Character and Inspect have an icon beside the close button that switches to Blizzard's own
window and back (`Shards/Core/Cover.lua`), for addons that build on Blizzard's. With a gamepad: a click of the left stick
(`Shards_Gamepad/Core/Switch.lua`). Blizzard's window is left
as it is under ours, so it can be shown at once; the choice lasts until the window closes. In a fight the switch waits for its
end. Windows we restyle in place (vendor, mailbox, quests, map, talents, Legacy) can't be switched: their hooks stay until a
reload. The spellbook keeps our title row, which it shares with the talents. Once a pet was trained, the trainer has no
switch until a reload: Blizzard's rows and Train button are dressed as ours for it.

## Scenarios

| You do | Row afterwards |
|---|---|
| Open the spellbook | [Spellbook] |
| Spellbook open, open Professions | [Professions], in the spellbook's place. The spellbook closes. |
| Talk to a vendor | [Vendor] |
| Vendor open, open Professions | [Vendor] [Professions] |
| Vendor + Professions, open Character | [Vendor] [Character]. Professions closes. |
| Vendor + Professions, walk away (vendor closes) | [Professions] slides to the start |
| Professions open, talk to a trainer | [Professions] [Trainer] |
| Trainer + Professions, talk to the vendor next to them | [Vendor] in the trainer's place, [Professions] stays |
| NPC dialogue, pick "Let me browse your goods" | [Vendor] in the dialogue's place |
| Vendor open, open the bags | [Vendor] in the row; bags at their own spot |
| Inspect a player, open Character | [Inspect] [Character], side by side where the screen is wide enough (rule 5) |
| Mailbox, read a letter as a book | [Book] in the mailbox's place (the game closes the mailbox) |
| Professions open, Create an enchant | [Professions] [Character], slots it fits lit |
| In combat: Character open, open Spellbook | [Character] [Spellbook] (nothing closes in combat) |
| Open Friends at the vendor | [Vendor] [Friends] (with "Blizzard's windows in the row" on) |

## What Blizzard's panel manager does

The game's panel manager (left / center / right slots) still decides which
windows stay open. Every NPC window is "left, not pushable": they replace each
other. Menu windows are "pushable": they sit beside an NPC window. Shards only
changes where they sit (each window hangs from its row slot, whatever the panel
manager anchors). The spellbook keeps Blizzard's own panel attributes
("centerOrLeft", minimized beside other panels): never `SetUIPanelAttribute`
from addon code. `HideUIPanel` reads the "area" attribute, so a value an addon
wrote taints every close, and the spellbook's OnHide then hides action-bar
grids tainted (ADDON_ACTION_BLOCKED on every bar in combat).

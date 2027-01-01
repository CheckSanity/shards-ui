# Shards UI — what is left

Only open work. What is built is in the code, `git log` and the other documents; delete a line here when it is done.
How things fit together: `ARCHITECTURE.md`. Primary client: `_forever_` (interface 16001). Desktop first, then the gamepad.

## 1. Known bugs

- **Blizzard Edit Mode, Handheld only.** Desktop is fine since `ns:Park` hides Blizzard's frames in a secure snippet (confirmed 2026-12-27).
  On Handheld the parked cast bar of the focus frame gave an error, now `ns:MutePart`: opened there without an error = delete this.
  Never override Edit Mode's methods: tried, it only moved the block to the party frames in combat. If `TargetUnit()` is blocked again:
  `/console taintLog 2`, open Blizzard's Edit Mode, copy `Logs/taint.log` before a reload, find the first tainted read.
- **`SetPreferredGamepadInteractTarget()` / `InteractUnit()` forbidden.** Seen with the professions window, which opened another
  profession from our code; now a secure button does (GAMEPAD.md "Taint", from Blizzard's source, not proven by a log). Switched
  professions on the pad, then talked to an NPC without the error = delete this. Else `/shards pad` right after it.

## 2. Next

**Core**
- Top Strip: build the secure menu row after the fight when the reload was in one
- Laptop sizes of its own, if Monitor at 80% isn't enough
- Colour and font picker controls; more themes (one table of roles + an entry in `Theme.list`; no blue or purple)
- Names for the pad's buttons per controller (PlayStation, `labelStyle`) where Blizzard's glyphs aren't used

**Frames**
- Focus target; other class resources; portraits (off by default)
- Group frames: compact when idle, group tools button, raid pets, raid debuff priorities
- Click casting: two modifiers at once, macros, a way with the pad
- Cast bars: hide Blizzard's per bar, time format
- Auras: debuffs in a row of their own, filters and highlights

**Action bars**
- Drawers: choose the icon, fill by themselves (food, professions, travel), stand anywhere
- Dots on what differs from "All bars", with a reset; pulsing autocast edge
- Gamepad: what is open in the bar editor (GAMEPAD_BINDING.md 4), possess bar, cast and proc glow

**Combat**
- Nameplates: out of range 45%, pet's debuffs, totem icon, crowd control, quest mobs, low-health tint, a
  clearer soft target with the pad
- Meter: spell breakdown, deaths, past fights; end-of-fight line, report to chat, second window
- Buff Reminders: per-check "only in a group / instance", group view, elixirs and flasks, spec from talents
- Cooldown tracker: a list of your spells, charges, low-health and interrupt notices
- Hawks anchored to the pet frame

**Items**
- Bags: tags, category rules, a whole category to the bank, one grid / by bag, own sort, a hint when a bag is an upgrade, red tint on
  what you can't use, the account bank away from the bank
- Loot: "make room" when the bags are full, items to ignore
- Comparison: hand-edited weights, on-use trinkets, hit cap, "Pass" when a group member needs it

**Windows, chat, quests**
- Skins: guild, group finder, auction house
- Spellbook: cooldowns on rows, trainer cost of spells to come
- Quests: skip daily / low-level / shared ones when accepting, pick the reward that sells best; key binding for the quest item;
  distance from Questie's objective positions; list opacity in a fight
- World map: the quest log alone on L, zone levels in the path, a Wowhead link
- Chat: whisper threads, folded system lines, gold-seller filter, Trade tab, own tabs and highlight colours; with the pad: quick
  phrases, links and names
- Emotes: choose and reorder, own lines. Tooltips: a player's item level
- Minimap zoom with the pad

## 3. Later: retail (Midnight, 120100)

The same engine, so most of the work is content: talents, currencies, class resources, auction house. Audit each module, then
add the interface number to every `.toc`.

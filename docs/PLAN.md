# Shards UI — what is left

Only open work. What is built is in the code, `git log` and the other documents; delete a line here when it is done.
How things fit together: `ARCHITECTURE.md`. Primary client: `_forever_` (interface 16001). Desktop first, then the gamepad.

## 1. Known bugs

- **Blizzard Edit Mode: `TargetUnit()` / `FocusUnit()` blocked** (`ADDON_ACTION_FORBIDDEN`). `EditModeFrameSetup` is already
  tainted before `RefreshTargetAndFocus`; the blocked call aborts it, so nothing after it runs. Likely cause, from Blizzard's
  source: our `Hide` / `SetParent` on the breath bar, cast bar and unit frames wrote the managed-frame lists its bars read. Since
  2026-12-27 `ns:Park` does it in a secure snippet; not seen in game yet. Open Blizzard's Edit Mode: no error = delete this.
  Never override Edit Mode's methods: tried, it only moved the block to the party frames in combat. If it is still there:
  `/console taintLog 2`, open Blizzard's Edit Mode, copy `Logs/taint.log` before a reload, find the first tainted read.
- **`SetPreferredGamepadInteractTarget()` forbidden** "because of Shards", last seen 2026-12-23. Next time: `/shards pad` right
  after it, and what was open just before (GAMEPAD.md "Taint").

## 2. Check in game before the release

Nothing in this list has been confirmed in play. Each item: do it, `/shards errors`, delete the line.

**Everywhere**
- [ ] Every pack loads, every settings page renders; each module off leaves stock Blizzard UI
- [ ] A fresh character: onboarding on Desktop and with a pad; reset a profile, a character, everything (ONBOARDING.md)
- [ ] Each window on Desktop as before the split into base and `<Module>Pad.lua`

**Nameplates and the setup's end**
- [ ] After a reload: names over friendly players and no plates, Shards' plates over enemies; a friend's name is gone with "Nothing", Blizzard's plate with "Game's plates"
- [ ] V, Shift+V and the game's nameplate options change the rows in the open settings and the setup, and the other way round; Nameplates off puts all of it back
- [ ] Setup: the last step reloads (mouse and pad); "Arrange frames" reloads and opens Edit Mode

**The fixes of 2026-12-24**
- [ ] Pad: Screen size > OK with A reloads; the "Gamepad UI is now on" question and Reset profile too; B and Cancel don't; with the mouse as well
- [ ] Pad: switching a profile or "Reload UI" (Y in the settings): reloads, or asks once more and then reloads
- [ ] Loot feed, open: the money never runs into the filter buttons (Handheld, Desktop)
- [ ] Pad: `/shots go` starts with the chat and its keyboard, closed again before the next scene, with no "blocked" question to the end; a fight still closes the chat
- [ ] Pad: `/shots <scene>` typed in the chat asks for B, then sets the scene
- [ ] Desktop: chat and loot feed stop short of the player and pet frames; again after a UI scale change and Edit Mode
- [ ] Handheld: the wider chat stays clear of the gamepad bars (16:10 and 16:9)
- [ ] With MultiLanguage in the game's language: one tooltip over a creature; in another language its box is still there
- [ ] Desktop: the emote button stays beside the bars after a UI scale change, a bar's Size and each layout; the same after a few /reloads

**The changes of 2026-12-27**
- [ ] Blizzard's Edit Mode opens and closes without "blocked", mouse and pad; every Blizzard frame Shards replaces is still gone (unit, party, raid, cast bar, breath bar, buffs, quest tracker), also after a /reload in a fight
- [ ] Pad: a poison, a potion and a spell go on the bar from the bags and the spellbook; the window goes faint, its tooltip too, and is back after placing, Cancel and a fight starting
- [ ] Pad: "Edit action bar" from both; the character stands still while the editor is up
- [ ] Pad: A accepts, continues and completes; with a choice the first A picks, the second completes, a double press doesn't; the hint says which
- [ ] Pad: the bigger glyphs fit: hint bars, LB / RB beside tabs (map, spellbook, trainer, Legacy), item cards, control hints, the chat keyboard
- [ ] Handheld: target of target is under the target's cast bar, clear of the party row and the gamepad bars; "Health numbers" changes your frame and the target at once
- [ ] Pad: bags and character open, switch with LT / RT: the one in focus is on top each time; popups and menus stay above
- [ ] Handheld: character opens narrow, X opens the stats, X again the next tab, B closes the stats, then the window; the bags beside it fit
- [ ] Handheld: bags in one column, at most three quarters of the screen high, scroll with D-pad and right stick; Desktop's bags as before
- [ ] Pad: poison, stone, kit, enchant (also with the "replace" question): bags and character close and the cast bar is seen; the professions window stays
- [ ] Pad, no window open: focus button = loot feed, quest list, game; empty ones are skipped; B leaves; a fight, the map or the bags opening end it; with a window open the button does what it did
- [ ] Pad: the feed folds back as it was; a folded quest list unfolds and folds again; A map, X direction, Y menu with stop tracking and abandon
- [ ] Item card: ring, trinket, one-hander with one and two weapons, two-hander, shield while holding a two-hander, empty slot, an item you can't wear, a "Use:" trinket; the same by a clicked link; long stat lists wrap well

**The API clean-up of 2026-12-24**
- [ ] Buff Reminders: pet happiness, weapon enchants (poison, stone, imbue), tracking, known spells
- [ ] Buff row: weapon enchants with their time and charges
- [ ] Quest list: a timed quest shows its countdown, a failed one says so; Abandon from the list and the map panel
- [ ] Quest list: "Hide Questie's tracker" after /reload, also one in a fight; the row is gone without Questie
- [ ] Profession rank: object card on a herb or vein, trainer's footer
- [ ] Zone colour (sanctuary, contested) on the minimap and Top Strip; tooltips hidden in cities
- [ ] Top Strip: "Talent points" when there are some to spend
- [ ] Chat: the channel pill follows `/g`, `/p`, a reply; Shift-click links from bags, spellbook, quests, the item window
- [ ] Action bars: count, charges, range, usable and active state, cooldowns, macro names; the same on the gamepad bars
- [ ] Character: reputation (watch, at war, inactive, fold), skills (fold, unlearn: cancel it), pet page
- [ ] Bank: tabs, buying one, account bank; bags: swapping a bag for a bigger one, keyring
- [ ] Merchant list; master loot: the give menu for the master looter only
- [ ] Hawk Tracker: a tile per cast, its time from the spell's text
- [ ] Combat Text: damage taken, healing, avoided hits

**On the screen**
- [ ] Faded opacity, "Fade after", the eye buttons (chat, quest list, loot, meter), hover darkness
- [ ] Cast bars: bandage, food and drink; breath and fatigue bars
- [ ] Damage meter: per-second numbers in combat, data keeps coming with Blizzard's windows hidden
- [ ] Buff Reminders: every class catalogue, poison macro, pet summon, freeze in combat
- [ ] Tooltips: no blink or second fade-in between units, objects and buttons; object card on a herb, vein, locked chest
- [ ] Chat: timestamps not doubled, whisper sound, join / leave sounds, bubbles follow the right speaker

**In a group**
- [ ] Party tiles: sorted by role, a member joining in a fight, leader and mark, ready check, range, threat ring
- [ ] Raid: filled by group, roster changes in a fight, 20 to 40 switch, Blizzard's frames stay hidden
- [ ] Click casting: the clicked unit, fixed ranks, wheel with modifiers, all of it in a fight
- [ ] Your short buffs in a fight: a long one may stand among them (the game's row can't filter by length)
- [ ] Group Mode: tab on join and leave, tracker fold and enemy plates in an instance
- [ ] Loot: roll cards, winner, fast loot, bind question, full bags; after rolls `/shards mouse` finds no GroupLootContainer

**Windows**
- [ ] The window row's scenarios (WINDOWS.md), one menu window at a time, no "action blocked" in a fight
- [ ] Spellbook: cast, drag, Update bars, Pet tab, first open in a fight, no flicker on ruRU
- [ ] Professions: open from the spellbook and the rail, create, enchant an item, the queue, Buy missing
- [ ] Character: equip from the swap list, sets, titles; a poison, stone, kit or enchant lights the slots it fits
- [ ] Trainer: Train all with too little gold, reagents, pet training
- [ ] Quests: detail, progress, reward, greeting, gossip; MultiLanguage's panel
- [ ] World map: window rows, page from a pin, full screen, no taint in a fight
- [ ] Mailbox: send page, letter, Take all; popups; books; alerts; world refresh bar; Legacy; talents

**Gamepad**
- [ ] Every window in PAD_FLOW.md 3: D-pad to each edge, A / X / Y / B, LB / RB, LT / RT to another window and back
- [ ] Chat with the on-screen keyboard, touch, links, a fight while writing
- [ ] Gamepad bars, rings (also in a fight), control hints, the bar editor (GAMEPAD_BINDING.md)
- [ ] After each: `/shards pad` clean, LB / RB targeting still works
- [ ] Handheld: `/shards screen deck`, nothing overlaps, text readable, UI scale back afterwards; every window fits 1280×800

## 3. Next

**Core**
- Top Strip: build the secure menu row after the fight when the reload was in one
- Laptop sizes of its own, if Monitor at 80% isn't enough
- Colour and font picker controls; more themes (one table of roles + an entry in `Theme.list`; no blue or purple)
- Names for the pad's buttons per controller (PlayStation, `labelStyle`) where Blizzard's glyphs aren't used

**Frames**
- Focus target; resting mark on the player frame; other class resources; size per unit; portraits (off by default)
- Group frames: compact when idle, group tools button, raid pets, raid debuff priorities
- Click casting: two modifiers at once, macros, a way with the pad
- Cast bars: hide Blizzard's per bar, time format
- Auras: weapon enchants first, debuffs in a row of their own, filters and highlights

**Action bars**
- Drawers: choose the icon, fill by themselves (food, professions, travel), stand anywhere
- Dots on what differs from "All bars", with a reset; pulsing autocast edge
- Gamepad: bar editor phases B to D (GAMEPAD_BINDING.md), possess bar, cast and proc glow

**Combat**
- Nameplates: out of range 45%, pet's debuffs, totem icon, crowd control, buffs you can remove, quest mobs, low-health tint, a
  clearer soft target with the pad
- Meter: spell breakdown, deaths, past fights; end-of-fight line, report to chat, second window
- Buff Reminders: per-check "only in a group / instance", group view, consumables, spec from talents
- Cooldown tracker: a list of your spells, charges, low-health and interrupt notices
- Hawks anchored to the pet frame

**Items**
- Bags: tags, category rules, a whole category to the bank, one grid / by bag, own sort, bag and gear upgrade hints, red tint on
  what you can't use, the account bank away from the bank
- Loot: "make room" when the bags are full, items to ignore
- Comparison: hand-edited weights, on-use trinkets, hit cap, "Pass" when a group member needs it

**Windows, chat, quests**
- Skins: friends and guild, group finder, auction house
- Spellbook: cooldowns on rows, trainer cost of spells to come
- Quests: skip daily / low-level / shared ones when accepting, pick the reward that sells best; key binding for the quest item;
  distance from Questie's objective positions; list opacity in a fight
- World map: the quest log alone on L, zone levels in the path, a Wowhead link
- Chat: whisper threads, folded system lines, gold-seller filter, Trade tab, own tabs and highlight colours; with the pad: quick
  phrases, links and names
- Emotes: choose and reorder, own lines. Tooltips: a group member's zone, a player's item level
- Minimap zoom with the pad

## 4. Later: retail (Midnight, 120100)

The same engine, so most of the work is content: talents, currencies, class resources, auction house. Audit each module, then
add the interface number to every `.toc`.

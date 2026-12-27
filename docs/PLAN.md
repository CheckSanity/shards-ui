# Shards UI — what is left

Only open work. What is built is in the code, `git log` and the other documents; delete a line here when it is done.
How things fit together: `ARCHITECTURE.md`. Primary client: `_forever_` (interface 16001). Desktop first, then the gamepad.

## 1. Known bugs

- **Blizzard Edit Mode, Handheld only.** Desktop is fine since `ns:Park` hides Blizzard's frames in a secure snippet (confirmed 2026-12-27).
  On Handheld the parked cast bar of the focus frame gave an error, now `ns:MutePart`: opened there without an error = delete this.
  Never override Edit Mode's methods: tried, it only moved the block to the party frames in combat. If `TargetUnit()` is blocked again:
  `/console taintLog 2`, open Blizzard's Edit Mode, copy `Logs/taint.log` before a reload, find the first tainted read.
- **`SetPreferredGamepadInteractTarget()` forbidden** "because of Shards", last seen 2026-12-23. Next time: `/shards pad` right
  after it, and what was open just before (GAMEPAD.md "Taint").

## 2. Check in game

Each item: do it, `/shards errors`, delete the line.

### New since 0.2.0: released in 0.2.1 and 0.2.2, not checked yet

**Setup, questions, Edit Mode, Handheld**
- [ ] Pad: Screen size > Monitor: the question has the focus at once, D-pad goes between OK and Cancel, A on OK reloads into Monitor, B and Cancel go back to the settings
- [ ] Pad: the other questions: "Gamepad UI is now on", Reset profile, a new profile's name; with the mouse as well
- [ ] Pad: switching a profile or "Reload UI" (Y in the settings): reloads, or asks once more and then reloads
- [ ] Setup: the cross, Escape and B on the first step ask first, starting on "Keep going" with a pad; a fight, the chat and the last step don't ask; after a fight it is back
- [ ] Setup opened with the character, a vendor, the bags, the map or the settings open: all of them close, without "blocked", mouse and pad; they open again as usual
- [ ] Setup: a step taller than the window scrolls (Done, Where things are), wheel and pad; a short one has no scroll bar
- [ ] Setup, Tooltips step ("Set up again"): three rows, mouse and pad; a pick is the same in the settings; a player in a capital has a tooltip by default
- [ ] Setup: the last step reloads (mouse and pad); "Arrange frames" reloads and opens Edit Mode
- [ ] Handheld: Edit Mode opens without an error, with and without a focus; Blizzard's focus frame has no cast bar of its own, no target of target shows twice
- [ ] Every Blizzard frame Shards replaces is still gone after a /reload in a fight (unit, party, raid, cast bar, breath bar, buffs, quest tracker)
- [ ] Handheld: "Health numbers" on the setup's Screen step changes your frame and the target at once
- [ ] Handheld: the character's stats open and close: the slot's tooltip moves off them
- [ ] Pad, no window open: the focus button stops at the loot feed, an empty one too; the feed folds back as it was; a fight, the map or the bags opening end it

**Nameplates, tooltips, emotes, Questie**
- [ ] Friendly players look the same with the Nameplates pack on and off (names only, and with the health bar), also after many enemy plates came and went, and after a duel
- [ ] Enemy plates: the height over the head is right, a click on the bar or the name targets, in a fight too; the gap between stacked plates is fine at the game's plate size
- [ ] Chat bubbles that linger aren't too high over the name (the plate is as tall as the game makes it)
- [ ] V and the game's enemy nameplate options change the rows in the open settings and the setup, and the other way round; Nameplates off puts all of it back
- [ ] Quest list: "Hide Questie's tracker" after /reload, also one in a fight; the row is gone without Questie
- [ ] With MultiLanguage in the game's language: one tooltip over a creature; in another language its box is still there
- [ ] Desktop: the emote button stays beside the bars after a UI scale change, a bar's Size and each layout; the same after a few /reloads
- [ ] Desktop: chat and loot feed stop short of the player and pet frames; the feed's money never runs into the filter buttons
- [ ] Handheld: the wider chat stays clear of the gamepad bars (16:10 and 16:9)

**Performance**
- [ ] Memory and frame rate over several fights without /reload (Performance window; `/run collectgarbage("collect")` after a fight: back near the start). Same looks: debuffs on nameplates (new mob, target change, pull of many), auras on target and party in and out of a fight, action bar cooldowns / glow / counts / macros, quest distances, arrow, timers and order
- [ ] Top Strip: the Performance button opens and closes its window, its icon is white while on; the cross closes it, also after a drag and after /reload; the window stays after /reload, moves by its title, no hitch in a fight

### Not released yet

- [ ] Graphics Tweaks: before the first try, copy `WTF/Config.wtf`. Turn it on: the picture is the same. Pick a preset: nothing changes until the reload, then it does; the next preset goes on at once; `/shards graphics` shows the preset's values under "now", also after a loading screen
- [ ] Graphics Tweaks: Off, module off and logout each bring back every value (compare `Config.wtf` after closing the game); so does the next login after the game is killed with a preset on
- [ ] Graphics Tweaks: move Ground Clutter in the game's options with a preset on: it stays as you set it, also after /reload. Does any preset value need a restart or a zone change to show, and does a reload hitch?
- [ ] Graphics Tweaks: look at the ambient shadows (the guides' 0.5 / 5000, over the client's own description), Light and Dark; a raid with and without the game's raid graphics; the Experimental badge; the preset with a pad
- [ ] Handheld: the chat's text is inside its panel after login, a /reload, writing a line, and opening and closing the game's Edit Mode
- [ ] Handheld: the game's Edit Mode has no boxes over the chat, bars, damage meter or unit frames, and no focus, boss or loot frame; closed, a focus target shows again; no "blocked", LB / RB targeting works after it
- [ ] Handheld: target of target under the target's left edge, on the right with the party as a row; quest list close under the minimap; loot window's two lines have air
- [ ] Gamepad settings, Nameplates: all sections fit beside LB / RB; each name row and the distance change the world at once and match the game's options; X puts a row back; in a fight they wait for its end
- [ ] Handheld: missing buffs right under the XP bar, "... is off" under the icons, the breath bar clear of both
- [ ] Gamepad: bags and bank: the item tooltip stays beside the window, top level with the item, also after a second on it, for gear with a comparison, and with Item Tooltips off; the letter and vendor windows open; no "blocked" on A / X
- [ ] Desktop: the loot window's rows look as before; the chat sits at its place (it was up to 8 px off to the right)
- [ ] Chat: someone says the same thing twice within a minute: one line with ×2, the earlier one is gone; also in a window with secret messages (after a dungeon), without an error

### Everything else, as you come across it

**Everywhere**
- [ ] Every pack loads, every settings page renders; each module off leaves stock Blizzard UI
- [ ] A fresh character: onboarding on Desktop and with a pad; reset a profile, a character, everything (ONBOARDING.md)
- [ ] Each window on Desktop as before the split into base and `<Module>Pad.lua`

**The API clean-up of 2026-12-24**
- [ ] Buff Reminders: pet happiness, weapon enchants (poison, stone, imbue), tracking, known spells
- [ ] Buff row: weapon enchants with their time and charges
- [ ] Quest list: a timed quest shows its countdown, a failed one says so; Abandon from the list and the map panel
- [ ] Profession rank: object card on a herb or vein, trainer's footer
- [ ] Zone colour (sanctuary, contested) on the minimap and Top Strip; "Other players" off hides their tooltips in cities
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
- [ ] Tooltips: the mouse leaves a unit for empty ground: only the card fades, no white text without a plate after it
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
- [ ] Character: equip from the swap list, sets, titles; a poison, stone, kit or enchant lights the slots it fits; used from the action bar with the window closed it opens (by the game: `M:HookTargetSource`) with no error in `/shards errors`, not while trading, not with the setting off
- [ ] Trainer: Train all with too little gold, reagents, pet training
- [ ] Quests: detail, progress, reward, greeting, gossip; MultiLanguage's panel
- [ ] Forever Rosetta Stone's translation beside a quest, an NPC's dialogue and a book: fonts, long text scrolls, Options, close and its tab, on the left side of the window too, with a gamepad
- [ ] World map: window rows, page from a pin, full screen, no taint in a fight
- [ ] Game menu from the top menu: opens, Log Out and Options work after it
- [ ] Blizzard's lists in our look: map filters (tick several), zones, right-click on a player (submenus, Set Focus), a long scrolling list
- [ ] Mailbox: send page, letter, Take all; popups; books; alerts; world refresh bar; Legacy; talents

**Gamepad**
- [ ] Every window in PAD_FLOW.md 3: D-pad to each edge, A / X / Y / B, LB / RB, LT / RT to another window and back
- [ ] Chat with the on-screen keyboard, touch, links, a fight while writing
- [ ] Chat keyboard: a channel in the top row switches at once and is lit, the focus lands on the letters; "/g " typed lights Guild; "/dance" and "/reload" with "/" are sent without "blocked"; it all fits on Handheld (16:10, 16:9), Laptop and Monitor
- [ ] Gamepad bars, rings (also in a fight), control hints, the bar editor (GAMEPAD_BINDING.md)
- [ ] Pad: `/shots go` starts with the chat and its keyboard, closed again before the next scene, with no "blocked" question to the end; `/shots <scene>` typed in the chat asks for B first
- [ ] After each: `/shards pad` clean, LB / RB targeting still works
- [ ] Handheld: `/shards screen deck`, nothing overlaps, text readable, UI scale back afterwards; every window fits 1280×800

## 3. Next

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
- Skins: friends and guild, group finder, auction house
- Spellbook: cooldowns on rows, trainer cost of spells to come
- Quests: skip daily / low-level / shared ones when accepting, pick the reward that sells best; key binding for the quest item;
  distance from Questie's objective positions; list opacity in a fight
- World map: the quest log alone on L, zone levels in the path, a Wowhead link
- Chat: whisper threads, folded system lines, gold-seller filter, Trade tab, own tabs and highlight colours; with the pad: quick
  phrases, links and names
- Emotes: choose and reorder, own lines. Tooltips: a player's item level
- Minimap zoom with the pad

## 4. Later: retail (Midnight, 120100)

The same engine, so most of the work is content: talents, currencies, class resources, auction house. Audit each module, then
add the interface number to every `.toc`.

# Group frames, click casting and group mode — design

Built (2026-12-11 on); what is left and what to check in game: `PLAN.md`. Phase numbers are kept in section 6: code refers to
them.

Three modules, one goal: join a group and the UI is ready without touching settings.

| Module | Pack | Replaces | What it is |
|---|---|---|---|
| **Group Frames** (`GroupFrames`) | Frames | party frames, raid frames, raid manager panel | party and raid tiles, layouts, presets |
| **Click Casting** (`ClickCasting`) | Frames | — (Blizzard has no click casting on this client) | mouse + wheel + modifier bindings on frames |
| **Group Mode** (`GroupMode`) | Interface | — | what the rest of the UI does when you join a party / raid / instance |

Unit Frames keeps player, target, target of target, focus and pet.

---

## 1. Constraints that shape the design

- **Secret values.** Health, power, range, aura timers come back secret: show them (StatusBar,
  FontString) but no maths. Low-health colouring, "fade full-health members" and deficit sort only
  work when `ns.Compat.IsSecret` says the value is plain; otherwise the feature quietly does nothing.
  Range fade: `UnitInRange` may be secret — use `SetAlphaFromBoolean`-style widget APIs if the client
  has them, else no fade.
- **Auras in combat** are closed to addons, even your own buffs: `GetAuraDataByIndex` throws. Tiles then show the game's
  `AuraContainer` (`CustomAuraContainerTemplate`, `UnitFrame:ShowAuraBox`): we style the icons, the game fills and sorts them.
- **Secure frames.** Roster changes in combat need `SecureGroupHeaderTemplate` (sorting, show/hide,
  new members). Our frames are header children built from a secure template that wraps
  `ns.UnitFrame`. Size / layout changes wait for `ns:RunAfterCombat`.
- **Click casting is secure too.** Bindings are `type`/`spell` attributes on the buttons; wheel
  bindings are override bindings set in a secure `_onenter` / cleared on `_onleave` (restricted
  environment, works in combat). Changing the binding *table* waits for end of combat.
- **No libraries**: header wrapper, click-cast engine, spell picker all live in Core / Frames pack.

---

## 2. Features

### 2.1 Tile (one group member)

| Part | Default | Notes |
|---|---|---|
| Health bar, class tint (×0.55, as unit frames) | on | same `ns.UnitFrame` renderer and BarFX; plain style recommended for raids |
| Class highlight | **name in class colour + 2 px class strip on the left edge** | choice: strip / name only / full tint / none |
| Name | inside the bar, white or class colour, cut to fit | raid tiles: up to 6–8 letters |
| Health text | Missing (`-2.4k`) | Missing / Percent / None (raid default None) |
| Power bar | **mana users only** | All / Mana only / Healers only / None. Thin (3–4 px) |
| Role icon | **tank and healer only**, DPS get nothing; our own plain white shield / plus, never Blizzard's | `UnitGroupRolesAssigned`, fallback raid Main Tank / Main Assist |
| Level | **off** | not useful in a group (was on in the party preset) |
| Incoming heals, absorbs | on | yours bright, others' deep green, overheal cap (existing) |
| Damage taken | on | the lost chunk lingers as a light segment and drains (0.4 s) — "trail" |
| Dispellable debuffs | on | own icon slot (`HARMFUL|RAID` group of the game's aura container), so it works in combat; the green ring only out of combat |
| Debuffs | 3 icons (raid 2) | game's aura container in combat (Phase 0: addons can't read auras in combat); the game decides the order |
| Your HoTs / shields | healers: a row of small icons with timers (`HELPFUL|PLAYER`) | not per-spell corner squares: those can't be drawn in combat |
| Target highlight | white ring (existing) | mouseover: raised fill |
| Aggro | amber `threat` edge glow | `UnitThreatSituation` if available on this client |
| Status | Dead, Ghost, Offline, AFK, resurrecting, summon pending, ready check (✓ / ✗ / ?) | text in the bar or icon centre |
| Leader / assist / master looter | tiny icon top-left | hidden in raids by default |
| Raid mark | small icon top-right | on |
| Range | 60% alpha out of range (UnitInRange is secret: faded through SetAlphaFromBoolean) | existing setting, shared |
| Pets | off | "Group pets" toggle (hunters / warlocks in raid) |

### 2.2 Group behaviour

- Show player in the group: **on** for row and raid, off for the left party column (you have your own frame).
- Sort: by group, by role (tanks → healers → DPS), by class, by name. Party default **role**, raid default **group**.
- Visibility: party frames in party, raid frames in raid; option "Use raid frames for party".
  Solo: hidden (option to show yourself for testing = Preview already does this).
- Fading ("don't take too much room"):
  - **Out of combat opacity** (default 100%, raid preset 60%) — comes back on hover or combat
  - ~~Fade healthy members~~ — dropped: health is secret on this client (Phase 0)
  - **Compact when idle**: power bars and debuffs hidden out of combat
  - Raid: hide empty groups, groups 6–8 off (switch per group for 20-man)
- Blizzard: hide `CompactRaidFrameContainer` and `CompactRaidFrameManager`. A small **group tools**
  button (later phase) gives back ready check, role check, raid marks, convert to raid, everyone assist.

### 2.3 Click casting

**Bindings grid** (settings page, per character because spells are per class):

```
              Left        Right       Middle      Btn4   Btn5   Wheel ↑     Wheel ↓
none          Target      Menu        Dispel      —      —      Renew       —
Shift         Flash Heal  Heal (r3)   —           —      —      PW: Shield  —
Ctrl          Greater H.  —           —           —      —      —           —
Alt           Resurrect   —           —           —      —      —           —
```

- Every cell is a slot: **click it → picker** (searchable list of your helpful spells, grouped by
  school / spellbook tab, plus actions: Target, Menu, Focus, Assist, Macro text, Nothing), or
  **drag a spell from the spellbook / an action button onto it**.
- **Highest rank automatically**: bindings store the spell *name*, so casting always uses the highest
  rank you know; a new rank learned at the trainer needs nothing. Per-slot rank picker ("Max" default,
  or a fixed rank for down-ranking — a real Classic healing technique). When a fixed rank is outranked
  the slot shows a small "new rank" hint, never silently changes it.
- Spell you no longer know → slot greyed with a warning, skipped.
- Conflicts: Left / Right defaults (Target / Menu) stay unless the user replaces them; a "Left click =
  target" safety rule keeps at least one way to target (warning, not a block).
- **Starter sets** per class: "Use suggested bindings" fills the grid for Priest, Druid, Paladin,
  Shaman (and a small set for others: Target / Menu / dispel / buff).
- Where it applies (chips): Group frames ✓, Player / target / focus frames ✓, Blizzard frames ✗.
- Hover tooltip on a tile can show the bindings (option, held key like the aura tooltip details).
- Gamepad (later): a "cursor target + face button" scheme; not in the first pass.

### 2.4 Group mode (the rest of the UI)

One page, rows from other modules, each with "when": Party / Raid / Dungeon / Raid instance / BG.
Each row only shows when that module is on (`ns:IsModuleActive`).

| Row | Default | Owner |
|---|---|---|
| Chat: switch to the Group tab when you join, back to General when you leave | on | Chat |
| Chat: Enter talks to the group (party / raid / instance) on every tab | off | Chat |
| Chat: always shown (not faded) while in a group | on | Chat |
| Unit frames: lift player / target for the party row | automatic with the row layout | Unit Frames |
| Meter: show in groups only, open in instances | on | Meter |
| Quest tracker: collapse in dungeons and raids | on | Quests |
| Action bars: out-of-combat fade off in instances | off | Action Bars |
| Buff reminders: "only in a group" checks become active | — | Missing Buffs |
| Nameplates: enemy plates on in instances | off | Nameplates (CVar via `SetCVar`) |

Built on a core **context service** (`ns.Context`): states `solo / party / raid` × `world / dungeon /
raid instance / battleground`, fired as a callback (`GROUP_CONTEXT_CHANGED`) after `GROUP_ROSTER_UPDATE`
/ `PLAYER_ENTERING_WORLD`, debounced 0.5 s, deferred out of combat when the change moves secure frames.
Core stays neutral: the service only reports, modules act.

---

## 3. Layouts (desktop, 1080p+)

y from the bottom, x from the screen centre (DESIGN.md "Anchoring"). HUD (desktop): action bars up to
~180 px, then the party row's room (192–236), player cast bar at 254, pet 296 / ToT 278, player and
target at 364, focus 464. **One fixed HUD in every scenario** (decided 2026-12-11): the default spots
always leave room for the row, so nothing moves when a group forms, ends or changes layout.

### A. Party · left column (classic) — default for tanks and DPS
- 4 tiles (you not included), 220 × 34 + power 4, gap 6, at `LEFT, CENTER, -660, 120` (today's spot).
- Name inside, missing health right, 3 debuffs to the right of the tile, role icon left of the name.
- Nothing else on screen moves.

### B. Party · row above the action bars — healer / dungeon
- 5 tiles **including you**, sorted tank → healer → DPS, 124 × 34 + power 4, gap 6
  → 644 px wide, centred at `BOTTOM, 0, 192` (just over the class / pet bars). Own Edit Mode spot
  (`group:partyRow`), separate from the column's (`group:party`).
- Compact tile: role icon and the **full name** on the top line (the whole width); health number
  bottom-left; up to 3 debuffs (14 px, no timer numbers) bottom-right inside the bar; HoT icons
  later (Phase 5).
- No HUD movement: the player / target cluster already sits above the row's room (see above).
- Your own Shards player frame stays (option: hide it while the row shows you — off by default).

### C0. Raid · side — default for raids (decided 2026-12-11)
- Groups as rows of five compact tiles, stacked down, top left 60 px in, where the mail and quest
  windows open (`TOPLEFT, TOPLEFT, 60, -130`), away from the centre. 20 players: ~492 × 150;
  40 players: ~412 × 190. Edit Mode spot `group:raidSide`. The bindings panel opens to its right.
- Raid arrangement (any spot), decided 2026-12-11 after "rows / columns" read as meaningless:
  - **Order:** By group (8 headers, each group kept together, tanks then healers inside) / By role
    or By class (one header, `ShardsRaidAllHeader`, everyone sorted, filled into lines)
  - **Groups** (by group): Stacked (each group a row of five, one under another; "Groups per column"
    before a new stack starts to the right, default 8) / Side by side (each group a column of five;
    "Groups per row" before a new row starts below, default 4). "Direction: across / down" with
    "groups per line" was tried and dropped: across with 2+ groups per line read as nonsense.
  - **Fill** (role, class): Rows / Columns, with "Tiles per row or column" (2–20)
- **Spot:** Left middle (default since 2026-12-11, `LEFT, CENTER, -760, 120`) / Top left / Centre
  (each its own Edit Mode mover).
- **Rules** (`Raid.lua`, "Rules"; the settings page greys out what they override and says why):

  | Option | Applies when | At Centre |
  |---|---|---|
  | Spot | always | room = the gap between player and target frames (370 px), grows up |
  | Order | always | — |
  | Groups (Stacked / Side by side) | Order: By group | always Side by side (greyed) |
  | Groups per column | By group + Stacked | not used (greyed) |
  | Groups per row | By group + Side by side, or Centre | capped at what fits the gap (4 at 88 px) |
  | Fill (Rows / Columns) | Order: By role / By class | always Rows (greyed) |
  | Tiles per row or column | Order: By role / By class | capped at what fits the gap |
  | Groups (1–8) | always | — |
  | Close up empty groups | Order: By group | — |

  Left middle and Top left grow down and right, so every combination works there.
- No presets (tried, dropped: a preset hid what it changed). Every option is its own row; one that
  doesn't apply to the current choices stays visible, greyed out, and its description says what it
  needs ("Only with Order: By group"). Same rule on the party side (column / row variants).
- Settings page: Preview (what the card's Preview button shows), Party, Party tile, Raid, Raid tile,
  Blizzard. Party and raid share no setting (raid has its own class colour, role icons, heals).
  The Preview button sits in the page's "Size and look" card, next to Edit layout (every module).

### C. Raid · left grid
- Groups as rows, 5 compact tiles per row. Up to 20 players: 96 × 32 (+3 power); above 20: 80 × 24,
  gap 3, group gap 6. In the party column's spot (`LEFT, CENTER, -600, 120`): party and raid never
  show together. Edit Mode spot `group:raid`.
- Health text None, power Healers only, 2 small debuffs inside, empty groups closed up.

### D. Raid · healer block, centre
- In the middle, between the player and target frames, standing on the player cast bar:
  `BOTTOM, BOTTOM, 0, 280`, groups as columns of five, 4 across: 4 × 88 + 3 × 6 = 370 wide (the
  frames' inner edges are at ±190); 20 players ~370 × 197; 40 players two bands, ~338 × 320 (reaches
  the middle of the screen). The block fits the groups present, so it never floats above the cast bar.
  Edit Mode spot `group:raidHealer`. (First placed bottom-left beside the player frame: it covered
  the chat; bottom-right holds the meter and bags.)

Handheld and small-laptop presets come later (DESIGN.md: desktop first). Every layout is a
`presets = { desktop = ..., handheld = ... }` entry; Edit Mode click on the group opens its layout rows.

---

## 4. Presets ("set up and go")

First time Group Frames turns on (or "Choose a setup" button on its page): **What do you play?**

| Setup | Party | Raid | Power bars | Click casting | Fade |
|---|---|---|---|---|---|
| **Healer** | B row, you included, HoTs on | D healer block | mana only | suggested class set turned on | none |
| **Tank** | A column | C grid | party: mana only, raid: none | off (Target / Menu) | out of combat 70% |
| **Damage** | A column, compact | C grid, small | party: mana only, raid: none | off | out of combat 60% |

Class default: Priest → Healer; Druid / Paladin / Shaman → Healer offered first but asks; Warrior → Tank;
others → Damage. Picking a setup writes the module's settings once (like layout presets); "Reset to
setup" returns to it. Separate from Desktop / Handheld (that one picks sizes).

---

## 5. Settings page (Group Frames)

Schema rows, as every module (`Shards/Core/Settings.lua`):

- **Setup**: Choose a setup (Healer / Tank / Damage) · Party layout (Left column / Row above bars) ·
  Raid layout (Left grid / Healer block) · Use raid frames for party.
- **Who**: Show yourself · Sort by (Group / Role / Class / Name) · Group pets · Groups shown (chips 1–8).
- **Tile** (`layout = "group:party"` / `"group:raid"`, opens in Edit Mode): width, health height, power
  (All / Mana / Healers / None), health text, class highlight, debuffs count, name length.
- **Indicators**: role icons (tanks and healers), leader, raid mark, aggro, your HoTs, damage trail.
- **Fading**: out-of-combat opacity, compact when idle, out-of-range opacity
  (shared with Unit Frames).
- **Blizzard**: hide raid manager.

Click Casting and Group Mode get their own pages.

---

## 6. What was built

**What the client allows** (probed 2026-12-11, 1.60.1)

- Threat is readable in combat (`UnitThreatSituation`; nil out of combat).
- Range is secret: `SetAlphaFromBoolean` / `SetVertexColorFromBoolean` exist, `SetShownFromBoolean` doesn't.
- Health, power, incoming heals and absorbs are secret; **max health is plain**.
- `StatusBar:SetTimerDuration` shows timers without reading secret times.
- A spell name gives the highest rank (`C_Spell.GetSpellInfo("Renew")`); ranks come from `C_SpellBook.GetSpellBookItemName`.
- Spells only through `C_Spell` / `C_SpellBook`. No summon indicator (`C_IncomingSummon` is missing); "helpful spell" is our own filter.
- `C_ClickBindings` drives Blizzard's frames only; Shards has its own engine.
- The secure group header works. Wheel bindings: secure `_onenter` → `SetBindingClick(…, "wheelup")` + `type-wheelup`. A binding's
  click arrives **twice** (down and up) when registered for both: register one edge (`AnyDown`, follows `ActionButtonUseKeyDown`).

**Phase 1 — Group Frames: party on a header**
- Catalogue entry `GroupFrames`; party moved out of Unit Frames
- Secure header in `Shards_Frames/GroupFrames/GroupFrames.lua` (`ShardsPartyHeader`); tiles are
      dressed by `ns.UnitFrame:AttachToHeader` from the header's secure init (works for tiles born in combat)
- Tile v1: name inside in class colour, 2 px class strip, health text, power bar by rule (mana users
      default; without one the health bar takes the room), role icon for tanks / healers (own plain shield / plus, `Media/Textures/Roles`, scripts/gen-role-icons.js), no level,
      3 debuffs beside the tile (game's aura row in combat), heals, range (secret → `SetAlphaFromBoolean`)
- Layout A (left column) as desktop preset 250 × 34 + 4; Edit Mode mover `group:party`
- Order: role (`groupBy = ASSIGNEDROLE`) / group / name; "Show yourself"; "Show when solo" (your tile alone outside a party, for testing click casting and the look)
- Preview: 5 sample members (healer you, tank, hunter with removable debuffs, warlock out of range, dead mage)

**Phase 2 — row layout and a fixed HUD**
- Layout B (row above bars): "Party layout" Column / Row above bars, row sizes from the preset,
      compact tile (`compact` layout: full-width name on top, number bottom-left, debuffs
      `position = "inside"` bottom-right)
- One fixed HUD: Unit Frames, Cast Bars and Hawks defaults raised 64 px (handheld 70) so the row
      always fits; a lift that moved them while the row showed was built and dropped (frames jumping
      when a group forms felt wrong). Saved positions from Edit Mode are kept as they are.
- Core `ns.Context` (`Shards/Core/Context.lua`): solo / party / raid × world / dungeon / raid / pvp,
      `GROUP_CONTEXT_CHANGED` after 0.5 s (for Group Mode)

**Phase 3 — Click Casting**
- Engine (`Shards_Frames/ClickCasting/ClickCasting.lua`): per-character bindings
      (`ShardsCharDB.clickCasting`) → secure attributes on every frame in `ns.UnitFrame.all`
      (group tiles and unit frames, "Frames" chips); Left / Right / Middle / 4 / 5 and wheel × none /
      Shift / Ctrl / Alt; wheel through `SetBindingClick` in secure OnEnter, cleared on OnLeave / OnHide;
      applied out of combat (a tile born mid-fight gets its bindings when combat ends)
- Spells from `C_SpellBook` by spellbook line (passives left out): stored by name = highest rank;
      a fixed rank is stored as its spell ID; amber dot + tooltip when a higher rank is known
- Settings page: 7 × 4 grid (`ClickCastingConfig.lua`); click = picker panel (rank chips, action
      chips, then your spells in one column per spellbook tab, 14 rows a column), right-click = clear,
      drop a spell from the spellbook or an action button
- Suggested sets for Priest, Druid, Paladin, Shaman (first known spell of each slot's list);
      healers get theirs on first use, others target / menu; "Use suggested" and "Clear" buttons
- Hover keys: "Keys" section, "Add key" takes the next key press (up to 8, per character); each key is a
      column bound per modifier like a mouse button, set on the frame only while the mouse is over it
      (secure OnEnter), so it keeps its normal job elsewhere; right-click its name to remove it
- Bindings panel (`ClickCastingHint.lua`), "Show bindings": Holding a modifier (default: hold Shift /
      Ctrl / Alt over a frame to see just those lines) / After a pause (0.6 s rest) / Always / Never. Docked
      to the party block (right of the column past the debuffs, centred above the row) so it stays put
      between tiles; above the frame for player / target frames
- Spell picker docked to the right screen edge (never covers the grid)
- Player / target / focus / pet frames: click casting off by default (party frames on)

**Phase 4 — Raid**
- One header per group (`ShardsRaid<g>Header`, `Shards_Frames/GroupFrames/Raid.lua`), rows of 5
      compact tiles; "Raid layout" Grid / Healer block, each its own Edit Mode spot
- Groups shown (chips 1–8), "Close up empty groups" (re-stacked after roster changes, out of
      combat), 20 / 40 tile sizes switched by raid size (out of combat), raid power / health text / debuffs
- Hide `CompactRaidFrameContainer` (on); hide `CompactRaidFrameManager` raid tools (off: leaders use it)
- Preview: "Preview shows" Party / Raid 20 / Raid 40 (sample raids placed like real groups)
- Side layout (default): groups as columns beside the quest tracker

**Phase 5 — indicators and fading**
- Party / raid indicator switches (separate: "Party indicators", "Raid indicators"): damage trail,
      aggro, ready check / res / AFK, leader, raid mark, your HoTs
- Damage trail: a light bar clipped to the empty part right of the fill, eased down with
      `StatusBar:SetValue(v, Enum.StatusBarInterpolation.ExponentialEaseOut)` (works with secret
      health; off where the client lacks the easing)
- Aggro: amber ring on the tile at threat 2 (faint) / 3 (full); `UnitThreatSituation` is plain in combat
- Ready check: Shards tick / cross (Media/Textures/Chat) or "?" in the centre, kept 6 s after
      the check; "Res" instead of "Dead"; "AFK" as the health text. No summon (no API on this client)
- Leader: own crown icon (scripts/gen-role-icons.js → Roles/leader), faint for assistants; raid
      marks keep the game's icons (shapes everyone knows)
- Short buffs ("Your HoTs"): yours, under 10 min (`HELPFUL|PLAYER`, `maxDuration = 600`); count is a
      setting (party 1–6, default 4; raid 1–4, default 3; compact tiles capped to leave ~50 px for the name).
      Party column tiles: 12 px in the bottom-right corner; compact tiles (row 12, raid 11 / 10 px):
      top right, the name ends before them (`HotRoom`). No numbers (swipe only)
- Long buffs (party column only): anyone's helpful auras of 10 min or more that can expire
      (Fortitude, Inner Fire, Mark of the Wild; never endless ones: forms, paladin auras, stances; nor a short skip list in
      `UnitFrame.lua`: Righteous Fury, Might of Stormwind), up to "Long buffs" icons (1–8, default 6), 16 px, outside the tile on the
      left in two lines centred on its middle (growing left), no numbers or swipe; read out of combat,
      kept as they were in combat. "Long buffs" switch
- No aura in both rows: the short row skips anything long. The name / health line moves up just
      enough to clear the HoT icons (`TextLift`). (Tried first: HoTs at the right end of the text
      line; long buffs were inside the bottom-left corner for a while.)
- Debuffs shown: All / Removable (`HARMFUL|RAID`); dispel ring and range opacity moved here
      from Unit Frames, per party / raid
- Opacity out of combat per party / raid: the holder fades; combat, hover or preview bring it back

**Phase 6 — setups and Group Mode**
- Setups on the Group Frames page ("Setup" section): Healer / Tank / Damage buttons; each
      confirms, lists what it sets, writes those options once and stays unlinked (no "Custom" state,
      after the raid preset was turned down). Suggested for your class in the section text (priest,
      druid, paladin, shaman: Healer; warrior: Tank; others: Damage). Click Casting keeps its bindings
- Group Mode module (`Shards_Interface/GroupMode/GroupMode.lua`, on `ns.Context`); never rewrites
      another module's saved settings: temporary overrides read by that module, or put back on leaving
  - Chat: Group tab to the front on joining, first tab on leaving; "Chat in a group": Always shown
    / Fades / As set (default) (`Chat:Pinned()` reads `pinOverride`; the pin button clears it)
  - Quest tracker: folds in dungeons and raids (off by default; `QuestTracker:Folded()` reads `foldInside`, its arrow clears it)
  - Nothing for the meter: "How it shows" on its own page says it all
  - Nameplates: enemy plates in dungeons and raids (off by default; game setting through SetCVar,
    put back on leaving)

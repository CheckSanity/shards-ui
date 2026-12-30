# Group frames, click casting and group mode — design

Built; what is left: `PLAN.md`.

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
  FontString) but no maths. Low health (bar, ring, text) and "Missing" go through the game's own colour lookup
  (`UnitFrame:HealthColor`, `UnitHealthMissing`). "Fade full-health members" and deficit sort only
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
| Debuffs | 3 icons (raid 2) | game's aura container in combat (addons can't read auras in combat); the game decides the order |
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
  - ~~Fade healthy members~~ — dropped: health is secret on this client
  - **Compact when idle**: power bars and debuffs hidden out of combat
  - Raid: hide empty groups, groups 6–8 off (switch per group for 20-man)
- Blizzard: hide `CompactRaidFrameContainer` and `CompactRaidFrameManager`. A small **group tools**
  button (not built) gives back ready check, role check, raid marks, convert to raid, everyone assist.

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
  top right.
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

## 6. What the client allows

(probed 2026-12-11, 1.60.1)

- Threat is readable in combat (`UnitThreatSituation`; nil out of combat).
- Range is secret: `SetAlphaFromBoolean` / `SetVertexColorFromBoolean` exist, `SetShownFromBoolean` doesn't.
- Health, power, incoming heals and absorbs are secret; **max health is plain**.
- `StatusBar:SetTimerDuration` shows timers without reading secret times.
- A spell name gives the highest rank (`C_Spell.GetSpellInfo("Renew")`); ranks come from `C_SpellBook.GetSpellBookItemName`.
- Spells only through `C_Spell` / `C_SpellBook`. No summon indicator (`C_IncomingSummon` is missing); "helpful spell" is our own filter.
- `C_ClickBindings` drives Blizzard's frames only; Shards has its own engine.
- The secure group header works. Wheel bindings: secure `_onenter` → `SetBindingClick(…, "wheelup")` + `type-wheelup`. A binding's
  click arrives **twice** (down and up) when registered for both: register one edge (`AnyDown`, follows `ActionButtonUseKeyDown`).

## 7. Decided, so it isn't tried again

- One fixed HUD: a lift that moved the frames while the party row showed was built and dropped (frames jumping when a group forms).
- HoT icons sit in a corner of the tile; at the right end of the text line didn't work. Long buffs stand outside the tile, not in its corner.
- No aura is in both rows: the short row skips anything long. Long buffs are read out of combat and kept as they were in it.
- A setup writes its options once and stays unlinked: no "Custom" state.
- Click casting: the spell picker is docked to the right screen edge (never over the grid), the bindings panel to the party block
  (it stays put between tiles). Off by default on player, target, focus and pet frames.
- Group Mode never rewrites another module's saved settings: overrides that module reads, or something put back on leaving.

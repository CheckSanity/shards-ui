# Shards UI — Design rules

Visual prototype: https://claude.ai/artifact/JZG7bcDZGNdFT1qKdxKZPt
(desktop 1440×900, handheld 1280×800, rules & tokens). This file is the
source of truth for `Core/Theme.lua`; update both together.

When the code needs to deviate, change this file in the same commit.

## Principles

1. No theme hue. Charcoal greys plus white; every other colour is data
   (class, reaction, power, state).
2. No borders. Separate elements with 2px gaps and soft shadows.
3. Bars and buttons are opaque. Transparency only for fades (out of range
   45%) and cooldown dims.
4. Never stack two translucent layers.
5. Text sits on bars or carries a 1px dark shadow; no text background plates.
6. Numbers use tabular figures; short form above 10k (`18.4k`).
7. White is the focus colour: current target, selection, procs.
8. On handheld show less (hide elements) rather than shrinking below the floor sizes.

## Skins

These rules are the **Simple** skin. Another skin, like Old bronze, the default, (General "Skin", `docs/LOOKS.md`) may break rule 2 (it has frames) and
the flat fills, nothing else: sizes, places, texts and the data colours are the same in all of them, detail sits on edges and ends and never
under text, and no part of a skin is brighter than the numbers beside it.

- **Old bronze:** a dark iron frame (3 px) around health and power as one block, lit from above; a point with a worn bronze lozenge on
  the outer end (left for you, right for your target), small bronze straps on the inner corners; cast bars pointed at both ends. Small bars (target of
  target, focus, pet, breath, your target's nameplate; the others have a dark rim of 1 px): a thinner, darker frame with a blunt bronze tip on each end, so the big two stay the loudest. Party and raid tiles:
  a plain dark rim of 1.5 px, no bronze; the same rim on aura and buff icons from 16 px up. Combo points sit in iron sockets, 4 px apart; the level is
  a plain dim number beside the name, no box (a plaque was tried 2026-12-30: it ran into the frame and drew the eye). Rings are a line round the bars in the state's colour with a faint glow on the metal; threat on a tile is an
  orange line inside the edge, so that it shows on your target too. Fills are
  enamel: a light upper half, a little grain, a warm 1 px line where they end. Buttons: a darker iron rim with cut corners and hardly any
  light on top (there are dozens, side by side), pale bronze while active, empty slots dark brown, no glass plate behind the bar. No bright edges: metal is lit just enough to read as metal,
  no light rim, no bright gold (tried 2026-12-30, both competed with the numbers). Your target's frame has no white ring: its shape says it already;
  only states (low health, dispel) light it.
  Panels (minimap, chat, loot, meter, quest list, tooltips, menus): a dark rim of 2 px and its shadow, no bronze. Windows: 3 px, with a short dull
  bronze strap on each corner, the only ornament in them. Text buttons, dropdowns, items and spells: the tiles' rim. Tabs, rows and speech bubbles
  as in Simple. The greys are a touch warmer (`colors`). The gamepad's buttons have the same rim in place of Blizzard's slot frame.
  Windows are lit from the middle left and dark at the edges, with no pattern (tooled leather, hammered iron and stone were tried 2026-12-30: all three
  refused). What is read is on dark parchment (nearly as dark as the window, its edge hardly darker: a lighter one with black edges read badly): quests, NPC dialogue, the stats of the character and inspect windows; on it no plates, only dots to the
  numbers, and rare and epic names a little lighter. The slots' plates run out away from their icons.
  Two fonts: Alegreya Sans Medium for titles, headings, tabs of the character window, names from 15 up and numbers from 17 up in windows (its letters made as
  large as Inter's, digits of one width); Inter for all content, everything small and the whole HUD. A new large text asks for the weight "heading". (Alegreya
  Bold and Philosopher for headings, and Alegreya Sans for all text, were tried 2026-12-30.) General "Fonts" has the pair or one of the two for everything, in any skin; the pair is the default in all of them.

## Logo

`store/logo/mark.svg`: an S of two interlocked shards, one white, one gold (cast `#E6B450`, the pad focus' family); the 2 px gap rule at
logo size. On charcoal; one colour where gold can't be. Clear space: the thickness of a bar all round; not under 16 px. The rest: `store/README.md`.

## Tokens

### Neutrals
| Token | Hex | Use |
|---|---|---|
| void | `#111112` | page / backgrounds behind panels |
| track | `#19191A` | bar background (opaque) |
| health fill | `#46464B` | fallback only; health uses a deep class/reaction tint (×0.55) |
| panel | `#1B1B1C` | windows (config, bags) |
| raised | `#242426` | buttons, chips inside panels |
| text.muted | `#8A8A8A` | inactive tabs, hints |
| text.secondary | `#A3A3A3` | levels, secondary values |
| text.primary | `#F2F2F2` | names, values |
| focus | `#FFFFFF` | target ring, proc glow, selection |

### Accent
| Token | Hex | Use |
|---|---|---|
| primary | `#5C3A1E` | warm leather brown (Blizzard-like): main button, active tab, check boxes (the fill), tracker progress |
| primaryHover | `#6E4826` | hover on primary |
| primaryText | `#F2F2F2` | text / check mark on a primary fill |
| mark | `#F0BE5C` | a check mark straight on a dark panel (every dropdown list); only the mark, never a fill |

### Data colours
| Group | Values |
|---|---|
| Reaction | hostile `#C4473A`, neutral `#D9B44A`, friendly `#4FA65B` |
| Power | mana `#4A7FD4`, rage `#C9423A`, energy `#E3C24A`, focus `#D98A3D` |
| Cast | cast `#E6B450`, channel `#8FC98A`, locked (non-interruptible) `#8A8A8A`, failed `#E0533D` |
| State | danger `#E0533D`, warning `#E8B04A`, dispellable `#6FAF4E`, threat `#E8893D` |
| Class | Blizzard `RAID_CLASS_COLORS`, used for **name text** (lifted 25% towards white), never as a bar fill |

### Type — Inter (bundled: `Media/Fonts/Inter-SemiBold.ttf`, `Inter-Medium.ttf`, OFL)

Reading text (quest, gossip, books) uses the reading font: Inter Regular by default, or Golos Text
(`Media/Fonts/GolosText-Regular.ttf`, OFL, drawn for Russian), or Blizzard's own; set in General.
| Role | Desktop / Handheld | Weight |
|---|---|---|
| Unit name | 13 / 13 | 600 |
| Bar value | 12 / 11 | 600 |
| Label, nameplate name | 11 / 13 | 600 |
| Secondary | 11 / 12 | 500 |
| Timer, small | 10 / 12 | 600 |
| Cooldown number | 15 / 18 | 600 |

The sizes of texts in windows, lists and tooltips in this file are the ones asked for: `Theme:TextSize` draws them 1 px larger, 11 at least (2026-12-30: all of it
was too small), except on a handheld and over icons and bars.

Weights 500 and 600 only (700 for keybind glyphs). Floor: 9px desktop, 11px handheld (map corners and count badges: 10).

### Shape & depth
- Spacing grid 4px; gaps 2 / 4 / 8 / 16.
- Radius: bars 2, aura icons 3, buttons 4 (6 handheld), panels 6.
- Shadows: e1 bars `0 1 4 rgba(0,0,0,.6)`, e2 buttons `0 2 6 .65`, e3 panels `0 3 12 .6`.
  WoW has no box-shadow: one soft shadow texture (`Media/Textures/shadow.tga`, from
  scripts/gen-bar-textures.js) drawn in 8 pieces outside the frame only, never under it, so glass
  stays clear and nothing snaps to uneven 1 px steps. Small and light: e1 reaches 3 px at 30%, e2 4 px at
  35%, e3 6 px at 40%, each 1 px further below than above.
- Focus: 1px white ring + soft white glow (Theme:CreateRing) on the element's own edge, never a hard
  box offset around it. List rows instead: raised fill + a 2px white bar on the left edge.
- Pad window focus: the focused window gets a soft gold glow (`windowFocus`: the e3 shadow in gold, 22%)
  and a faint gold edge (focus ring, 45%) outside its bounds, just under it; with a skin that draws the window's edge, outside its rim and over
  the shadow painted round it, stronger there (halo 65% and twice the reach, edge 95%). Each window has its own: it
  fades in on the window taking the focus (0.25s) and out on the one losing it (0.3s); nothing travels
  across the screen; when the window closes the glow goes at once (no fade left behind). It replaces Blizzard's
  gold `FrameGlow` on windows Shards draws (`ns.Pad:Dress`).
- Pad element focus (Gamepad / Handheld, `Shards_Gamepad/Core/Focus.lua`), on anything that doesn't draw its own focus: gold. Each element has its own marker (halo + wash + edge; list rows: fill +
  2px bar), fading in on the element taking the focus (0.15s) and out on the one losing it (0.2s), gone at once
  when the element itself hides (its window closed); white
  while the cursor holds an item, `textMuted` on a disabled button. Our rows carry theirs (clipped by
  their list). LB / RB tab hints: 24px glyphs level with the tab names at the ends of our tab row (with a pad the row
  starts 34px in, leaving room for LB), not Blizzard's plates.

### Sizes
| Element | Desktop | Handheld |
|---|---|---|
| Action button | 48 | 34 in use, 27 others (gamepad bars at 0.8) |
| Utility button | 34 | hidden (radial menu) |
| Player / target health (+ power) | 250×24 (+12) | 200×20 (+8, no text) |
| Party tile (+ power) | 250×34 (+4) | 170×26 (+3) |
| Nameplate | 120×8 (target 144×10) | 115×7 |
| Aura icon | 30 | 24 |
| Minimap | 172 | 170 |
| Cast bar (player) | 280×18 | 220×16 |
| Chat | 7 lines | 264×130, 235 wide on 16:10 (10 lines), 10 px; writing: 768×150, 14 px, top centre, keys 52 |

## Component states
- **Unit frames v2 (direction A, chosen 2026-12-10;** prototype board "Unit frames v2 ·
  directions"**):**
  - Name row: round class icon (players), name in class/reaction colour lifted 20%
    towards white, level chip (dark chip, difficulty colour for enemies), ELITE/RARE/BOSS
    tag on the right, combat icon after the level.
  - Animated bars (settings "Health bars" and "Power bars": Animated / Plain, default
    Plain; Plain = flat colour only): dim motion inside the filled part plus a soft glow spilling
    from the leading edge into the empty track (none on a full bar). Built from independent pieces that re-roll size, height and
    speed each pass, so nothing repeats: health = soft sweep every few seconds, mana = pools
    of light at two depths, rage = heat from below with rising embers, energy = scattered
    gusts. Pieces are a lighter shade of the bar colour at low alpha (ADD), slow and dim: moody, never bright. Assets Media/Textures/bar-*.tga from
    scripts/gen-bar-textures.js.
  - Health 24px: fill is a **deep tint (×0.55) of the class or reaction colour**, so the
    frame has colour but white text always reads. Value on the left, % on the right.
  - Power 12px in its resource colour (mana blue, rage red, energy yellow, focus orange)
    with `current / max` inside.
  - Auras: target debuffs above (yours bright, others desaturated at 55%), target buffs
    below; the player's own debuffs under the player frame. Timers and stack counts on
    the icons (timer numbers only in the last minute; longer auras show just the swipe);
    a 2px strip shows the debuff type.
    In combat the game hides auras from addons, so the game's own aura row draws them,
    restyled to match (our icon, shadow, swipe, texts; its framing hidden). Target
    debuffs there come as one group, all in colour: the game won't say whose they are
    (a separate "yours" group showed yours twice).
    No type strip and Blizzard's tooltip in combat (the game won't give either).
  - Party: same tinted bars, white name inside, missing health on the right.
  - Below 30% (Warnings, "Low health"): red fill, red ring, red text.
    Out of range: 45%. Dead/offline: empty bar, grey name, "Dead".
- **Cast bar (style 1):** deep fill (cast `#9A7228`, channel `#5D8259`, can't interrupt
  `#5E5E62` plus the words "can't interrupt") with a soft glow behind the leading edge (64 px, breathing) and a thin 1 px edge; a cast that
  succeeds lights the whole bar once. Both skins; white
  text with shadow, spell name left, time right.
- **Breath bar:** same style as the cast bar, no icon: breath water blue `#2A5E9C` / edge `#CDE4FF` (a data colour, like mana),
  fatigue deep amber `#8F5427` / edge `#FFD2A8`, feign death the locked grey. Label left, seconds right.
  Breath has bubbles rising through drifting light (BarFX `bubbles`); fatigue a slow sheen. Under 10 s
  (when the time is readable) the fill leans to failed red, the seconds turn red and a red ring pulses.
  Bars fade in (0.2 s) and out (0.35 s), then the rest close up.
- **Incoming heals (on player, target, focus, party):** segment after the health fill; your
  heals bright green `#7BD66F` at 45%, others' deep green `#3F7F3B` at 55% (see-through since 2026-12-11: softer); a glowing cap when it would go
  past full; `+4.4k` in green after the value. Absorb shields: white 30% segment after heals. Damage trail (group tiles): white 16%.
- **Mana cost while casting (player):** the slice of the power bar the cast will spend turns
  dark blue `#233B63` with a bright edge `#CFE0FF` and "−480 Greater Heal" in the bar; red with
  "not enough mana" when you can't afford it.
- **Aura tooltip:** Shards panel (no border, e3 shadow), 280 wide: icon, full-width title ×stacks
  (wraps to 2 lines, never cut short), "Buff /
  Debuff · from …" with the type chip at its right, "You can dispel this" row, time left +
  bar. Details (held key, default Shift like items and quests; Alt, Ctrl or Always on the General page) add
  what the aura does: every line of the game's aura tooltip except the "N min remaining"
  line (falls back to the spell description), then a small muted "Spell ID" (9px) right
  under the text. Without the key a "Hold Shift for details" hint shows instead.
  Opens beside the icon (above for top rows, below for bottom rows) on mouse or gamepad hover.
  Player buffs always show the description (no key) and open below, right-aligned.
- **Player buffs:** top right, left of the minimap, growing left then down (12 per row).
  Aura icons (30 / 34) with shadow, swipe and stacks, a 10px time under each in
  `textSecondary`. The row rests at 35% and comes up to full while hovered (~0.15s in,
  slower out); right-click cancels. Out of combat these are our own icons (Shards tooltip);
  in combat the game's row takes over in the same look, with Blizzard's tooltip (it won't say
  which aura a button holds), like the target frame's rows.
- **Dispellable debuff on a party member:** green ring around the bar.
- **Item comparison** (`ItemTips/Compare.lua`, words from `ns.Gear`): one `raised` block per place the item can go to, in the
  slots' order, 4 px apart. Left `textSecondary` 11 the place ("Instead of ring 1", "In your off hand, instead of", "Instead of
  both hands"), right 12 semibold one word: Better `success`, Worse `danger`, About the same `textSecondary`. Under it the worn
  item in its quality colour, then only the stats that change, one per line in two columns: gains left (`success`), losses right (`danger`), each always on
  its side, also when the other is empty. No percentages, no bars.
  Lists (loot, quest rewards) have the word with its icon.
- **Loot window (corpse / chest / catch):** kit window 240 wide, title = the source, item count
  muted at its right, close. Rows 36 (handheld 38): 30 px item slot (24) with quality line and
  count, name 12 semibold in quality colour, 11 muted second line (type · ilvl, quest, junk
  value), right side: gear verdict, amber Quest, or roll seconds. Hover = darker row (`rowShade`, General "Hover darkness"). Junk 60%,
  locked (rolling) 55% with amber "Rolling", bind on pickup amber "click again". Footer: primary
  Take all, bags full in danger on its left. Opens with the first row under the cursor (or its
  Edit Mode spot). Gamepad focus: darker row + 2 px white left bar; the mouse takes over.
- **Missing buffs strip:** near the top, centred (13% of the screen height down; Edit Mode
  "Missing buffs"; Handheld: 34 px from the top, right under the XP bar, its text line under the icons,
  the breath bar below at 90); hidden when nothing is missing. Icons only: 34 px (aura radius, e2 shadow),
  4 px gaps, at most 6; no names, no title line. Missing: a soft `warning` glow inside the icon
  edge (the action buttons' lit gradient, in amber, no outline). Expiring: same glow + amber
  time bottom right ("4m"); supplies show the count left. Needed in combat (pre-pull or in
  combat): `danger` glow that swells once when it appears, then stays still. Before a pull only:
  "Aspect of the Hawk is off" above (13 px, `danger`). Tooltip: the action buttons' Shards panel
  (icon, spell name, state · "click to cast …" as the meta line, spell text, key chip).
- **Action button:** light by default. Border (shared by all bars): Thin (1px hairline), Framed
  (default: hairline + a soft 3px inner shadow), Heavy (2px + 4px shadow). On a glass plate the
  buttons drop their own shadow. Active (stance,
  form, aspect, auto-attack, pet command): a soft white inner glow (7px, the inner shadow's twin
  in white), steady. Pet autocast: the same glow, faint (35%) and still. Icons at 90% brightness.
  Empty slots shown by default. Cooldown: sweep + time left (numbers follow Blizzard's option)
  (1.4 · 8 · 2m · 1h; the global cooldown shows the sweep only); proc: white ring + glow;
  out of range: red tint + red keybind; no resource: greyscale, dimmed; charges / count
  bottom right. Drawer launcher: one framed button (first spell's icon) with a small arrow
  showing the opening direction (turned round while open); an open drawer always sits on a
  darker solid panel with a shadow, like a dropdown. It sits left of the Main row and opens into free
  space, above the other bars. Bars: "Glass" backdrop (see-through lifted charcoal, no shadow, faint top
  highlight, shadow) by default; empty slots translucent. Tooltip: action buttons use the same
  panel as auras (icon, name, type · rank, key chip, stat rows, description, cooldown bar).
- **Character model (both skins, inspect too):** no plate: a soft dark spot behind it (`spot`) and a shadow on the floor.
- **Game menu:** the buttons are narrower than the window, 28 px free on each side, with 3 px between their plates and their rows.
- **Unit frames and cast bars in Old bronze:** no two side by side alike: where bronze is left on the rim, how long the straps are, bites out of the edge, metal
  rubbed bright, how dull the gem is. It is thrown, not a pattern (the same throw each login), some frames more worn than
  others, most of it on the upper edge: on the dark lower one it looks dirty (2026-12-30). It must show at 1x (a first, fainter version didn't); nothing of it brighter than the straps, nothing over the bars.
  Cast bars have a thinner rim (2 px) than the health frames (3 px).
- **Under the mouse:** a list row takes `rowHover` (Simple: the raised grey; Old bronze: a faint warm light, no plate; on parchment the label turns white too);
  a close or delete button takes `dangerHover` (Simple: danger; Old bronze: dull brick).
- **Action buttons in a look with rims:** the bronze corners differ from button to button, the icons are a little greyer and darker at the edges.
- **Friends:** 410 wide, tabs under the title with a 2 px `tabLine`, a count on Requests on `primary`. Tools 28 high: search, own status with its
  dot. Groups (heading, count, chevron) fold. In the game: cards of 50 with the class's icon, 34 px (no class known, or one this version lacks: the game's icon),
  the character in the class colour, level and real name after it, dot and place under it; Whisper secondary, Invite `primary`. Everyone else:
  a line of 32, no plate: dot, name, game or last online on the right. Footer: BattleTag, ignore list, Add friend.
- **Friends, Blizzard's own pages (groups, raid) and dialogs, reskinned:** section titles are text and a thin line, no plate; who is online has a `raised` plate, who is offline
  none (thin line under the text); status dot in its own column before the name; `primary` only on what can be done or is open (invite, main
  button); the fields of the two top rows are 28 high.
- **Mailbox:** kit window "Mailbox" (400×560 desktop), tabs under the title. Inbox rows 60 px on `row`
  (unread on `raised` with a 2 px `focus` bar on the left, open letter `selected`): 40 px icon, sender 12/600
  (`text` unread, `textSecondary` read), subject 12/500, days left right-aligned 11/500 (`textMuted`, `warning`
  under 3 days, `danger` under 1), a preview line with coins, "COD" in `warning`, 14 px attachment icons with
  counts. Footer: summary muted left, Take all primary right. Send page: muted labels on a 60 px column, `raised`
  fields, the message on a `track` box with a muted placeholder.
- **Tooltip placement:** world tooltips (units, objects, nameplates) follow the cursor by default,
  20 px right and below it, going left / above when they'd pass a screen edge (12 px), so they never
  cover the cursor; or a fixed spot (Edit Mode "Tooltip", growing away from the nearest edges), or
  Blizzard's corner. Tooltips of frames and buttons sit beside their owner, 8 px gap, on the side
  towards the screen centre; above it when it is in the bottom quarter. Settings page "Tooltips".
  With a pad (Gamepad / Handheld) the white dot in the middle is the pointer: world tooltips are for
  what it is on, by the same rules, after 0.15 s (it sweeps with the camera) and not while a window has
  the pad. They default to the fixed spot, over the target frame with
  right edges aligned, growing up and left (above the group's loot rolls while those are there);
  "Cursor" puts them beside the dot. A
  link tooltip for a focused element sits beside its window, top level with the element, on the side
  with room (`ns.Pad:AnchorTooltip`; bag and bank items too), never at the hidden cursor.
- **Tooltip timing** (`Core/Tips.lua`): one presenter decides when every tooltip is on screen — hints,
  the Shards tooltip, Blizzard's tooltip and the cards drawn in its place (`Core/TipsBlizzard.lua`).
  Nothing else shows, hides or fades a tooltip. Kept close to the game's own feel: tooltips appear
  and go at once, no fade-in. One hover: *wait* (per kind, General settings: units and objects
  Instant, items Instant, buttons and auras Short 0.15 s, hints Normal 0.35 s; Long is 0.7 s; Alt
  skips it) → *up* (another owner or new content is redrawn in place: no close, no reopen) → *leave*
  (UI tooltips close on the next frame, so moving straight onto another owner redraws in place;
  world tooltips fade over 0.15 s like Blizzard's) → closed. For 0.3 s after a close the next one
  skips the wait. A click closes it until the owner is left (not in the world). While the mouse turns
  the camera (mouselook) there are no world tooltips and none is decided: units sweep under the hidden
  cursor every frame. Blizzard's tooltip is only a data source: it is seen when it is the tooltip up,
  never with old lines the game shows again (kept unseen by muting what it draws: the game resets the
  tooltip's own alpha inside SetOwner / Show; its compare tooltips for gear never open under a card
  unless Shift is held), and on a new hover it waits one frame so a card (item,
  unit) shows first instead of Blizzard's lines blinking in before it; one hover is decided once per
  frame, and a decision over 2 ms is written to the Tips log. A card redraws only when what the
  tooltip holds changed: the game refills it every 0.2 s while you hover, and a refill that is briefly
  shorter (gear's last lines come a moment later) waits a frame instead of shrinking the card.
- **New tooltips** go through `ns.Tips`: a Shards panel is a surface (`ShowNow` / `HideNow`, its frame
  in `ns.Tips:Layer()`) passed to `ns.Tips:Show(owner, surface)` and `ns.Tips:Leave(owner)`; a card
  drawn instead of Blizzard's tooltip is `ns.Tips:AddCard({ Match, Draw })`; "never show this" is
  `ns.Tips:AddFilter(fn)`. Never call `Hide()` / `SetAlpha()` on a tooltip to time or hide it.
- **Tooltips (one look):** every tooltip — hints, the Shards tooltip (auras, buttons, items), the unit /
  object / item cards and Blizzard's restyled GameTooltip — sits on the same plate: `tooltip`
  (#111112 at 97%), flat, no border, e3 shadow (`Theme:ApplyTooltip`). Text wraps inside the
  tooltip's max width and the plate grows to hold it. Cards: padding 8 × 6; tight rows (3 px gaps). Blizzard's restyled tooltip adds only 2 × 1 px to its own inset. Close at once when the
  hover ends (the mouseover unit is gone, or Blizzard starts fading its tooltip): no fade, no
  lingering tooltip. No world tooltip for the unit you already target (the target frame shows it;
  setting "Hide for your target", on by default); targeting the hovered unit closes its tooltip.
- **Chat bubbles:** a dark see-through plate (`void` 72–76%, 1 px top highlight 6%, e2 shadow),
  padding 10 × 7, a 12 × 6 tail centred below in the plate's bottom colour. Text Inter Medium 13 with
  a 1 px dark shadow, in the game's chat-type colour. Appears with a 0.16 s fade and grow from 94%
  (eased out, from the tail). Stays 4 s after the game drops it, riding 4 px above the speaker's nameplate (found by the message, plates can't be measured), then fades over
  0.6 s; with no nameplate it fades in 0.25 s. Open world only: in instances the game locks bubbles, only the font follows.
- **Unit tooltip (card):** 210 wide. Name 13/600 in class or reaction colour lifted 20%; top right
  corner: PvP-flagged players get the crossed swords (`mi-pvp`, 12 px, `warning`), AFK / DND 10/600
  `textSecondary` left of it; guild `<Name>` in light green + rank muted, or the NPC's `<title>`
  (11); one info line: level chip (white 8%, 10/600, difficulty colour for enemies) + race and class
  (class colour) or creature type, then for NPCs after a muted "·": Elite `warning`,
  Rare `textSecondary`, Boss `danger`. Health bar 12 px in the deep tint with the numbers inside
  (10/600, value left, % right; 4 px without numbers); "Target  Name" (11, muted label, name in its
  colour) or "Targeting you" in `danger`; then Blizzard's remaining lines (quest progress, addons) in
  their colours. Blizzard's own level / race / class / faction / PvP lines are never repeated. In combat
  Compact by default: name, level (as a tag) and a 4 px bar; Alt shows all.
- **Object tooltip (card):** herbs, ore, chests, signs (mailboxes: none, the cursor says it). as wide as its text (60–280), longer lines wrap. Name 13/600
  (Blizzard's colour); a needed skill as a row: skill name `textSecondary` left, "your rank / required"
  11/600 right in Blizzard's colour for it (red when you can't); other lines (11) in their colours;
  gathering nodes end with "Right-click to gather" 10 `textMuted`.
- **Keybind glyph:** the pad's own button art (Blizzard's glyph atlas for the controller in use); without it a
  dark round chip with white text (`A B X Y`, `↑ ↓ ← →`, `LT RT`),
  about a third of the button, top-right just over the edge (bottom-right is the count's),
  the game's own colours for the pad, never ours.
  On the gamepad bar: 55% of the button (min 18 px) on a soft dark disc 2 px smaller than it (black 70%), above the slot
  frame and any gold edge (button level + 12), pixel-snapped. Inside text (hints, prompts, cards): always
  `ns.Gamepad:GlyphMarkup(key, size, fontSize)` (never a bare
  `CreateAtlasMarkup`); a row of pad hints (hint bars, panels; wider than its window: two centred rows) is always `ns.Pad:Legend` (hint bar: glyph 24, words 12; in a tooltip's text: glyph 20) — glyph and words as
  separate pieces centred on the row, the only way they line up exactly. While editing the bar, buttons that
  can't take an action get no glyph and no edge.
- **Control hints (gamepad):** top left (16, handheld 12 from the edges), `surface` panel with the e3 shadow, padding 10.
  Title 12/600 after the held button's glyph; entries: glyph 22, words 11 (12) `textSecondary`, rows 25, a second
  column past 4 entries. Only what works now. Shown after 0.3 s of holding, fades in 0.13 s, out faster. "Always" adds a
  line at rest: glyphs and words at 60%, no plate.
- **Nameplate:** default; target (white ring, larger); threat on you (orange ring);
  casting (cast colour bar under health; grey when it can't be interrupted).
  Friendly players: name only, class coloured.
- **Idle panels (chat, quest list, loot feed, meter)** — one set of rules, `Core/Fade.lua`:
  - One setting, `fadeIdle` ("Fade when idle", `Fade.IdleRow`), on by default; your frame and your buffs have the same one.
    With a pad your buffs are always shown, with no row for it: only the mouse would bring them back.
  - Eye button: open = always shown, closed = fades when idle; same icon and hint everywhere. A change shows at once, without the wait. The eye only fades; it never opens or folds a panel.
    Gamepad / Handheld: no eye, fold or sort buttons on the panels (`Kit:MouseOnly`); they are rows of
    the pad's settings (`Shards_Gamepad/Config/Quick.lua`), opened from the game menu.
  - Fading: faded opacity (General, or the panel's own) after General "Fade after" (5 s) with no hover, typing or news;
    back at once on hover or news. Fade in fast (6/s), out slowly (1.2/s).
  - "How it shows", one row per panel, says what it does by itself, and is the only way with a pad: meter Only in combat / Opens in combat /
    One line / Open; loot feed Hidden / One line / Opens on a drop / Open (starts at Opens on a drop with a pad, One line on Desktop); quest list Open /
    Focus in combat / Folds in combat / Folded. No other setting may go against it: Group Mode changes a panel only if you turn that on.
  - Line + window panels (loot feed, meter): A window you open stays
    open until you fold it; one that opened by itself (the meter in a fight) folds back 10 s
    after it fades, never while hovered or busy.
  - "Background opacity" row: the panel colour behind the text (chat 60%, loot and meter 75%).
  - Hovered rows in a list darken (`rowShade`: black at General "Hover darkness", 45%): loot feed, loot
    window, quest list.

## Layout

**Current focus: desktop and big laptops** (1080p and up). All defaults are tuned
for that first. Handheld has its own compact preset (below); small laptops come later.

Modes (`docs/MODES.md`): Desktop, or with a gamepad a screen size: Monitor, Laptop, Handheld (General page,
`/shards size`). Desktop, Monitor and Laptop share the desktop sizes; Handheld has its own. Each keeps its
own positions, so moving between them on one device keeps both layouts; "Reset layout" returns the
current mode to its preset's look. Gamepad looks like Desktop except where input differs: the gamepad
bars take the keyboard bars' place, the emote button is gone.
- **Anchoring:** HUD frames are positioned from the screen centre, not the edges, so
  the layout stays together on wide screens. Only frames hugging an edge (minimap,
  chat) anchor to it. Edit Mode saves positions the same way.
- **Desktop:** player and target frames either side of centre above the action clusters;
  cast bar and personal cooldowns in the centre; party left (or as a row right above the action
  bars); focus left of centre. The player / target cluster sits high enough for that row in every
  scenario: one fixed HUD, nothing moves when a group forms;
  minimap and auras top right; chat bottom left without a background.
- **Controller action bars:** two diamond clusters (D-pad left, face buttons right).
  LT / RT / LT+RT swap pages; a small preview strip above each cluster shows the
  next page. Desktop adds a 3×2 utility block between the clusters.
- **Handheld:** the canvas is 1280×800 units (UI scale 96%, docs/MODES.md), a unit = a Deck pixel; 16:9
  screens are wider (1422), same height. Bottom row: gamepad bars centre (741 wide), meter right;
  269 stays free on each side of the bars. The chat fills the left side of it, down in the corner (panel
  284×146 at 8, 8, 255 wide on 16:10: lines only, no tabs or input); the loot line is on top of it, 244 wide. Party column above both. Middle, from the bottom: party row 200, player cast bar 238, player /
  target 296 at ±280. Minimap top right, buffs left of it, quests
  under it down to the meter's line (10 below it; 250 wide on 16:9, 220 on 16:10); the list gets shorter while the meter is open. Target of target 110 wide at 220, under the target's cast bar, left edges aligned (right edges while the party is a row). No focus frame, no utility block.

## Chat

Restyled Blizzard windows. One look: panel `rgba(17,17,18,.72)` + shadow around tabs, text and
input, always shown; a black shade behind the text area at 25% (50% while hovering or typing). Lines:
`time (#6E6E6E) · tag · name · text`; tag and text in WoW's classic chat colour for the channel
(guild green, group blue #66A6FF: party, raid and instance alike, whisper pink, emote orange...), softened: 88% colour + 12% light grey; tab labels in the full colour (70% opaque when not selected). Mentions and the
news dot in `warning` amber; links in sand #E6D3A6. Tabs and the channel pill use the pill
texture (Media/Textures/pill.tga, three-slice).

Many tabs (`Chat/ChatTabs.lua`): the row shows whole tabs only, the open one always, and stops before the buttons on the right. The rest are behind
an arrow (amber: one of them has news) that lists every tab. The Combat Log's tab is only in that list then, unless it is open.

Top right, seen while hovering or typing: copy (right-click: channels), the eye, and the smile. The smile opens the emote
picker (`Emotes/Picker.lua`), which holds what Blizzard's chat menu button did: tabs Emotes and Voice, below them Macros
and, when the character knows more than one, the language. The button beside the action bars opens the same panel.

On Desktop the window sizes are the most it takes: it stops 8 short of the player and pet frames (`Chat:Room`), so it is
narrower on a 16:10 laptop or at a larger UI scale, and the loot feed on top of it too. Not once it was moved or given an exact size.

With a controller (`Chat/ChatPad.lua`; Gamepad and Handheld): at rest no empty input row, and never wider than
the room beside the bars (`ns.Pad:BesideBars`: any scale or shape; the damage meter on the right too); Handheld, and a chat under 300 wide (Laptop), drops the tabs
too and counts unread whispers in the corner. Writing: the whole chat goes to the top centre, solid, over the HUD, with
an on-screen keyboard right under it (its focused key is filled `windowFocus`), then back to its corner.

Fonts: Inter Medium and SemiBold are bundled in `Media/Fonts` (OFL licence alongside); CJK clients fall back to WoW's font. WoW
can't switch on OpenType features, so digits are proportional, not tabular (rule 6 is best effort).

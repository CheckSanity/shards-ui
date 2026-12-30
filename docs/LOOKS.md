# Looks: the skins of the HUD

A skin changes how the HUD is drawn, never where things stand, what they show or how they behave. In the code it is a
*look* (`ns.Look`); "Skin" on the General page is what the player sees. (`Core/Skin.lua` is something else: Blizzard's windows.)

## How it is taken apart

| Part | Where | Knows |
|---|---|---|
| The look | `Shards/Looks/<Name>.lua` | plain data: texture names, measures, colours. No code |
| Its pictures | `scripts/looks/<name>.js` -> `Shards/Media/Looks/<name>/*.tga` | the drawing (vectors); the `.tga` are made, never edited |
| The painter | `Shards/Core/Look.lua` | how a part is put together from a description; no look by name |
| The frames | the packs | ask for a part (`ns.Look:Frame(self, "unit", ...)`); never which look is on |

- A part a look leaves out is drawn the plain way. **Simple** is a look with no parts: the HUD as it always was. **Old bronze** is the default
  (`Database.profileDefaults.theme`).
- Never `if look == "bronze"` outside `Looks/`. When a look needs something a description can't say, the painter gets a new
  field that every look can use.
- State colours (health, class, power, cast, danger, focus) stay the Theme's: a look has material, not meaning.
- The choice is `profile.theme.look`, read once a session (it applies after a reload). The gamepad has the same one.

## A new skin

1. Prototype beside "now" on a game picture, and let the user pick (skill `shards-art`).
2. `scripts/looks/<name>.js`: one SVG per picture, two pixels to a unit, sides powers of two. Copy `bronze.js` to start.
3. `Shards/Looks/<Name>.lua`: `ns.Look:Register("<name>", {...})`, and a line in `Shards.toc` after `Core\Look.lua`.
4. `node scripts/looks.js draw <name>`, `samples` (the small picture the first setup shows), then `preview <name> <out.png>` (the HUD; with `windows` after it: panels, a window, the pad's buttons): the finished textures, put together with the
   description's measures. `check` finds missing or unused files, art over an opening, a middle that isn't even.
5. In the game: new files need a client restart, then `/reload`.

## The description

- `colors`: neutrals of the Theme (`panel`, `surface`, `raised`...) in the look's own shade; never a state or data colour.
- `bar`: `fill` (greys: the game tints them, so light), `healthTint` (how deep the class colour goes on that fill), `track`,
  `shade` (dark from the top, 0-1), `edge` (the line where the fill ends).
- `frames.<kind>` (`plate`: nameplates but your target's): `file`, `canvas` {w, h}, `opening` {left, top, right, bottom} where the bars show through, `cap` (width of each end;
  between them the picture is stretched), `rim` (how far the body reaches past the bars), `divider` (two lines between two bars).
  `files` in place of `file`: pictures of the same measures; each frame gets the left end of one and the right end of another, so their middles must be the same.
  `wear`: a strip 1024 x 4, eight stretches that run out at both ends (some of them nearly clean),
  laid along the top and bottom rim, two to a frame (only with `cap`); keep it faint. Everything scales with the bars' height. Kinds: `unit`, `cast`, `small`, `tile`, `icon` (auras, missing buffs; `min`: smaller ones stay plain),
  `pip` (a combo point; `gap` between them), `panel` and `window` (`Theme:CreateShadow` asks for them in place of the e2 and e3 shadow, which the
  picture has painted in; its third argument picks the other one, or `false` for a plain shadow, as for a glow), `press` (text buttons, dropdowns).
  `corner` in place of `cap`: corners of a fixed size, sides stretched both ways, nothing scales (tiles).
  `ring`: the target, low health and dispel ring in the frame's shape, in greys, same canvas; `inner`: one inside the edge, for threat, that
  shows beside a ring. Without them: the plain ring. Drawn for the player: the outer end is left; the target's is mirrored.
- Fonts are not part of a skin: General "Fonts" (`Core/Theme.lua`), any with any skin.
- `ground`: a picture over the flat colour of a window. `fade`: slot plates run out. `lift`: how much lighter dark quality colours get as text.
- `sheet`: a page behind what is read (`ns.Look:Sheet`): `file` stretched over it, `edge` in corners of a fixed size, `dots` tiled between a name and its number in `line`.
- `button`: `rims`, a list of { rim, lit (active) } that differ a little (each button gets one, turned left to right or not, never the one beside it),
  `shade` (over the icon's edges), `calm` = { grey, light } of the icons, `canvas`, `size` (the button in it), `inset` (rim width), `empty` (an empty slot), `plate = true` to keep
  the glass plate behind the bars (without it: none, the rims are enough).

## The plan

Each step gives every skin the part at once, and is checked in the game before the next.

1. **Built, to be checked in the game:** `frames.unit` (player, target), `frames.cast` (their cast bars), `bar`, `button` (all action
   bars, drawers, the emotes button).
2. **Built, to be checked in the game:** `frames.small`, a quieter frame for bars 8 to 16 high, both ends alike: target of target, focus
   and its cast bar, pet, breath and fatigue.
3. **Built, to be checked in the game:** party and raid tiles (`frames.tile`), the rings (target, threat, dispel, low health, breath running out)
   in the shape of their frame (`ring`, `inner`).
4. **Built, to be checked in the game:** `icon` (auras, missing buffs), `pip` (combo points on the unit frames). The level is a plain number beside the name in every skin but Simple: no box, it touched the frame.
5. **Built, to be checked in the game:** nameplates: `small` on your target's, the thin `plate` on the rest, the look's fill on both; the cast line,
   the icons and the pips stay plain, so that a crowd stays readable.
6. **Built, to be checked in the game:** `panel`: minimap, chat, loot, meter, quest list, tooltips, menus, alerts. Speech bubbles stay plain (their tail).
7. **Built, to be checked in the game:** `window`, `press` (buttons, dropdowns), `icon` on items and spells, `colors`. Tabs and title rows stay plain.
8. **Built, to be checked in the game:** the gamepad's bars and rings: `button` in place of Blizzard's slot frame.
9. **Built, to be checked in the game:** `ground`, `sheet` (quests, dialogue, the map's quest page, stats).

Still to decide: skins with moving parts (a crystal that lights up in a fight needs a state, `lit`, on `frames`), and a choice per
module instead of one for the whole HUD (no, unless someone asks).

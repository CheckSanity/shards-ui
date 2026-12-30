---
name: shards-art
description: How to draw Shards' own textures (bar fills, frames, ornaments, button rims, plates, glows) and prototype a new look before any Lua. Use when adding or restyling graphics, making a .tga, comparing visual directions, or giving a bar, button or panel a richer, more fantasy look.
---

# Drawing and prototyping Shards art

A HUD skin is a look: read docs/LOOKS.md, it says where drawings and measures go.

Order: prototype page -> the user picks -> textures -> Lua -> check in game. No Lua and nothing in `Media/` before the user has picked.
General art direction and family consistency: the skill `create-game-assets` (its Python scripts don't run here; `scripts/art.js` below does that work).

## Prototype

- Change the graphics only: same places, sizes, texts and data as now (sizes: docs/DESIGN.md "Sizes").
- Always "now" beside the new directions, on a real game picture (`store/shots/04-desktop-quiet.jpg`, or the user's screenshot), at 1x first,
  then enlarged. What only works enlarged doesn't work.
- Show the hard states too: nearly empty, full, class colours light (priest, rogue) and dark, casting, an empty button, a button on cooldown.
- Use only what the game can draw: textures (tint multiplies, blend BLEND / ADD / MOD), slices, masks, rotation, two-colour gradients, alpha.
  No CSS blur, filter, backdrop or live box-shadow: paint those into the texture.
- Draw the prototype from the same SVG files that become textures, so what the user picks is what ships.
- Work in the scratchpad; show the user a picture or a page.

## Style limits

The interface stays clean: detail sits on edges and ends, never under text; the state colours in docs/DESIGN.md keep their meaning.
Some of its rules (no borders, flat fills) are what a richer look changes: name each rule a direction breaks, and change DESIGN.md with the code.

## Textures

- Source is an SVG (or a generator like `scripts/gen-bar-textures.js`), kept in the repo; the `.tga` in `Shards/Media/Textures/` is made from it.
- Sides are powers of two; draw at twice the size in the game. Leave 2 px clear round an ornament.
- Anything that takes a class, power or state colour is drawn in greys and tinted with `SetVertexColor` / `SetStatusBarColor`: tint only darkens,
  so keep its light parts near white. Metal and stone carry their own colour.
- A frame for several sizes: fixed ends and an even middle that is stretched, as `ns.Look:Frame` puts it together.
- A status bar's fill is cut by its value, which may be secret: ornaments go on frames beside it, moving light in `Shards_Frames/BarFX.lua`
  (clipped to the fill). Never work out a position from the value.
- Rounded or pointed bar ends need a mask or a frame that covers the corners.
- Game functions: check them in Blizzard's source first (the skill `shards-blizzard-api`).

## Tools (from the repo root)

```
node .claude/skills/shards-art/scripts/art.js png <page.html> <out.png> <w> <h>    draw a prototype
node .claude/skills/shards-art/scripts/art.js tga <in.svg> <out.tga> <w> [h]       make a texture (and check it)
node .claude/skills/shards-art/scripts/art.js check <a.tga> ...                    size, alpha, cut-off edges
node .claude/skills/shards-art/scripts/art.js sheet <out.png> <a.tga> ...          1x and 4x on dark, mid and light
node scripts/looks.js draw|preview|check                                           a whole skin (docs/LOOKS.md)
```

Look at every picture you make before showing it. These prove the drawing; only the user can prove how it looks in the game
(a new file needs a client restart, not just `/reload`).

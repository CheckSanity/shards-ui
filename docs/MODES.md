# Modes — input and screen size

Two questions, answered by `ns.Input` (`Core/Input.lua`) at load, before the packs:

- **Input**: `ns.Input:IsPad()`. Blizzard's "Gamepad UI" (Options > Gamepad), nothing else. Not a Shards setting.
- **Screen size**, only with a pad: `ns.Input:Size()` is `monitor`, `laptop` or `handheld` (`desktop` without one).

- **Layout**: `ns.Input:Layout()` is `desktop` or `handheld`: whose sizes and positions.

| Input | Size | Layout | UI scale it starts with |
|---|---|---|---|
| mouse + keyboard | `desktop` | `desktop` | the game's |
| controller | `monitor` | `desktop` | the game's |
| controller | `laptop` | `desktop` | 80% |
| controller | `handheld` | `handheld` (Steam Deck-class, compact) | 96% |

The table is `ns.Input.sizes`.

Desktop has no sizes to pick: what doesn't fit a laptop measures the room itself (the chat: DESIGN.md "Chat").

## What it decides

- **Sizes and positions**: tables keyed by layout (`T[ns.Input:Layout()]`), module `presets = { desktop = ..., handheld = ... }`.
- **Modules**: a Catalogue entry can say `only = "desktop"` or `"pad"`. Elsewhere it is not offered: its pack isn't loaded
  for it, it doesn't enable, and the settings don't list it. Now: Action Bars and Emotes on Desktop, Gamepad Bars with a pad.
- **Settings rows and sections** can say `only = "desktop"`, `"pad"` or a size (`ns.Input:Fits`).

## What is saved

A profile on disk always holds **Desktop's** values and positions. The gamepad's own are a small tree beside them,
`profile.pad`. With a pad `ns.db.profile` is a working copy put together from the two (`Shards_Gamepad/Core/Profile.lua`: `Compose`)
and taken apart again (`Save`) at logout and before a profile is switched, copied or exported. Module code reads and
writes `self.db` as always.

A settings row (or its section, for all its rows) says what the gamepad does with it:

| `pad =` | In the pad's settings | Value with a pad |
|---|---|---|
| none / `false` | no | the pad's default, whatever Desktop has |
| `"own"` | yes | its own |
| `"shared"` | yes | the same as Desktop |
| `"follow"` | no | Desktop's (habits: filters, sorting, words to notice) |

- `padDefault` on a row: its default with a pad. `padDefaults = { fadeIdle = false }` in `ns:NewModule`: the same for
  several keys.
- An own value whose default comes from a layout preset (chat window and text size) is kept per screen size, the others once.
  Presets go by layout (`desktop`, `handheld`); one named `laptop` lies over `desktop` on that size.
- Keys without a row are shared; a module can say otherwise with `pad = { collapsed = "own", overrides = false }` in
  `ns:NewModule`. Module switches (`enabled`) are shared.
- Frame positions with a pad come from the code and aren't saved. Edit Mode is Desktop only; in Blizzard's own, what Shards draws has no
  box to drag (`Shards_Gamepad/Core/BlizzardEdit.lua`).
- UI scale: one per screen size. Laptop starts at 80%, Handheld at 96% (`scale` in `ns.Input.sizes`), Monitor follows
  Desktop. On Handheld the screen is then 800 units tall at any resolution, and on a Steam Deck a unit is exactly a pixel.
  The game's own scale is kept for the device (`ShardsDB.global.gameScale`) and put back (`Scale:RestoreGame`).
- An update keeps what people set, from 0.2.2 on. A renamed, moved or reshaped key is carried over in the core (`Core/Database.lua`: the
  pack may not be loaded), in every saved profile and its `pad` part, before defaults are merged in, and in an imported profile too.
  It must be safe to run twice, and a value already under the new key wins. There is no such code yet: the first rename adds it.
- Values equal to the default aren't saved: a new default reaches everyone who never changed that setting. That is fine, and
  gets a line in `CHANGELOG.md`.

## Trying Handheld on a PC

`/shards screen deck` (1280x800) or `ally` (16:9, 1280x720), any `<width>x<height>`, `off` to go back; also
Settings > General > Handheld screen (`Core/Screen.lua`). The game goes to a window with that resolution, one
game pixel per monitor pixel, so layout and sharpness are the device's. Leaving Handheld turns it off.

- Physical size: a Deck is about 204-215 ppi. On a 2560x1600 laptop of 15-16 inches the window is about the
  Deck's real size: look at it from 35-40 cm. On a 24-27 inch desktop monitor (~92-109 ppi) it is about
  twice as big: from 70-80 cm it takes the same angle of view.
- Don't judge by the full-screen game with a smaller UI scale: text looks far sharper than on the device.
- Options > Graphics > Render Scale only blurs the world, not the UI.

## Switching

- **Input**: the game's own switch, Options > Gamepad > "Gamepad UI". Shards never turns it on or off. Blizzard's UI
  changes over at once; ours is built at login, so `Input:Watch` asks to reload.
- **Size**: Settings > General > Screen size, or `/shards size monitor|laptop|handheld`. Reloads; without Gamepad UI the
  command only saves it for later. Kept for the device
  (`ShardsDB.global.padSize`), the same for every profile. Until it is picked: Handheld when `PlatformIsHandheld()`,
  else Monitor.

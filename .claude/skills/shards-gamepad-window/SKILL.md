---
name: shards-gamepad-window
description: How to give a Shards window (or a Blizzard window Shards draws over) correct gamepad support in the _forever_ client. Use when adding or fixing pad navigation, focus, LB / RB tabs, A / B / X / Y actions, hint bars or "action blocked" / taint problems in any window, or when the pad "selects nothing".
---

# Gamepad support for a window

Read first: `docs/PAD_FLOW.md` (§2 the common flow, §2a walking a window ourselves, §3 the window table) and
`docs/GAMEPAD.md` "Taint". The API is documented at the top of `Shards_Gamepad/Core/Bridge.lua` (what is where), `Walk.lua` and
above `Pad:Attach` in `Window.lua`: the one way in. It picks `Pad:Walk`, `Pad:Dress` or `Pad:Window` (the names the docs use for
what happens inside). Run `node scripts/check-pad.js` after.

## Which way

| The window | `ns.Pad:Attach(frame, spec)` | Example |
|---|---|---|
| Ours (Kit window, bags, loot, settings) | `drive = "blizzard", own = true` (Window) | `BagsPad.lua` |
| Blizzard's, its own widgets still drive it | `drive = "blizzard"` (Dress) | `QuestWindowPad.lua` |
| Blizzard's, but Shards draws all of its content | `drive = "ours"` (Walk) | `MerchantPad.lua`, `TrainerPad.lua` (the pattern to copy), `MailPad.lua` |
| Ours, with pages, values to change or a step back on B | `drive = "ours", own = true` | `Shards_Gamepad/Config/Quick.lua` |
| A small panel of ours inside a Blizzard window | plain Buttons, `ns.Pad:Ignore` what is no target, `ns.Pad:Refresh(window)` after rows change | `ProfessionsDock.lua` |

"The pad selects nothing" means SmartNavigation landed on a Blizzard button that is unseen under ours: it
ignores alpha and mouse state, and the window's own gamepad code selects hidden rows even when they are marked
ignored. Marking frames ignored is not enough there: use `Pad:Walk`.

## Steps for `drive = "ours"`

1. Everything goes in `Shards_Gamepad/Modules/<Module>Pad.lua` (and its `.toc`; guard first, `local M = ns:GetModule(...)`), wrapping or replacing steps of the base.
   No step to hold: cut one in the base (`RowEnter`, `BuildSearch`...), never a pad check there.
2. After the base has built our UI: `M.walk = ns.Pad:Attach(blizzardFrame, { drive = "ours", ui, items, first, actions, tabs, back, covers, closeButton })`.
3. Give the widgets their fields: `padHome`, `padShape = "row"`, `padClip` (inside a ScrollFrame), `padInfo` (nothing for
   A), `padActions(self)`, `padFocus(self)` (details follow the focus), `padStep(self, step)` (a list that draws only
   the rows that fit: `ns.Pad:ListStep`).
   A Blizzard button that must stay: an unseen frame of ours over it and a `secure` entry with the button as target (`MerchantPad.lua`).
4. `walk:Reset()` when the page changes; `walk:Recover()` when Blizzard has made new parts.
5. With a pad: no cross in the corner (`Kit:WindowClose`; the window must close with B), no search box, no "click / drag / hover / right-click" words, LB / RB glyphs at the ends of the tabs
   (`ns.Pad:Glyph`), X / Y glyph by inner tabs or chips, tooltips through `ns.Pad:AnchorTooltip` with
   `ns.Pad:PromptFor(owner)` as the last line.
6. A redraw must keep the scroll position and the same widgets for the same rows: focus follows the widget.

Key order that players already know: A main action, B a step back and then close, X the window's action or inner tabs,
Y more / next filter, LB / RB tabs, LT / RT other windows.

## Traps

- **One Blizzard window, two pages** (`PlayerSpellsFrame`: spellbook and talents). `Pad:Dress` with `when` and `footer`
  per page. Without them one page's `keys` take the D-pad, LB / RB, X and Y from the other.
- **Talents**: never call Blizzard's talent functions (`CanPurchaseRank`, `PurchaseRank`, `Click`) from our code: they fill its
  caches, and applying the points runs through them. Read fields (`visualState`, `nodeInfo`) and shown / enabled states.

- **A key of ours over one of Blizzard's that moves the focus** (Legacy: B from a card to its category): keep it bound until it is
  let go (`held` + `IsKeyDown` in `keys`), or Blizzard's key gets the release. Focus through the wrapped
  `SetTargetButtonForFrame`, never `SelectButton`.
- A Blizzard list row or card: `padClip = true` (the list clips the marker), `padMark = region` when what is drawn is smaller
  than the frame. Several pages keep their footers in `frame.footers`: `Dress` quiets that list too.
- Tracking an achievement: `C_ContentTracking` directly, not the card's `ToggleTracking` (its own list goes stale).

- **Tabs.** Calling `ToggleCharacter` (anything that reaches `UpdateSmartNavFocus`) from our code with the Gamepad UI on
  fails `EnsureIsSecure` in SmartNavigation: "action blocked". If we draw the tab, change only our page and leave
  Blizzard's where it is. If Blizzard draws it, press its own indicator button through `secure`.
  Blizzard's own LB / RB "click" mode tabs with `MouseDown()` / `MouseUp()`; the tab's handler wants `upInside`.
- **Never** `Hide()` a Blizzard child in pad mode: tab indicators and footers switch binding groups in `OnHide`.
  `ns.Pad:Quiet` + `covers` instead.
- **Never** `HideUIPanel` / `ShowUIPanel` / `ToggleGameMenu` from our code. Press Blizzard's button (`Skin:SecureCloser`,
  `closeButton`), or bind the key to the game's own command (`SetOverrideBinding(..., "TOGGLEGAMEMENU")`, as
  `Shards_Gamepad/Modules/GameMenuPad.lua`). In gamepad mode the game menu has no "Return to Game" button at all.
- Blizzard's close buttons are hidden in gamepad mode; clicking them through a secure button is still the way.
- Blizzard re-applies its bindings on focus changes and the latest wins: `Shards_Gamepad/Core/Keys.lua` claims ours again every tick.
- The world map keeps its own focus (`WorldMapFrame.currentFocus`: Map / Quest / Details). `FocusMap` and friends from our
  code are refused: leave that key to Blizzard (`free`) and let the walk sleep (`asleep`) while Blizzard's half has the
  pad. A page Blizzard opened is closed by Blizzard's B: `back` returns `nil, "Back"` and `closeWait` true.
  No `SetHighlightedQuestID` on pad focus: it writes our taint on the map's pins at every step.
- A page of Blizzard's own fields (the mail's send page) in a walked window: one unseen frame of ours over each widget
  takes the focus and owns the tooltip (`MailPad.lua` `proxy`); a tooltip owned by Blizzard's widget is filtered out.
  A field needs a way without a keyboard too (Y: names, amounts), and B leaves a field before it does anything else.
- A second Blizzard window opened from a list of ours (`ShowUIPanel(OpenMailFrame)`): draw that page inside our own instead.
- Settings rows: a new control type in `Config/Page.lua` needs its case in `padRow`; a module's own block (`custom`) isn't
  shown with a pad.
- Text to read with the D-pad: one unmarked "reader" element with `padStep` that scrolls (`WorldMapPad.lua`).
- A fight closes every window (`Shards_Gamepad/Core/Combat.lua`); one opened during it stays. Bindings can't change in combat: the walk rests until combat ends.
- A secure button for a binding registers `"AnyUp", "AnyDown"`.
- `Pad:Ignore` / `Unignore` do nothing in combat.

## Check

- Scripts, logs and taint: the skill `shards-ingame-check`.
- In game: `/reload`, `/shards errors`, `/shards pad` (no taint), then every tab: D-pad to each edge, held direction,
  stick, A / X / Y on each kind of element, B from each depth, LB / RB both ways, LT / RT to another window and back,
  in and out of combat, and LB / RB enemy targeting after closing the window.
- Blizzard's side: the skill `shards-blizzard-api`; `Blizzard_GamepadSmartNavigation`, `Blizzard_GamepadSharedUtility`.

# Gamepad — how the client does it, our bars, taint

Windows with a pad: `PAD_FLOW.md`. The bar editor: `GAMEPAD_BINDING.md`.

Source studied: wow-ui-source branch `forever` (Blizzard_Gamepad*, Blizzard_SharedXML InputUtil /
InputIcons, API docs `GamePad`, `GamepadUI`, `GamepadTargeting`, `InputInterfaceStyle`).

## 1. What the client has

### Two switches
| Switch | What it does |
|---|---|
| CVar `GamePadEnable` (`C_GamePad.IsEnabled()`) | the pad drives the character: movement, camera, bindings (`PAD1`, `PADLSHOULDER`...) |
| CVar `InputDeviceInterfaceStyle` (`C_InputInterfaceStyle.GetCurrentStyle()` == `Enum.InputDeviceInterfaceType.Gamepad`) | Blizzard's **console UI** ("Gamepad UI" checkbox, Options > Gamepad; default on for handhelds). Blizzard code checks it as `InputUtil.IsGamepadUIEnabled()` |

The console UI addons (`Blizzard_Gamepad`, `Blizzard_GamepadActionBars`, `Blizzard_GamepadTargeting`)
load only in game type `camelot`, which is our `_forever_` client. `Blizzard_GamepadSmartNavigation`
and `Blizzard_GamepadSharedUtility` load everywhere but stay idle until the console UI is on.

### Blizzard's console UI, in short
- **SmartNavigation** (global `SmartNavigation`): walks a panel's children and treats any Button, EditBox,
  frame with mouse scripts or `smartNavigationCanFocus` as a target. D-pad picks the nearest target
  within ±45° of the direction (optional grid mode, wrapping, per-button jump overrides).
  A = `MouseDown()`+`MouseUp()` (or `OnSmartNavClick`), B = `SmartNavigationCloseHandler` / `CloseButton`.
  A press made that way doesn't let our code reload: `ReloadUI()` from it is blocked (seen 2026-12-24, twice: binding A
  ourselves didn't help). So a question that ends in a reload says `reload = true`: its yes is a secure button that runs
  `/reload` (`Core/Popup.lua`; our questions are windows we walk, and take the focus when they open: `Pad:TakeFocus`). Every reload of ours goes through `ns.Reload:Now()`: refused, it asks such a question.
  The mouse can be refused too: the setup's last step was (2026-12-30, out of combat, cause not known), so its buttons run `/reload` the same way (`Setup:ReloadButton`).
- **FrameControlsManager** (`GamepadMode.FrameControlsManager`): tracks panels opened through
  `ShowUIPanel`, bags, menus and popups; LT/RT cycle between open panels; while a panel has focus a
  catcher blocks every D-pad and face button from reaching other bindings.
- **Input binding stack** (`GamepadMode.CreateBindingGroup`, `ActivateBindingGroup`): all done with
  **priority override bindings on UIParent** (`SetOverrideBindingClick(UIParent, true, ...)`), sticks
  through a frame with `EnableGamePadStick`. Tap / hold = a `C_Timer` started on down.
- **Prompts**: `InputPrompt*Template`, footer legend, `GamepadMode.AddGamepadIconToButton`; static
  popups get A/B/X/Y glyphs and pad keys automatically.
- **HUD mode, radial menu, gamepad action bars, group targeting**: console HUD, camelot only.
- **Opt-out hooks for addons** (out of combat only, through a secure setter):
  `frame.useCustomNavigation = true` (FrameControlsManager won't hand our window to SmartNavigation),
  `SmartNavigation_MarkFrameIgnored(frame)` (children inherit it), `SmartNavigation_MarkFrameFocusable`.

### Engine API we can use
- Frames: `EnableGamePadButton`, `OnGamePadButtonDown/Up(button)`, `EnableGamePadStick`,
  `OnGamePadStick(stick, x, y)`, `SetPropagateKeyboardInput` (protected in combat).
- `C_GamePad`: `GetActiveDeviceID`, `GetAllDeviceIDs`, `GetDeviceMappedState(id)` → `name`,
  **`labelStyle`** (glyph set), buttons/axes/sticks; `SetVibration`, `SetLedColor`, `GetPowerLevel`.
- Events: `GAME_PAD_ACTIVE_CHANGED`, `GAME_PAD_CONNECTED`, `GAME_PAD_DISCONNECTED`,
  `GAME_PAD_CONFIGS_CHANGED`, `GAME_PAD_POWER_CHANGED`.
- Glyphs: `InputIconTextureSetUtility.GetNormalActiveInputIconButtonTexture("PAD1")` → atlas for the
  active controller (Xbox / PlayStation / Generic). Key names: `GAMEPAD_FACE_BOTTOM` = `PAD1` (A),
  `_RIGHT` = `PAD2` (B), `_LEFT` = `PAD3` (X), `_TOP` = `PAD4` (Y).
- `SetGamePadCursorControl(bool)`: the stick-driven mouse cursor.

## 2. What Shards takes over (decided 2026-12-19)

Blizzard's console UI is a beta; Shards takes over the parts we can do better and leaves the rest. Prototype board:
"Shards · Gamepad action bars · prototype" (https://claude.ai/artifact/3VNaAtps1PGgQn6CU4TxPr).

1. **One switch.** Blizzard's "Gamepad UI" (`InputDeviceInterfaceStyle`) alone decides, read at load (MODES.md).
2. **Our action bars** over Blizzard's invisible ones: targeting is built on `GamepadMainActionBarFrame` (its targeting /
   shortcuts bars, interact icon, `SetPreferredGamepadInteractTarget`), so it stays alive at alpha 0, mouse off. Never write
   fields on it or call its methods. Same storage slots, so spells placed by Blizzard's bar editor show on ours.
3. **Blizzard's targeting stays.** LB / RB (friendly / hostile, analog targeting), LB+RB shortcuts,
   soft targets and the interact target are Blizzard's; while LB or RB is held our bars only dim
   (LB+RB draws Blizzard's shortcuts bar).

**Gamepad Bars (decided 2026-12-19: Blizzard's engine, our bars).** Presses keep going through
Blizzard's invisible `GamepadMainActionBarFrame` (alpha 0, mouse off). Module `GamepadBars` reads
`PageUnit:GetActiveBar()`, `GetCurrentPage()` and each bar's `GetActionButtonByIndex(1-8)` every
0.05 s and mirrors them: a slot (`button.action`) shows like any Shards action button; Interact / Jump /
targeting buttons show the picture Blizzard's button has (`SpecialActionIcon` / `icon`). Nothing is
written to Blizzard's frames. Layout (v3, user's call: "Blizzard's arrangement, our style, where the
keyboard bars sit, nothing else on the HUD moves"): bottom centre (y 46, about 790 × 176 at Size 1, under
the group row and the cast bar) — a row of LT / base / RT bars with the LT+RT bar above the base one, and
the two class-action buttons above the side bars; each bar a D-pad and a face diamond (flattened, like
Blizzard's). The bar in use is a size larger (36 vs 28 px) with button glyphs; the others at 60 % (35 %
while LB / RB target); no plate. Buttons in Blizzard's classic style (user's call): the icon filling the
button, the UI-Quickslot2 frame (UI-Quickslot when empty), Blizzard's number font, its own pictures for
Interact / Inspect / Back / Jump; hints are the pad's own glyphs (Blizzard's atlas), top-right.
LB+RB / possess take the base layer's place; while LB or RB targets every bar keeps its buttons and dims to 35 %
(user's call 2026-12-23: they can't be used then); the page or the
LB / RB layer is named beside the top bar. With it on, the keyboard, class and pet bars step aside
(totems stay); Blizzard's XP / reputation bar goes quiet too.

**Rings (`GamepadRings.lua`, decided 2026-12-23: right stick, not pad buttons; built).**
Blizzard opens a wheel on LB+LT / RB+RT (`PageUnit.LeftClassAction` / `RightClassAction`, not on the main frame:
v2 looked there and never showed them): druid forms and paladin's class spells left, warrior's right, hunter / warlock
pet commands left and pet spells right; and on any bar slot holding a flyout (`GamepadSpellFlyout`). The right stick
aims, its return to the middle casts, any button closes. All of that stays Blizzard's (only its code may cast from a
stick); its three wheels (`M.WHEELS`) are at alpha 0 and ours read `buttons` (`layoutIndex` 1-8, up then clockwise),
`selection` and `flyoutButton`. Class rings stand above the side bars, folded into one
icon (the active form or stance, the pet) with the LB+LT / RB+RT hint until opened; open, all eight places show, empty
ones as empty slots. A flyout slot's ring takes the LT+RT bar's place while open. A lone spell has no wheel: it is
the icon, and is cast at once.

Auto-cast (Blizzard: right mouse button only): with the stick on a pet spell LB turns it on / off, and X does on a pet
spell in the spellbook (also the way for a pet with one spell, which has no wheel). Both press `ns.Pad:AutocastButton`, a
secure `/petautocasttoggle`, bound out of combat only.

**Control hints (`GamepadHints.lua`, module Gamepad Hints, 2026-12-24).** The framed box top
left is Blizzard's `GamepadPersistentInputLegend` (Blizzard_Gamepad/UI/PersistentInputLegend). Its only setting is the CVar
`GamepadShowPersistentInputLegend` (a checkbox in Options > Gamepad): on or off, no size, place or content. Ours takes
its place: its frame is at alpha 0 but keeps running, and we read which `groups` entry is shown (`GAMEPLAY`,
`FRIENDLY_TARGETING`, `HOSTILE_TARGETING`, `MODIFIER`, `HUD`; `MENU` is left to our hint bars), each targeting entry's
button (`InputIcon1.mappedButtonKey`, so the game's swap options hold) and whether it is dimmed. With the CVar off no group
is shown, so ours is gone too: one switch, both ways. Our settings: When (While held / Always), Wait (None / Short 0.3 s /
Long 0.8 s). Entries that can't be used are left out; a party's D-pad entries are names.

### Taint

**The first case, fixed 2026-12-19.** Symptom: with Blizzard's gamepad UI on, `SetPreferredGamepadInteractTarget()`,
`TargetNearestEnemy()` / `TargetNearestFriend()` were forbidden "because of Shards_ActionBars".
Chain (taintLog 2): on `SETTINGS_LOADED` the chat frame starts up tainted → `ActivateChat` → edit box
`SetFocus` → `ChatFrame1:SetGamepadFocus` → FrameControlsManager writes the gamepad binding stack
tainted → every later reader (`UpdateInteractIcons`, `TargetLogic:EndTargeting`) is blocked.
Cause (found by bisecting `ActionBars:HideBlizzard` in game): hiding the **Edit Mode bars** with
`SetParent(hidden)` + `Hide()`. That runs Blizzard code inside our call (the `Hide` override and
`BreakSnappedFrames`, `OnHide`, the managed-frame layout); what it wrote reached the chat's start.
Fix: Edit Mode systems (`frame.system` / `frame.HideBase`: MainActionBar, MultiBar*, StanceBar,
PetActionBar, MicroMenuContainer, BagsBar...) stay in place at alpha 0 with the mouse off; their buttons
only lose the mouse; older non-Edit-Mode frames are still reparented. The frames that do go (unit, party and raid frames,
cast bar, breath bar, buffs, quest tracker) go through `ns:Park` (`Core/Utils.lua`): a secure snippet hides and reparents
them, so Blizzard's `OnHide` and managed-frame layout run untainted (2026-12-27; from Blizzard's source, to be seen in game). Also: events on Blizzard frames are
dropped one by one, never `UnregisterAllEvents` + re-register (a re-registration carries our taint).

**Rules:** never hide, reparent or `Hide()` a Blizzard Edit Mode frame from addon code (alpha 0 + mouse
off, or `ns:Park`, instead); never re-register an event on a Blizzard frame; never `HideUIPanel` / `ShowUIPanel` a Blizzard
window from our code (a close button of ours presses Blizzard's own through `Skin:SecureCloser`, which needs
`useOnKeyDown = false`: with "ActionButtonUseKeyDown" on, an up-only button ignores the mouse, 2026-12-24; found
2026-12-19: Escape → game menu and popups blocked again after "Open Shards settings"); never write a field
Blizzard's gamepad UI reads (found 2026-12-19: `QuestInfoFrame.itemChoice`, read by the quest footer's
conditions, tainted the binding stack once a reward was handed in from the pad: `GetQuestReward` direct); with
the gamepad UI on, never `Hide()` a Blizzard button its navigation watches (alpha 0, mouse off,
`ns.Pad:Ignore`: found 2026-12-20 on the merchant's slots) and never call, from focus, a game API that makes
Blizzard's window move the pad's focus (found 2026-12-20: `SelectTrainerService` on every focus move took the
focus to Blizzard's hidden trainer list, from our call); with the gamepad UI on, don't `StaticPopup_Show` from our
code (a popup is a window of Blizzard's navigation; taken in from our call it taints it — found 2026-12-20 on
the trainer's Train all): every Shards question goes through `ns.Popup` (`Core/Popup.lua`): Blizzard's popup on the desktop, a window we walk ourselves
with the gamepad UI, from the same `StaticPopupDialogs` entry; Blizzard's own dialogs (abandon quest, PvP quest) are
asked in our words (`ns.Popup:Ask`) with a pad. Never call Blizzard's bag functions (`OpenAllBags`, `CloseAllBags`,
`ToggleAllBags`...) from our code: Shards bags only hook them and keep who opened them (found 2026-12-21: our
`CloseAllBags` mirror call, after the vendor's own, tainted the window manager and every vendor close then
refused `SetPreferredGamepadInteractTarget`). With the gamepad UI on, don't `Hide()` a Blizzard frame its gamepad
code tests with `IsVisible()`: keep it shown at alpha 0, mouse off, `ns.Pad:Ignore` (found 2026-12-21: A on the
quest turn-in check presses Continue only while `QuestProgressScrollFrame` is visible). Read in Blizzard's code
2026-12-23, not yet seen in game: `ToggleCharacter` from our code ends in SmartNavigation's `EnsureIsSecure` ("action
blocked"), so a tab Shards draws changes only our page (PAD_FLOW.md 2a); the game menu has no "Return to Game" in
gamepad mode, so our row there binds A to the game's own `TOGGLEGAMEMENU` and the settings open once it has closed.
Never `Hide()` from our code in combat a window Blizzard's navigation has held: its `OnHide` hook calls the wrapped
`RemovePanelInfo`, which refuses addons there ("action blocked" on the screen, no event; read in Blizzard's code
2026-12-24). So a fight closes the windows just before (`Shards_Gamepad/Core/Combat.lua`): Blizzard's by `Hide` in a secure
snippet (`SecureHandlerExecute`, out of combat works on any frame), so its `OnHide` runs untainted.
The chat (2026-12-24): a screenshot scene that opened it with `FrameShown` from a timer of ours and closed it with
`FrameHidden` was refused in `SmartNavigation:DeactivateBinding`; from then on our bags and settings were refused in
`ActivateBinding`, and `SetPreferredGamepadInteractTarget` was forbidden "because of Shards_Social". Which value was tainted
first is not known (no taint log). The scene now only draws the open chat (`Chat:PadPose`), without the navigation.
Professions (2026-12-31, from Blizzard's source; no taint log): `SetPreferredGamepadInteractTarget()` and `InteractUnit()` forbidden
"because of Shards_Interface" after switching professions on our rail. `C_TradeSkillUI.OpenTradeSkill` sends `TRADE_SKILL_SHOW` inside
the call (`SynchronousEvent` in the API docs), so `ProfessionsFrame` selects its tab and sets its pad bindings in our name. With a pad
another profession is opened by casting its spell from a secure button (`ProfessionsPad.lua` `opener`). Before calling a game function that
opens or changes a Blizzard window, look for `SynchronousEvent` on the event it sends.
**Check:** `/shards pad` lists tainted
gamepad / chat state; a guard runs at login (gamepad UI on) and prints a warning only if the binding
stack, gamepad focus or chat globals are tainted.

**Open:** Shards_Social writes `ChatFrame1.isLocked` (a Blizzard field); harmless so far.

## 3. Focus on Blizzard's windows

Blizzard's pad navigation marks focus two ways: the SmartNavigation arrow (left of the button) and the
gold `FrameGlow` (Blizzard_SharedXMLBase/FocusEffects.lua) around a focused dialog and its header. The
glow follows the dialog's own bounds, so on a window we dress (game menu: our title row and Shards row
sit above `GameMenuFrame`) it lands off: the skin keeps that window's `FrameGlow` at alpha 0. (The CVar
`GamepadFocusStateOpacity` is no use: FrameGlow reads it only when it changes, not at load.)
Our dressed rows show pad focus themselves: a row looks hovered while `SmartNavigation.currentButton` is
it (read only). Rows of ours outside Blizzard's own layout are joined to its navigation with its jump
overrides (`SmartNavigation_AddBidirectionalJumpNavigationOverride(first, UP, ours)`: a frame reference
through its secure setter, out of combat), and the row behind a `Skin:SecureCloser` overlay is marked
`SmartNavigation_MarkFrameIgnored(row, true)` so the pad lands on the secure overlay.

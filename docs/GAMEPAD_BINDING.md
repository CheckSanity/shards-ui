# Gamepad bar: binding, unbinding and managing

Status: phase A is built (`GamepadBars.lua` "The bar editor"), B to D are open.
Built on what Blizzard's own gamepad UI does (`Blizzard_GamepadActionBars`:
`ActionBarEditFrame.lua`, `PageUnit.lua`, `ActionBarButton.lua`, `ActionBindingUtil.lua`;
`Blizzard_Gamepad/Utility/Bindings/HoldBindings.lua`), with only the calls an addon may make.

## 1. How Blizzard's gamepad bar works (facts from its source)

- **One bar, four layers per page.** `GamepadMainActionBarFrame.PageUnit.actionBars`: `topBar` (no
  trigger), `leftBar` (LT), `rightBar` (RT), `bottomBar` (LT + RT). Each has 8 buttons in this order:
  D-pad left, up, right, down, then X, Y, B, A (`GetActionButtonByIndex(1-8)`). Override bars (possess,
  stance, LB / RB targeting, shortcuts) can stand in a layer's place.
- **Pages.** The page unit has several pages (`GetCurrentPage`, `SetCurrentPage`; standard pages first,
  then special ones). On a page change every button is given that page's storage slot
  (`UpdateWithStorageId`): **a button's storage slot is its `GetID()`, and it depends on the page.**
  Its `.action` is what it shows and can differ from the slot.
- **Where actions live.** Standard buttons: action storage slots, checked with
  `C_GamepadUI.IsValidGamepadActionStorageSlotIndex(id)`. Possess bar buttons: pet action slots
  (`C_GamepadUI.IsValidGamepadPossessBarStorageSlotIndex`, `PickupPetAction`). `GetID() == 0` means "not
  bindable" (Jump, the spyglass...).
- **Binding** (`ActionBindingUtil.AssignActionToGamepadStandardSlot`, mode `BIND_ACTION`: replaces what was there): put the action on the cursor
  (its pickup function: `C_SpellBook.PickupSpellBookItem(slot, bank)`, `C_Spell.PickupSpell`,
  `C_Item.PickupItem`, `PickupMacro`, `C_EquipmentSet.PickupEquipmentSet`...), `PlaceAction(storageId)`,
  then compare the cursor: unchanged = refused; something else = the slot's old action came off;
  empty = placed. The cursor is cleared after.
- **Moving / clearing** (`ActionBarEditFrame` edit mode): press a slot → `PickupAction(id)` (refused on
  an empty slot); press another → place (swap if taken); "Clear" drops what is held
  (`ClearCursor`: off the bar); "Undo" puts it back where it was (`PlaceAction(from)`).
- **Which layer is held.** Not from button events: `GamepadMode.IsBindingDown("GAMEPADLEFTMOD")` /
  `("GAMEPADRIGHTMOD")` = `IsKeyDown` on the keys bound to those bindings (`GetBindingKey(name, 1)`).
  `PageUnit:ActionBarModKeyDownStateCheck` turns that into the active layer (LT wins over RT, both =
  bottom). **While any window is open the triggers are LT / RT "Previous / Next Frame"**: the bar's
  modifiers count only when the core binding set alone is active, or when
  `GamepadMode.SetOverrideAllowLeftRightModifiers(true)` (the edit frame sets it). This is why holding
  never worked for us: we read the wrong thing, then let the triggers go on and they switched windows.
- **Pages while binding:** hold the HUD modifier and D-pad left / right = previous / next page.
- **Bar refresh:** Blizzard's buttons update on the game's action events (`ACTIONBAR_SLOT_CHANGED` and
  the rest); our mirror must redraw on them too, not only when a button's action number changes.

## 2. What we may call (security)

| Call | From our code | Why |
|---|---|---|
| `GetBindingKey`, `IsKeyDown`, `GetActionInfo`, `GetActionTexture`, `GetCursorInfo`, `C_GamepadUI.*` reads, `PageUnit:GetCurrentPage / GetActiveBar`, `GetActionButtonByIndex`, `button:GetID()` | yes | reads only |
| `PickupAction`, `PlaceAction`, `ClearCursor`, the pickup functions above, `PickupPetAction` | yes, **out of combat** | the game's own cursor calls; refused in combat |
| `SmartNavigation_MarkFrameIgnored`, `FCM:FrameShown / FrameHidden / HandlePopupShown / HandlePopupHide`, `SmartNavigation:RefreshButtonGroups / SelectFirstButton` | yes, out of combat | wrapped by Blizzard for addons (`SecureHelper`) |
| `GamepadActionBarEditFrame:BindSpellBookItem / BindItem / EnterEditMode`, `GamepadMode.SetOverrideAllowLeftRightModifiers`, `FCM:SuspendFrame`, `GamepadMode.ActivateBindingGroup`, `PageUnit:SetCurrentPage`, `ShowUIPanel` | **no** | not wrapped: from our code they write Blizzard's binding stack / state tainted, and gamepad targeting is refused (docs/GAMEPAD.md "Taint") |

So we cannot drive Blizzard's edit frame; we build the same flow ourselves, reading its bar and writing
only through the cursor calls.

## 3. The flows (what the player sees)

One **bar editor** in Gamepad Bars with three ways in, all the same screen:

1. **Bind** — "put this on the bar" (spellbook X, bag item menu, later mounts / macros / equipment sets).
   The window it is asked from stays open, faint and mute (`ns.Pad:Aside`): closing the last window empties the cursor.
   The thing is shown in a card above the bar (icon, name, "Choose a button").
2. **Edit** — "Edit action bar" (spellbook Y menu, bag menu, a Shards key binding and a settings button):
   pick up from a slot, put down, swap, clear.
3. **Manage** — the same editor with the whole page shown: all four layers big, each slot's action
   name on focus, page switching, "clear this slot", "undo".

While the editor is open:

| Input | Does |
|---|---|
| hold LT / RT / both | that layer lights up (gold edge on its 8 slots, the others dim); read from `GAMEPADLEFTMOD` / `GAMEPADRIGHTMOD` |
| D-pad / X Y B A (with the layer held, or none for the base layer) | that slot: bind what's in hand, or pick up its action (edit), or swap. All 8 are slots on every layer, as in Blizzard's edit mode, so the editor's own controls sit on the other buttons |
| B on the base layer (when it holds no action, `GetID() == 0`), or Menu (`PADFORWARD`) | close: what's in hand goes back where it came from (edit) or off the cursor (bind) |
| Y on the base layer (when it holds no action), or View (`PADBACK`) | in hand: **clear** it (off the bar); manage, later: clear the focused slot. A / X on the base layer, when free, do nothing |
| LB / RB | previous / next page — Phase B (`PageUnit:SetCurrentPage` is not ours to call: needs a safe way) |

Feedback for every press: the slot flashes gold; a line under the card says what happened ("Charge →
RT + Y", "Swapped with Rend: choose a button for Rend", "Rend cleared", "That button can't take it",
"Nothing there to move"); a sound per outcome (Blizzard's ability drop / error).

## 4. Implementation (phases)

**Phase A — correct core (built)**
1. `Modifiers`: `held(binding)` = any key of `GetBindingKey(binding, 1)` down (`IsKeyDown`); layer =
   Blizzard's rule (LT → left, RT → right, both → bottom, none → top). Read on every press and every
   frame for the highlight. No trigger events.
2. Input capture: a frame of ours, shown only while the editor is open, takes **every** pad press
   (triggers included: they must not reach Blizzard, or they switch windows); propagation off; errors
   end the editor (already in `Pad:Catch` style). Out of combat only; `PLAYER_REGEN_DISABLED` closes it
   and puts back what is in hand.
3. Slot resolution: layer → `actionBars[std]` → `GetActionButtonByIndex(i)` → `GetID()`; `0` = not
   bindable; validity through `C_GamepadUI`; override bars (possess) → pet slot path.
4. One `Apply(slot)` per press, Blizzard's three outcomes (placed / swapped / refused) by cursor
   compare; one `PickUp(slot)` for edit; `Clear()`; `Undo()` (keeps `from`).
5. Bar sync: our mirror redraws a button on `ACTIONBAR_SLOT_CHANGED` (its slot), on page change and
   when its storage slot changes, not only when `.action` changes. Same for the class buttons.

**Phase B — the editor UI**
6. The card (what's in hand), the result line, the legend (glyphs: hold LT / RT, B, Y, LB / RB).
7. All four layers shown at full size while editing, labels "—", "LT", "RT", "LT+RT", page number.
8. Manage mode: a focus on the bar's slots (D-pad moves between slots of the held layer), the slot's
   action name and tooltip, Y clears it.

**Phase C — ways in**
9. Spellbook: X Bind, Y menu (Edit action bar, Update old ranks). Bags: Y menu (Bind, Edit). A Shards
   key binding "Edit gamepad bar". A row on the Gamepad Bars settings page.
10. Later: mounts, macros, equipment sets, the pet bar (possess bar slots).

**Phase D — checks**
11. In game, with the trace (`/shards pad` log) until it is settled, then the trace goes:
    bind on each layer and page; swap; clear; undo; refused (passive, wrong type); combat during edit;
    pet bar; reload keeps bindings; no `ADDON_ACTION_FORBIDDEN` after a session of editing
    (`/shards errors`), LB / RB targeting still works after.

## 5. Open question

- LB / RB for pages: free while the editor holds the pad? (Blizzard's targeting uses them outside.)

## 6. Found in game (Phase A)

- 2026-12-20: `GAMEPADLEFTMOD` / `GAMEPADRIGHTMOD` are bound to `PADLTRIGGER` / `PADRTRIGGER`; layers read right.
- Base layer X (and other fixed buttons) has `GetID() == 0`: not bindable, as on Blizzard's bar.
- While a window is open an override bar stood in the RT layer's place: our mirror showed it (slot 266)
  while the spell went to the RT bar (194). The editor now shows each layer's standard bar.
- Binding into a taken slot swapped back and forth on every press: binding now replaces (Blizzard's
  `BIND_ACTION`), swapping is for editing only.
- The "slot 266" was the **stance bar** overriding a warrior's RT layer (`overrideBars`: possess, stance,
  targeting, shortcuts; `IsBarActivelyOverridingActionBar`, read only). Blizzard's edit frame binds to the
  layer's active bar, override included; ours bound to the hidden standard RT bar (194), so after closing
  the editor the RT layer showed the stance bar without the spell. `M:LayerBar(layer)` now resolves the
  layer as Blizzard does, for binding and for what the editor shows. Possess (pet) slots: not yet.
- Base-layer face buttons that hold no action are the editor's controls (B done, Y clear), checked per button (`M:FreeFace`); the hint shows whichever glyph does it. The hint panel: 15 px text, TOOLTIP strata (the spellbook's skill tooltip covered it).

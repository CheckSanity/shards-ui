# Gamepad flow for every window

Status: built. New code enters through `ns.Pad:Attach` (`Shards_Gamepad/Core/Window.lua`,
REFACTOR.md 4); `Window`, `Dress` and `Walk` below are what it stands on.

In Gamepad / Handheld mode every Shards window and every window we dress (bags, loot, quests,
spellbook, professions, trainer, character, merchant, mail, settings...) works with the pad exactly
like Blizzard's own gamepad windows: D-pad moves focus, A clicks, B goes back / closes, LT / RT
switch between open windows, the right stick scrolls, focus shows on the element and the window, a
tooltip opens for what has focus and says what each pad button does there.

Read with: `docs/GAMEPAD.md` (the client's gamepad UI, taint rules), `docs/MODES.md` (modes),
`docs/WINDOWS.md` (the window row), `docs/DESIGN.md` (look).

## 1. Decision: join Blizzard's gamepad UI, don't run a second one

Gamepad mode turns Blizzard's console UI on (`docs/MODES.md`). It already has the whole flow:

| Piece | Blizzard (camelot client) | What it does |
|---|---|---|
| Window manager | `GamepadMode.FrameControlsManager` (FCM) | open windows in screen order, one focused; LT / RT move focus between windows; while a window has focus a catcher keeps D-pad / face buttons away from the action bars |
| Element navigation | `SmartNavigation` | finds a window's buttons (any Button / EditBox / frame with mouse scripts), D-pad picks the nearest in that direction, A = MouseDown+MouseUp, B = close, right stick scrolls `ScrollFrame`s / `ScrollTarget`s |
| Focus look | the arrow (SmartNavigation), `FrameGlow` (FocusEffects.lua) on the focused window, `FocusEnter()` → the element's `OnEnter` | |
| Prompts | footer legend (A Select, B Return...), InputPrompt templates, glyph atlases | |
| Addon hooks | `SmartNavigation_MarkFrameFocusable / MarkFrameIgnored / MarkFrameSubSection / AddJumpNavigationOverride`, wrapped methods (`FCM:FrameShown / FrameHidden`, `SmartNavigation:RefreshButtonGroups`, `SelectFirstButton`...) | callable by addons out of combat; they run through SecureHelper's secure `invoke` / `setkeyvalue` handlers, so Blizzard's state stays untainted |

A second navigator of our own would fight it: FCM's catcher eats the D-pad while a Blizzard window has focus, LT / RT would
skip our windows, and the two would look and behave differently. So: **Blizzard's engine, our windows as first-class members,
our look.** Where Shards draws a whole window itself, the walk of section 2a moves the focus inside it.

Taint rule for all of it (`docs/GAMEPAD.md` "Taint"): we never write fields Blizzard's navigation
reads on its frames, never activate its binding groups, never call its unwrapped methods; we use its
secure setters and wrapped calls only, out of combat.

## 2. The common flow (`Shards_Gamepad/Core`, `ns.Pad`)

One small core layer every window uses; a window declares what it has, the layer wires it.

1. **Window** — `ns.Pad:Window(frame, opts)`
   - Shards windows (`Kit:Window`, `Skin:Movable` windows: bags, bank, loot, settings, menu, emotes,
     chat copy, link...) call it from their builder (Kit does it for them): on show →
     wrapped `FCM:FrameShown(frame)`, on hide → `FCM:FrameHidden(frame)`; shown in combat → queued
     for after combat (the wrapped calls are refused in combat).
   - A fight starts: every window closes (`Shards_Gamepad/Core/Combat.lua`), always, no setting (user's call 2026-12-24). Stay:
     Blizzard's popups, windows opened during the fight, a window with `stays = true`. The gamepad chat closes too
     (`ChatPad.lua`), unless the line is being typed on a real keyboard.
   - Dressed Blizzard windows in the row (`Skin:InRow`: character, spellbook, trainer, professions,
     merchant, mail, quest, gossip, item text, legacy) are UI panels: FCM tracks them already. Our
     overlay sits above Blizzard's own widgets, so `ns.Pad` marks the covered Blizzard parts ignored
     (`MarkFrameIgnored` on their containers) and leaves only ours to land on.
   - opts: `first` (the element focused on open), `close` (B: default our close button), `sections`.
2. **Elements** — what can take focus
   - Our clickable things are Buttons already (Kit / Widgets) → found automatically.
   - Decoration, hidden templates, covered Blizzard parts → `ns.Pad:Ignore(frame)`.
   - Lists / grids in scroll frames → found per scroll frame; the stick scrolls.
   - Groups (tabs row, rail, list, footer) → `ns.Pad:Section(frame, key)` (SmartNavigation sub-sections).
   - Odd layouts (a row outside the window's frame, like the game menu's Shards row) →
     `ns.Pad:Jump(a, direction, b)` (bidirectional jump override).
3. **Focus look** (DESIGN.md "Focus")
   - Element: Blizzard calls `FocusEnter()` → the element's `OnEnter` → our hover look, the same as the
     mouse. Widgets that read the mouse position instead (`IsMouseOver` loops, like the game menu rows)
     ask `ns.Pad:IsFocused(widget)` (`SmartNavigation.currentButton`, read only).
   - Window: the focused window's title row brightens, others dim a little (FCM `focusedFrame`, read
     only); Blizzard's gold `FrameGlow` is hidden on windows we dress (it follows Blizzard's bounds,
     not ours) — the game menu already does this.
   - The arrow stays (Blizzard's; it is the pad cursor everywhere).
4. **Tooltips on focus**
   - Focus = `OnEnter`, so every element that shows a tooltip / card on hover shows it on focus too
     (`ns.Tips`). Pad rule: anchored beside the element, never at the cursor; hidden on `OnLeave`
     (`FocusExit`).
   - A **prompt line** at the bottom of our tooltips and cards: glyph + verb for each pad button the
     element answers (A Use · X Split · Y Junk), from the element's declared actions.
5. **Actions per element** — `ns.Pad:Actions(widget, { A = "Use", X = { "Split", fn }, Y = { ... } })`
   - A is the click (Blizzard's). Protected actions (use an item, cast) need the element to be a secure
     button: Blizzard's click arrives through its secure binding, so the secure action runs.
   - X / Y / LB / RB: `keys` of the window, bound to named buttons of ours while it has focus (6). Blizzard's own binding groups
     can't be used from our code: they write its binding stack (taint, targeting breaks).
6. **Window prompts** — a hint bar along the bottom of each Shards window: the
   focused element's actions with glyphs, then the window's (B Close, LB / RB Tabs). Blizzard's footer
   stays for its own windows, except those Shards draws (gossip, quest): `ns.Pad:Dress(frame, opts)` keeps
   Blizzard's glow, LT / RT jump hints and footer at alpha 0 (bindings live) and shows ours.
   Our own keys in such a window (LB / RB, X, Y, the D-pad where we walk a list) are `keys` given to
   `ns.Pad:Dress`: bound, while the window has focus, to named buttons of ours (`ShardsPadKeyButton<n>`), the
   way Blizzard's binding sets work; a key Blizzard's stack re-takes is set again (only ours: B stays
   Blizzard's). Nothing of ours takes pad presses there: a frame with `EnableGamePadButton` has its
   pass-through read before its handler runs, so after a press it handled it swallowed the next one (trace
   2026-12-21: B never reached the spellbook's own Back, A never reached our secure cast).
   A secure button a binding clicks (`secure` entries) registers `"AnyUp", "AnyDown"`: the binding's press is a
   "down", and with `ActionButtonUseKeyDown` the template acts on the down; up-only buttons never cast from a pad.
   **No cross with a pad**: a window's close button is not shown in Gamepad / Handheld (`Kit:WindowClose`,
   `Skin:Close`); Blizzard's own stays at alpha 0, because B presses it. Small × buttons that aren't a window's
   close (take off the queue, hide a panel) stay.
7. **Back** — B closes a submenu / dropdown / search first, then the window (`close`), then FCM moves
   focus to the next window or back to the game.

## 2a. Walking a window ourselves (`ns.Pad:Walk`)

Character and Professions are Blizzard windows whose whole content Shards draws. SmartNavigation can't be left to
drive those: it takes any Button of Blizzard's, unseen or not, and the window's own gamepad code selects hidden rows
and clicks hidden tabs ("the pad selects nothing", tabs that don't switch). So while such a window has the pad's
focus every key but the triggers is ours, bound as `keys` of `ns.Pad:Dress`, and the focus is our own (`ns.Pad:Hold`):

- The sticks are kept from the game while the window has focus (`Shards_Gamepad/Core/Sticks.lua`): the character stands still, the
  camera doesn't turn. The right stick scrolls the list in focus, or the frame `scroll()` gives.
- D-pad and left stick: the nearest of the window's `items()` in that direction; inside a scrolled list first, then
  the rest of the window. Coming back to a side lands where you left it (`padHome`). A list that draws only the rows
  that fit steps through `padStep` (`ns.Pad:ListStep` does it for a list or grid of ours).
- A / X / Y: the element's `padActions`, over the window's `actions(cur)`; without either, A clicks the element.
- An action with `hold = { label, fn }` runs when the key is let go: its own function after a press, the hold's after 0.6 s
  (the hint bar fills). On the release, not on a timer: some game calls want a key press behind them.
- LB / RB: `tabs(step)`. A tab Shards draws changes only our page: Blizzard's stays where it was, because switching it
  from our code is refused ("action blocked"). A tab Blizzard draws is reached through its own indicator button
  (`secure`).
- B: `back()` first (compare → slots, details → list), then Blizzard's own close button, pressed by a secure button.
- `covers()`: Blizzard's parts under ours are ignored by its navigation and deaf to the pad while ours shows, and are
  given back when a page of Blizzard's shows. Tooltips it opens for its unseen buttons are filtered out.
- `own = true, close`: a window of ours. Its content sits on a frame filling it (`ui`), and B is a binding too, so a step
  back never swallows the next press.
- `padSide(self, step)`: left / right change a value on the element (a range, a choice) instead of moving on.
- `asleep()`: a part of the window Blizzard drives itself (the map's cursor). None of our keys are bound while it is
  true, its footer's words come from `hints(cur, asleep)`. `free`: keys we never take, so Blizzard's own binding
  works (its focus can only be moved by its own secure code).
- A window with a switch to Blizzard's under it (`ns.Cover`, `Core/Switch.lua`): the left stick click, in both. On Blizzard's its
  own gamepad UI works as if we weren't there (`padOpts` answers with `Switch.Opts`), its legend is seen and our bar stands above.
- In combat bindings can't change: the walk rests until combat ends.
- A window of ours opened in a fight is unknown to Blizzard's window manager until it ends. `Shards_Gamepad/Core/Fight.lua` gives it the pad meanwhile:
  a frame that takes every press, the walk's code, no secure clicks (nothing is used or equipped). The focus button goes to it and back; it
  takes the pad by itself only with `fight = { take = fn }` (the bags you opened) or when opened from one that has it (menu, question).

How-to and traps: `.claude/skills/shards-gamepad-window/SKILL.md`.

**HUD panels** (`Shards_Gamepad/Core/Panels.lua`, `ns.Pad:AddPanel`): with no window open the focus button (`TOGGLEUIFOCUS`) goes round the
loot feed, the quest list and back to the game. An empty window of ours lies over the panel, so focus, keys, sticks and hints are the
walk's own. The button is ours only while no real window is listed, out of combat; else it is Blizzard's.

**On top:** the window in focus is raised over the others (`raise` in `Window.lua`); ours in a higher strata come down to its strata
while it has the focus. `ns.Pad:Close(frame)` closes one window out of combat (an enchant is being cast).

## 3. Windows

For every window: registered (or ignored covers) → elements reachable in a sensible order → focus look
→ tooltip + prompt line → extra actions → B / back → first focus on open → tested with `/shards pad`
(no taint, LB / RB targeting still works after using the window).

| # | Window | Kind | Pad specifics |
|---|---|---|---|
| 1 | Loot | Kit window | A take, X take all, B close |
| 2 | Bags / Bank | Shards window (secure item buttons) | grid by D-pad, A use / equip, X split, Y mark junk, LB / RB bag tabs, Blizzard's item pickup cursor for moving items (`SmartNavigationInGame/GamepadItemPickupCursor`); **built:** Y → item menu (Kit:Menu as a pad window): "Put on action bar" → Gamepad Bars placing mode (item on the cursor, the bags go faint: `ns.Pad:Aside`, closing them would empty the cursor; bars lit with glyphs, the held LT / RT set gold-edged; press the button combination that will use it → `PlaceAction` on that button's storage slot (its `GetID()`, not `.action`), the set read from Blizzard's own active layer (`PageUnit:GetActiveBar()`, the triggers pass through to it), as Blizzard's ActionBarEditFrame does — its frame itself can't be driven from our code (ShowUIPanel, binding groups: taint); "Edit action bar" = the same mode with no pickup (press to pick up, press to put down, B clears what's held / ends); an old action comes onto the cursor for one more press or B takes it off; B with no trigger cancels; combat cancels), "Split stack" |
| 3 | Merchant | row (npc) | (`Shards_Gamepad/Modules/MerchantPad.lua`, `ns.Pad:Attach`, `drive = "ours"`): A buys / buys back, X "how many" (Blizzard's window), Y "Show all" / "My class only" (Blizzard's filter opens on your class; its menu is unseen), the list scrolls under the focus and by the right stick, below it Blizzard's sell and repair buttons (unseen frames of ours over them, A bound to the button itself), LB / RB are Blizzard's tab keys (`free`); card beside the window. "Buy missing" (Professions) and "Sell junk" (Vendor) on this window are in the walk too |
| 4 | Quest / gossip | row (npc) | `ns.Pad:Dress` (Blizzard drives A / B); reward page ours: A chooses the reward in focus, the next A completes (0.5 s pause against a double press), "choose first" nudge; hint bar + card prompt line (`padPrompt`, `ns.Pad:PromptFor`) say it; quest text page: Blizzard holds its cursor (A accepts), the D-pad walks the rewards with our own focus (`ns.Pad:Hold`) |
| 5 | Character | row (menu) | `ns.Pad:Walk`, the keys of Professions: the window's tabs on the rail by D-pad (A or right goes into one, left from a page comes back), LB / RB the tabs inside a page (stats / sets / titles; the filters of Reputation and Skills; on Handheld they open the side pane). Character: A on a slot = what fits it from the bags (A equips, B back to the slot), Y next upgrade (on a set: its menu), focus on a stat explains it, a poison or oil on the cursor: A applies it (secure click on Blizzard's slot); the bags don't open with it (Blizzard's radial opens both: `Bags.lua` drops that call); Reputation, Skills, Currency, Statistics: the details follow the focus, X on a faction = XP bar, A = its options, A on a currency = shown under the bags; Pet: the D-pad turns and zooms the model, B back to the rail; no search box |
| 6 | Spellbook | row (menu) | `SpellbookPad.lua`, `drive = "ours"`; Blizzard's pages unseen and ignored, not hidden; the row is the stop (icon ignored), headers plain frames; A casts (secure click on the named icon, `secure.target`), X → Gamepad Bars bind, Y → Edit action bar (straight in); "on your bars" = the gamepad bar's reachable slots (`GamepadBars:BarSlots`, labels "RT + Up"), rescanned on slot, page and stance changes, LB / RB chips; no search, Passives or footer button with a pad; tooltip beside the window with the prompt line |
| 7 | Trainer | row (npc) | (`Shards_Gamepad/Modules/TrainerPad.lua`, `ns.Pad:Attach`, `drive = "ours"`): LB / RB switch Available · Upcoming · Known (glyphs by the chips, no search box); focus a row = it shows in the detail pane (no tooltip), A trains it, X trains all (asks); right of the list the recipe's item and reagents with their tooltips; group headers are stepped over; teaching the pet our side sleeps (`asleep`) and Blizzard drives its own list, A = its Train |
| 8 | Professions (+ dock) | row (menu) | (`ProfessionsPad.lua`) `ns.Pad:Walk`, no buttons. The professions on the rail by D-pad (A or right goes into one, left from a list comes back), LB / RB the chips. List: the recipe in focus is previewed on the right (its item's lines too, no tooltip; nothing to focus there), A opens it over the whole window: reagents and "How many" (left / right), B back. X creates, held: all you can, and stops what is being made (a secure `/stopcasting`; its progress is the footer, `ProfessionsCraft.lua`); Y adds to the queue. The queue is the last chip: X creates the next, A opens the recipe, Y takes it off, held: clears the queue. All page: a profession's spells, A / X = Gamepad Bars bind. Merchant strip and Auction House panel: Blizzard's navigation, one button per row (A searches / opens / adds), long lists turn pages with their last row |
| 9 | Mail | row (npc) | (`Shards_Gamepad/Modules/MailPad.lua`, `ns.Pad:Walk`): inbox (A open, X take all, Y take this letter), the letter in the list's place (ours: Blizzard's letter window can't be opened from our code), send page under unseen frames of ours ("proxies"; Y offers names / amounts, X is Blizzard's Send through a binding). LB / RB are Blizzard's tab keys (`free`); Reply presses its send tab through a secure button |
| 10 | Settings | ours (`Shards_Gamepad/Config/Quick.lua`) | the only settings window with a pad (`ns.Pad:Walk`, `own`); the game menu's "Shards UI", `/shards` and the key binding open it. Rows are the modules' own, those tagged `pad = "own"` or `"shared"` (docs/MODES.md); A switches / picks, left / right change a value, X resets, the sections are tabs on the left (LB / RB) with one section's rows on the right, on Handheld a wide control stands under its row's text, Y reloads while a change waits for it. No Edit Mode with a pad |
| 11 | World map / quest panel | Blizzard's place | (`WorldMap/WorldMapPad.lua`): two halves. The map is Blizzard's (cursor, zoom, A / X, zone list, full screen, map pin): none of our keys there (`asleep`), we draw its hint bar (inside the window on the full screen map) and calm its look. The quest panel is `ns.Pad:Walk`: the quest in focus unfolds its objectives, A page, X direction, Y more, LB / RB filter; page: D-pad reads and walks the rewards, LB / RB quest before / after, B list. Left / right between the halves are Blizzard's own keys (`free = { "PADDLEFT" }`) |
| 12 | Talents | row (menu) | (`Shards_Gamepad/Modules/TalentsPad.lua`): Blizzard's own bindings (its code spends and applies the points), our marker, hints, small LB / RB and pad words in the tooltip. The window is the spellbook's too: each module dresses its page (`when`, `footer`). A adds a point, Y removes it (hold: undo all), X held applies, left stick goes from tree to tree, LB / RB the two specs. No search |
| 13 | Legacy (achievements) | row (menu) | (`Shards_Gamepad/Modules/LegacyPad.lua`): `ns.Pad:Dress`, Blizzard's own bindings. Rewards: the D-pad walks the cards. Challenges: A opens a category, A again goes to its cards; on a card A expands, X shares in chat, Y tracks (ours), B back to the category; Menu = filter (its glyph beside it), right stick scrolls. Tree: A adds a point, Y removes it (hold: undo all / reset tree), X held applies. LB / RB pages, no search |
| 14 | Books and letters | row (npc) | (`Shards_Gamepad/Modules/ItemTextPad.lua`, `drive = "blizzard"`): left / right press Blizzard's own gamepad page buttons (dressed, in the title row; faint when they lead nowhere, unseen on a single page, never hidden), up / down and the right stick scroll, B is Blizzard's |
| 14a | Chat copy, link, menu | various | |
| 15 | Chat | Blizzard's place, ours while writing | (`Chat/ChatPad.lua`): Blizzard opens it (LB + RB, D-pad down; radial menu), closes it (B), changes tabs (LB / RB) and scrolls. Our keyboard by `ns.Pad:Dress` keys: D-pad / left stick walk, A types, X deletes, Y space, LT capital (twice: capitals), left stick click takes the suggestion, and with none puts the keyboard away to read (`setReading`: the lines take its room, D-pad up / down are the game's own `CHATPAGEUP` / `CHATPAGEDOWN`, never a scroll from our code; the same click or B brings it back). Over the letters a row of channels (`quickRow`: Say, group, Guild, reply, your channels, More for all), "/" beside Space, and a smile for the page of emotes (Emotes / Voice on X, B back to the letters; Macros is a secure button, `ShardsMacrosButton1`; no language there: `FocusGamepad` reads that field of the input box, and written by us it would taint the pad's bindings). RT, and A on Send, press Blizzard's own A button (`InputFunctionBindingButton_PAD1`): our code never sends. In combat, or once a real keyboard types, ours goes and Blizzard's A / X / Y are back. Needs the "im" chat style (`chatStyle`, set in these modes, put back on Desktop): in "classic" Blizzard focuses a hidden box. The chat stays open after sending. A window like the others, one or the other on the screen, never both: it stays open until B or until another window opens (a summons or a menu goes over it instead), and opening it closes the windows (`Pad:CloseAll("chat")`). Blizzard lists the chat only while the input box has the cursor, so an unseen stand-in of ours is listed for it (`listStandIn`): LT / RT land on it and `takePad` gives the chat the focus (wrapped `FrameShown`). With another window in the list (a fight, one of the game's questions) LT / RT are its, not Shift and Send (both are keys too); behind it the chat goes to a lower strata, and what was written is kept (`keepDraft`). Combat takes the stand-in off the list before lockdown; there a chat without the focus closes. Touch: a tap on a key types and takes the focus back; Send by touch is the box's `SendMessage` |
| 17 | Friends | row (menu) | (`Shards_Gamepad/Modules/FriendsPad.lua`, `drive = "ours"`): A invite (group: fold; request: accept), X whisper (request: decline), Y favorite; LB / RB press Blizzard's own unseen tabs through a secure button; on Blizzard's pages (groups, raid) our side sleeps. No search, no ignore list |
| 16 | Inspect | row (npc) | (`Shards_Gamepad/Modules/InspectPad.lua`, `drive = "ours"`): the character window's keys: the rail by D-pad (A or right goes into a tab, left comes back); A on a slot = their item against yours (B back to the slot), on Handheld LB / RB open the side pane (B closes it); Talents: the D-pad walks the trees, focus shows the tooltip. Opened for the first time in a fight it is Blizzard's own until the fight ends. Blizzard's Y (dressing room) isn't there: from our code it would open a window tainted |

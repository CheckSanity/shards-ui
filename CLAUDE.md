# Shards UI — notes for Claude

- WoW addon in Lua 5.1 (WoW flavor). The core addon is `Shards/`; features ship as load-on-demand
  packs `Shards_<Pack>/` (Frames, ActionBars, Nameplates, Combat, Items, Interface, Social, Quests,
  Hunter, Gamepad). Repo root holds docs and scripts; `scripts/link.ps1` links every folder into the game.
- Primary client: `_forever_` (interface 16001, Classic-era content on the modern engine). Check `ns.Compat` flags rather than
  assuming retail APIs exist. Retail (Midnight, 120100) is a later phase.
- **Secret values:** this client returns "secret" numbers (health, power, aura timers, cast times,
  range...) that addons may display but not compare or do maths on. Check `ns.Compat.IsSecret` /
  use `ns.Compat.Plain` before any logic; pass secrets straight to widgets (StatusBar:SetValue,
  FontString:SetText). Errors are logged in `WTF/Account/<acct>/SavedVariables/Shards.lua`.
- **No external libraries** (no Ace3, LibStub, oUF). Write what's needed in `Shards/Core/`.
- Core files start with `local addonName, ns = ...`; pack files start with `local ns = Shards` (packs are
  separate addons, `Shards` is the core's namespace). Never add new globals except SavedVariables,
  `SLASH_*`, `BINDING_*` (key binding labels), `Shards` (the core namespace, used by packs), and frame names that
  bindings need (`Shards*Button<n>`, `Shards*Bar`: SetOverrideBindingClick works by name), names
  Blizzard needs (`ShardsBagItem<n>`: its container item template looks children up by name;
  `ShardsBagsFrame` / `ShardsBankFrame` / `ShardsLootFrame` / `ShardsEmotesFrame` / `ShardsChatCopyFrame` / `ShardsLinkFrame` / `ShardsMenuFrame` / `ShardsConfig` / `ShardsSetup`: UISpecialFrames, so Escape closes them;
  group headers `Shards*Header` and their tiles `Shards*HeaderUnitButton<n>`: the header names its
  children after itself, and its secure init hands a tile to Lua only by name).
- New files go in their addon's `.toc` (`Shards/Shards.toc` or `Shards_<Pack>/Shards_<Pack>.toc`);
  `Core/Bootstrap.lua` stays last in the core.
- **Core stays neutral:** with every pack off the game must look and behave like stock Blizzard UI. Code
  that changes Blizzard's UI belongs in a module, never at file scope or in core.
- Modules: listed in `Shards/Core/Catalogue.lua` (id, label, summary, category, pack, what it replaces,
  class). `ns:NewModule(id, { settings = schema, defaults, presets })`; no frame creation at file scope,
  build frames in `OnEnable`. Settings live in `self.db`; live changes arrive in `OnSettingChanged(key, value)`.
- Settings pages are a schema (`Shards/Core/Settings.lua`): every row has a label and a plain-English
  description; `reload = true` for what only applies after /reload. Don't hand-build config pages.
- With a gamepad there is one short settings window (`Shards_Gamepad/Config/Quick.lua`) and no Edit Mode. A row is in it only when tagged
  `pad = "own"` (its own value) or `"shared"` (Desktop's); `"follow"`: hidden, Desktop's value; no tag: hidden, the pad
  default. The save holds Desktop's values, the pad's live in `profile.pad` (`Shards_Gamepad/Core/Profile.lua`, docs/MODES.md "What is
  saved"): never write to `ns.db.profile` expecting it to be the saved table.
- A frame's size and look are edited on the frame: tag those rows or sections `layout = "<moverKey>"`
  (or a prefix like `"unit:"`); they leave the module page and open in the Edit Mode panel when the
  frame is clicked (`module:OnLayoutSelect(moverKey)` for per-frame rows). No separate preview buttons.
- Onboarding (`Config/Setup.lua`, docs/ONBOARDING.md): a step only names rows that exist in a module's schema and fit the input; no
  settings or defaults of its own. The parts of Shards it tells about: `Config/SetupFeatures.lua`, pictures by `scripts/setup-art.js`. The gamepad's steps are in `Shards_Gamepad/Config/SetupPad.lua`; `node scripts/check-setup.js` checks the rows.
- Game settings (CVars): only through `module:SetCVar(name, value)` / `ns.CVars` so they are restored
  when the module is turned off. Chat message groups: `ns.CVars:RemoveChatGroup`; chat colours:
  `ns.CVars:SetChatColor`.
- Another module may be in an unloaded pack: use `ns:IsModuleActive(id)` (on and its pack loaded) and
  `ns.Database:ModuleSetting(id, key, default)`; `ns:GetModule(id)` can be nil.
- Default sizes and positions belong to layout presets (`presets = { desktop = ..., handheld = ... }` in
  `ns:NewModule`, or tables keyed by `ns.Input:Layout()`), not hard-coded once. Desktop first.
- Modes (`docs/MODES.md`): `ns.Input:IsPad()` is Blizzard's Gamepad UI option and nothing else, `ns.Input:Size()` the
  screen size (monitor / laptop / handheld), `ns.Input:Layout()` whose sizes (`desktop`, also for monitor and laptop, or
  `handheld`); all fixed at load. A module or a settings row / section for one input only says `only = "desktop"`, `"pad"` or a
  size. `padDefaults` in `ns:NewModule`: defaults that differ with a pad.
- Released, people have saved settings: what 0.2.2 or later saved must survive an update. Renaming, moving or changing the format of
  a saved key (profile, `profile.pad`, `ShardsDB.global`, `ShardsCharDB`) comes with code that carries the old value over
  (docs/MODES.md "What is saved"). Formats older than 0.2.2, and keys that never shipped, need nothing.
- Protected frames: never modify in combat; use `ns:RunAfterCombat(fn)`.
- Taint: never `Hide()` / `SetParent()` a Blizzard Edit Mode frame (`frame.system`) from our code — its
  Blizzard hide code then runs tainted and breaks the chat and gamepad targeting; use alpha 0 + mouse off, or `ns:Park(frame)` to put it away for good
  (a part of one, like its cast bar, stays with its parent: `ns:MutePart(frame)`).
  Never re-register an event on a Blizzard frame; unregister the ones you don't want. Don't call
  `HideUIPanel` / `ShowUIPanel` on Blizzard windows from our code: a button of ours that closes one presses
  Blizzard's own button through `Skin:SecureCloser`. `docs/GAMEPAD.md` "Taint".
- Movable frames go through `ns.Movers:Register`. Windows you open and close (bags, loot...)
  pass `{ window = true }` (or `Skin:Movable`): not in Edit Mode, dragged by the title row, and their
  reset is a `ns.Settings.WindowRow(key)` row on the module's page; Edit Mode is for the HUD. Menu and
  NPC windows (character, spellbook, professions, vendor, trainer, mail, quest...) use `Skin:InRow(frame,
  "menu"|"npc")` instead: the window row (`Core/Windows.lua`, rules in `docs/WINDOWS.md`), fixed, no drag, no
  reset row.
- With a gamepad a fight closes every window, always (`Shards_Gamepad/Core/Combat.lua`): no setting for it. A window that must stay
  passes `stays = true`. Blizzard's are closed from our code only this way: a secure snippet, before lockdown.
- Tooltips: only `ns.Tips` (`Core/Tips.lua`) shows, hides or fades a tooltip. Shards panels are surfaces
  (`ns.Tips:Show(owner, surface)` / `ns.Tips:Leave(owner)`); cards in place of Blizzard's tooltip are
  `ns.Tips:AddCard`, "never show this" is `ns.Tips:AddFilter`. Never `Hide()` / `SetAlpha()` a tooltip to
  time or suppress it (DESIGN.md "Tooltip timing").
- Questions (yes / no, a name to type): `ns.Popup:Show(name, text1, text2, data)` for a `StaticPopupDialogs` entry,
  or `ns.Popup:Ask{...}`, never `StaticPopup_Show` directly: with the gamepad UI on, a Blizzard popup shown from our
  code taints its navigation, so `ns.Popup` draws the same dialog as a pad window of ours (docs/GAMEPAD.md "Taint").
- Pad keys in a window Blizzard's gamepad UI drives (spellbook, trainer, merchant, quest...): declare them as
  `keys` to `ns.Pad:Dress` (a table or a function of the focused element); they become bindings to named buttons
  of ours while the window has focus, like Blizzard's own binding sets. Never a frame of ours with
  `EnableGamePadButton` there: its pass-through is read before its handler runs, so after one press it handles it
  swallows the next (B never reached Blizzard's Back). Secure clicks (cast, use) are `secure` entries.
- A Blizzard window whose content Shards draws (character, professions): `ns.Pad:Walk` (our own focus and keys; docs/PAD_FLOW.md
  2a), and its tabs change only our page. Doing pad work on any window: the skill `shards-gamepad-window`.
- Sticks in a window: only `ns.Pad:StickWalk` (`Shards_Gamepad/Core/Sticks.lua`; `Pad:Walk` does it for you). It keeps them from the
  game and hands them over only in the middle, so the character never runs on. Don't read or take a stick elsewhere.
- The pad core is `Shards_Gamepad/Core/*.lua` (what is where: top of `Bridge.lua`, the only file that touches `FrameControlsManager` /
  `SmartNavigation`). A window gets its pad side with `ns.Pad:Attach(frame, { drive = "ours" | "blizzard", own = true, ... })`
  (`Window.lua`); `Walk`, `Window` and `Dress` under it are for code not moved yet.
- Desktop is the base, the gamepad is in files of its own (`docs/REFACTOR.md`): all pad code is the pack `Shards_Gamepad/`, loaded
  last and only while Gamepad UI is on. A module's part is `Modules/<Module>Pad.lua`, which starts with
  `if not ns.Input:IsPad() or not ns:GetModule("<Module>") then return end` and wraps the base's small steps; what the core does differently is in
  `Shards_Gamepad/Core/Adapt.lua`. Never a check in the base file: `node scripts/check-pad.js` fails on it (its exceptions may only shrink: `--update`).
- Changelog: a change a player notices gets a line under Unreleased in `CHANGELOG.md`, in plain words, with the change itself.
  Players' questions and the addons we work with: `FAQ.md`; support for another addon, a renamed setting or a changed default is updated there too.
  Releases, store page, logo, screenshots: `store/README.md`. `Shards_Shots/` is a screenshot tool, not a pack; it never ships.
- What is left: `docs/PLAN.md` (open work only: no built things, no lists of in-game checks; delete a line when it is done). Packs, settings schema and the
  rules between modules: `docs/MODULES.md`.
- Skins of the HUD (docs/LOOKS.md): a skin is plain data (`Shards/Looks/<Name>.lua`) and pictures made by `scripts/looks/<name>.js`; frames ask
  `ns.Look` for a part and never which skin is on. Old bronze is the default; Simple has no parts and must stay as it is. `node scripts/looks.js check`.
- Visual rules (colours, fonts, sizes, shadows, states): `docs/DESIGN.md`. Use `ns.Theme` tokens,
  never hard-coded colours; no borders (use `Theme:CreateShadow`), no blue/purple theme colours.
- Game functions: look them up in Blizzard's source before use, no `C_X.Y or OldY` fallbacks (this client and retail are both the
  modern engine): the skill `shards-blizzard-api`; `node scripts/check-api.js <wow-ui-source>` finds deprecated and missing ones.
- No Lua toolchain is installed locally: `node scripts/luacheck.js <files>` checks syntax and globals, `node scripts/check-pad.js` the
  gamepad rules; verify in game with `/reload` and `/shards errors` (logs, taint: the skill `shards-ingame-check`).

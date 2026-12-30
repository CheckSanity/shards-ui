# Onboarding — design

Built. Decided with the user on 2026-12-24: current settings start from zero, the
first run asks what matters or takes a profile, and there is a way to delete everything Shards saved.

## Rules

1. **Only real settings.** A step names rows of the modules' own schemas (`{ "Vendor", "sellJunk" }`) and writes through
   `ns.Settings`, like their page. No values of its own, no second copy of a default.
2. **Only what works here.** A row is asked only if its module is on and loaded, it fits the input (`ns.Input:Fits`), and with a
   pad it is tagged `own` or `shared` (`PadProfile:Shown`). A step with no rows left isn't shown and isn't counted.
3. **Findable later.** Whatever the onboarding asks with a pad is also in the pad's settings window.
4. **Good defaults first.** Everything has the current value picked: "Next" all the way through is a finished setup.
   "Skip" on any step ends it with what is set.
5. **Applied as you pick**, on the real UI behind the window where it can be. One reload at the end, always, and one more when
   the screen size or the profile changes; the onboarding goes on from the same step.
6. **Never in a fight.** It waits for the end of combat and for a cinematic, and hides when a fight starts, on Desktop too.

## When it opens

| Situation | What opens |
|---|---|
| Nothing saved (first run, or after "Delete everything") | the full flow for the current input |
| A new character, a finished profile exists | "Settings for Kira", then only the character's steps |
| The profile was set up on Desktop, now with a gamepad | the gamepad's flow without the steps both share |
| The profile was set up with a gamepad, now on Desktop | the Desktop flow without the steps both share |
| Another screen size (laptop, handheld) | nothing: size is one row in the settings, the pad's values are kept |
| Settings > General > "Set up again", `/shards setup` | the full flow, with the current values picked |

What is done is kept where it belongs: `profile.setup = { desktop = true, pad = true }`, `ShardsCharDB.setup =
{ picked, done, step, again, arrange }` (`step`: where to go on after a reload; `again`: it was "Set up again"; `arrange`: Edit Mode opens
after the last reload).

## Steps

| # | Chapter | Desktop | Gamepad | Writes |
|---|---|---|---|---|
| 1 | **Profile** (only if a finished profile exists) | Same as another character · Copy · Start fresh · Paste a string | the same without the string | `profileKeys`, `NewProfile` |
| 2 | **Welcome** | what Shards is; "Show me around" (recommended) or "Quick start" | the same | `ShardsCharDB.setup.short` |
| 3 | **Look** * | skin and fonts (seen after the last reload), UI scale | the same, with screen size and health numbers | `theme.look`, `theme.fonts`, `uiScale`, `padSize`, `UnitFrames.healthNumbers` |
| 4 | **Your role** * (the class's list from `Core/Role.lua`) | group and raid frames, buff reminders | party layout, buff reminders | `ns.Role`, `GroupFrames:ApplySetup`, `MissingBuffs:SetRole` |
| 5 | **Action bars** | the five layouts with a large preview (below) | not there: the bars are fixed | `ActionBars:ApplyTemplate` |
| 6 | **Click casting** | how it works in three steps, two frames to practise on, the class's set (or handy clicks for one that doesn't heal), or only target and menu | not there: nothing to click with | the character's `clickCasting` |
| 7 | **In a fight** | unit and group frames, nameplates, cast bars, buff reminders, meter, combat text: a line, a switch, a picture | the same (shared) | the modules' switches, the game's `damageMeterEnabled` |
| 8 | **On the screen** | quest list, loot feed, chat, minimap, top strip, buffs, tooltips: a line, a switch, a picture | the same (shared) | the modules' switches |
| 9 | **Lists and meter** | what the quest list, loot feed and meter do by themselves: all three on the page, each with its choice, pictures and a sentence | the same, its own values | `QuestTracker.display`, `Loot.idle`, `Meter.display` |
| 10 | **Quiet moments** | fade while nothing happens, or not; tooltips in the world | the same, fading its own, tooltips shared | `fadeIdle`, `Tooltips` |
| 11 | **Bags and windows** | bags, item tooltips, spellbook, professions, character, quests, map | the same (shared) | the modules' switches |
| 12 | **Less clicking** | sell junk, repair, fast loot, accept and turn in quests, fishing | the same (shared) | `Vendor`, `Loot.fastLoot`, `Quests`, the switch of `Fishing` |
| 13 | **Chat and focus** | not there | chat window size, text size, on-screen keyboard, focus marker | `Chat.size`, `Chat.fontSize`, `Chat.padKeyboard`, `padMarker` |
| 14 | **Where things are** * | the real places outlined and numbered on the screen, a card for each; the menu row shows itself | the buttons (wheel, shortcuts, targets, windows), then the places | nothing |
| 15 | **All set** * | what was picked; Arrange frames (Edit Mode) or play, both after a reload | what was picked; reload and play | `setup` |

- "Quick start" asks only the chapters with a * (the others have `deep = true`).
- The shared parts (skin, fonts, switches, chores) are asked once per profile. Character chapters (1, 4 and 6) are asked for each character.
- One choice of fonts, in Look. The reading font isn't asked: with "Inter" picked there (the default) quests are in the set's text font.
- **The parts of Shards** (7, 8, 11 and one line in 12; `Config/SetupFeatures.lua`): all are on and it says to leave them on; one that is off has a quiet
  "better left on", never a question. What a part does and what is there without it come from the catalogue (`does`, `replaces`); only the one line is
  written for the page. The pictures are drawn by `scripts/setup-art.js`, one sheet. With a gamepad, lines about a mouse are left out.
  A switched module changes with the last reload.
- **Click casting** (`Config/SetupClick.lua`): a lesson with two tasks on plain buttons that cast nothing. It uses your own
  clicks when there is a spell among them, else a priest's as an example. Bindings that are
  neither of the two sets show as "Your own" and are kept. A class without a set is offered `HandySet` (assist, focus, its few spells for others).
- **Look**: one picture of the picked skin with the words in the picked fonts (`Config/LookPreview.lua`; the metal: `node scripts/looks.js samples`).
  What is pointed at shows in it before it is picked.
- **Lists and meter**: no tabs, nothing to point at. Three pictures for each panel: before, during and a while after. `Config/PanelPreview.lua` holds
  looks and sentences; `check-setup.js` compares its choices with the rows'. Fading is one choice for all; each part has its own on its page.
  The meter's switch is Blizzard's own (Options > Advanced), so both always agree.
- Chapter 4 has the talent trees' icons.
- Chapter 14 (`Config/Tour.lua`): pointing at a card, or the focus on it, lights its place. Only what is on is listed. The gamepad's buttons are Blizzard's
  own, read from its input legend and its wheel (`OPENRADIAL`).
- The role is one answer per character (`ShardsCharDB.role`, `Core/Role.lua`): the setup, the character window, Item Tooltips and Buff
  Reminders all read and write it. "From talents" until it is picked.
- Chapter 4 is one question for several modules: Holy, Restoration → the healer setup of the group frames; Protection, Feral tank →
  tank; the rest → damage. The gamepad writes only the setup's `partyLayout`: it has no other rows of the group frames. If the role was picked with the other input, this one's group frames follow it at the end.
- The group frames are part of the profile: a character that shares a finished profile with others changes only its role and reminders.

## Action bars: the preview

- **A picture** across the window: the bottom of your own screen to scale (`UIParent`'s size), every slot drawn, your own and the
  target's frame for reference. It tells apart what is always there, what shows under the cursor and what is a drawer. "Under
  the cursor" shows the fading bars in full.
- The five layouts are a row under it. Hovering one shows it in the picture; a click picks it, and **your real bars change at
  once** behind the window, with empty slots shown as in Edit Mode so a new character sees them too.
- The window is in the middle of the screen on every step; its title row drags it off the bars.
- Same data as the settings page (`TEMPLATES`, `TemplatePoints`): `Shards_ActionBars/LayoutPreview.lua` draws both pictures. The class and pet bars are drawn only for a class that has them.

## Settings from another profile

- **Same as X**: one profile for both characters, changes show on both. Suggested.
- **Copy X**: a profile of its own, named after the character, starting as a copy.
- **Start fresh**: a profile of its own from the defaults, then the full flow.
- A profile's card says who uses it and what it is set up for (Desktop, Gamepad). If this input's half is missing, its steps
  follow.
- Buff Reminders and Click Casting belong to the character: the game doesn't let us read another character's file, so they are
  never copied.
- "New characters" (`global.newCharacters`) goes away: the onboarding asks instead. Until it is answered, a new character
  plays on Default.

## The window

`Shards/Config/Setup.lua`: the steps and their order, a `Kit:Window` with the chapters down the left (one seen before is a click away; with a gamepad a row of
dashes instead: `Setup.RAIL`), content, Back / Skip / Next.
The content is built by `ConfigPage:Build` from the rows, so controls, defaults and live updates are the settings' own; the
profile cards, roles and bar pictures are the only parts made for it. Closing it by hand (the cross, Escape, B on the first step) asks first (`Setup:AskClose`); the next login goes on. Opening it closes every other window (`ns.Windows:CloseAll`, with a pad `ns.Pad:CloseAll`). The gamepad has its own file, `Shards_Gamepad/Config/SetupPad.lua`: `ns.Pad:Attach`, A picks, B back, X skip, Y next.
Its hint bar shows them. On Handheld the window is up to 960 wide and a row's control stands under its text; a step taller
than the window scrolls: the wheel, with a pad the focus or the right stick. Cards are as tall as the longest text among them needs.

## Reset and delete

| Action | What goes | What stays |
|---|---|---|
| **Reset this profile** | every setting and position in it, Desktop's and the gamepad's | other profiles, characters' own lists |
| **Reset this character** | buff reminders, role, click casting of this character | profiles |
| **Delete everything** | all profiles, characters, bags and professions seen on alts, logs, screen size | the game's own settings, key bindings, chat windows and tabs |

`Shards/Core/Reset.lua`. After any of the three the UI reloads and the onboarding opens. All three are on Desktop (Settings > Profiles) and in the
gamepad's window (a "Data" part), and `/shards wipe` asks for the last one.

"Delete everything", in this order, out of combat only:

1. Put back what Shards changed in the game: CVars, chat groups and colours, the UI scale, the display mode of the handheld
   window. Their originals live in the data about to go, so this comes first; if the game doesn't take one,
   its name and old value are shown and it asks again.
2. Replace `ShardsDB` with an empty one that holds only `global.wipedAt`, and `ShardsCharDB` with the same mark. `ns.db` keeps the
   old tables, so whatever saves at logout writes into those. Kept for other characters: the chat colours they had before
   Shards (`chatColorBackup`), which the game stores per character.
3. Reload.

Other characters' own files can't be reached from this one. When a character's `wipedAt` differs from the account's at login,
its file is emptied then (`Database:Init`).

The question lists what goes, says it can't be undone, and has Cancel focused with a gamepad.

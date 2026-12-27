# Onboarding — design

Built; what is still to check in game is in PLAN.md. Decided with the user on 2026-12-24: current settings start from zero, the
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

| # | Step | Desktop | Gamepad | Writes |
|---|---|---|---|---|
| 1 | **Settings for \<name\>** (only if a finished profile exists) | Same as another character · Copy · Start fresh · Paste a string | the same without the string | `profileKeys`, `NewProfile` |
| 2 | **Screen** | UI scale, reading font | Screen size (guess picked), UI scale, health numbers | `uiScale`, `readingFont`, `padSize`, `UnitFrames.healthNumbers` |
| 3 | **How do you play \<class\>?** (the class's list from `Core/Role.lua`) | group and raid frames, buff reminders | party layout, buff reminders | `ns.Role`, `GroupFrames:ApplySetup`, `MissingBuffs:SetRole` |
| 4 | **Action bars** | the five layouts with a large preview (below) | not there: the bars are fixed | `ActionBars:ApplyTemplate` |
| 4b | **Nameplates** | enemy plates on or off | the same (shared) | the game's switch, through `Nameplates.showEnemies` |
| 4c | **Tooltips** | other players: always, not in capitals, not in capitals or inns; friendly units and enemies hidden in combat; says that Alt shows a hidden one | the same (shared), without the word about Alt | `Tooltips.players`, `combatFriendly`, `combatEnemy` |
| 5 | **Damage meter**, **Loot feed**, **Quest list**: a step each | meter on or off; what the panel does by itself, with pictures (below) | the same, its own values | the game's `damageMeterEnabled`, `Meter.display`, `Loot.idle`, `QuestTracker.display` |
| 6 | **Fade when idle** | chat, quest list, loot feed, meter, your frame, your buffs | the same without your buffs, its own values | `fadeIdle` of `Chat`, `QuestTracker`, `Loot`, `Meter`, `UnitFrames`, `Auras` |
| 7 | **Let Shards do it** | sell junk, repair, fast loot, accept and turn in quests | the same (shared) | `Vendor`, `Loot.fastLoot`, `Quests` |
| 8 | **Chat and focus** | not there | chat window size, text size, on-screen keyboard, focus marker | `Chat.size`, `Chat.fontSize`, `Chat.padKeyboard`, `padMarker` |
| 9 | **Where things are** | the real places outlined and numbered on the screen, a card for each; the menu row shows itself | the buttons (wheel, shortcuts, targets, windows), then the places | nothing |
| 10 | **Done** | what was picked; Arrange frames (Edit Mode) or play, both after a reload | what was picked; reload and play | `setup` |

- The "shared" steps (4b, 4c and 7) are asked once per profile. "Character" steps (1 and 3) are asked for each character.
- Step 4b saves nothing of its own: the row reads and writes the game's switch. The first run sets enemy plates on. Friendly players are never asked about: that is the game's options only.
- Which modules are on isn't asked: everything is on, and a part is switched off later in the settings.
- Step 5: the row "How it shows" as cards with a sentence each, under three pictures: before, during and a while after (a fight,
  or a drop). Pointing at a card, or the pad's focus on it, shows it; a pick changes the real panel. `Config/PanelPreview.lua` holds looks and
  sentences; `check-setup.js` compares its choices with the rows'. With a gamepad the feed's and the quest list's step say that
  the focus button goes to them. The meter's switch is Blizzard's own (Options > Advanced), so both always agree; with it off, nothing else is asked and step 6
  leaves the meter out.
- Step 6 says what fading does, then one choice, Fade when idle (recommended, the default) or Always shown, with a switch for each
  part under it. On always means "it fades". A change shows at once on the real UI.
- Step 2 shows each reading font with a sample in the client's language; step 3 has the talent trees' icons.
- Step 9 (`Config/Tour.lua`): pointing at a card, or the focus on it, lights its place. Only what is on is listed. The gamepad's buttons are Blizzard's
  own, read from its input legend and its wheel (`OPENRADIAL`).
- The role is one answer per character (`ShardsCharDB.role`, `Core/Role.lua`): the setup, the character window, Item Tooltips and Buff
  Reminders all read and write it. "From talents" until it is picked.
- Step 3 is one question for several modules: Holy, Restoration → the healer setup of the group frames; Protection, Feral tank →
  tank; the rest → damage. The gamepad writes only the setup's `partyLayout`: it has no other rows of the group frames. If the role was picked with the other input, this one's group frames follow it at the end.
- The group frames are part of the profile: a character that shares a finished profile with others changes only its role and reminders.
- Click Casting isn't asked: healers already get a suggested set, everyone else target / menu.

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

One module, `Shards/Config/Setup.lua`: the steps and their order, a `Kit:Window` with progress, content, Back / Skip / Next.
The content is built by `ConfigPage:Build` from the rows, so controls, defaults and live updates are the settings' own; the
profile cards, roles and bar pictures are the only parts made for it. Closing it by hand (the cross, Escape, B on the first step) asks first (`Setup:AskClose`); the next login goes on. Opening it closes every other window (`ns.Windows:CloseAll`, with a pad `ns.Pad:CloseAll`). The gamepad has its own file, `Shards/Config/SetupPad.lua`: `ns.Pad:Attach`, A picks, B back, X skip, Y next.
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

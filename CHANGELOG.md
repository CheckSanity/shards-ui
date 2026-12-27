# Changelog

What changed for players, newest first. New lines go under Unreleased, in Added, Changed or Fixed, in plain words: what
the player sees, not how the code does it. `node scripts/release.js <version>` turns Unreleased into a release (store/README.md).

## Unreleased

### Added
- Nameplates: one choice for friendly players (only names, the game's own plates, or nothing), in the settings, the gamepad's settings and the first setup. It is the game's own switch, so its options and Shards always agree
- Handheld: your target's target, a small frame under the target's cast bar
- Gamepad: with no window open, the focus button goes to the loot feed, then to the quest list, then back to the game. The feed unfolds and you can go through it, see each item and change the filter; in the quest list A shows a quest on the map, X points the way, Y has the rest (pin, stop tracking, share, abandon)
- Bags: "Small sections share a row", for one column of categories
- Gamepad: "Health numbers" in the settings: percent, points or both on your own frame and your target's. On Desktop "Points" is a new choice for every frame

### Changed
- Out of the box only names stand over friendly players, with no plates; enemies have Shards' nameplates
- Item comparison, new: one block for each place an item can go to (ring 1 and ring 2, main hand and off hand, both hands), what you wear there, one word (Better, Worse, About the same) and only the stats that change. No more percentages, also in loot, quest rewards and the character window
- Item card: one short line under the name, such as "Finger, item level 38"
- Handheld: the character window opens narrow, only your gear; X opens the stats beside it and B closes them
- Handheld: bag categories are in one column that scrolls instead of two, and leave more of the game in view
- Gamepad: the window in focus is always on top of the others, also when you switch between them
- Gamepad: when you put a poison, a stone or an enchant on something, the bags and the character window close, so you see the cast
- The first setup always ends with a reload; "Arrange frames" opens Edit Mode after it
- Quest Tracker: "Hide Questie's tracker" is in the settings only when Questie is on, and in the gamepad's settings too
- Gamepad: A takes a quest all the way: it accepts, continues and completes. With a reward to choose, the first A picks it and the next one completes the quest
- Gamepad: the button pictures in hint bars, tooltips and beside tabs are bigger
- Gamepad: while you put a spell or an item on the action bar, the open window goes faint and its tooltip is gone, so only the bar stands out
- Handheld: the chat in the corner is a little wider

### Fixed
- Gamepad: potions, poisons and other items from the bags can be put on the action bar; before, it said there was nothing to move
- The game's own Edit Mode should no longer be blocked by Shards when it opens
- "Hide Questie's tracker" now hides it: before, Questie's list could still show up after login
- Tooltips: with the MultiLanguage addon set to the game's own language, a second box no longer repeats a creature's name
- Emotes: the button and its picker no longer end up under the action bars after a change of the UI scale or a bar's size
- Professions: no more error when the mouse passes over an "Open" button on the All page

## 0.2.0 (2026-12-24)

The first public release.

### Added
- Player, target, focus, pet, party and raid frames with incoming heals and debuffs you can remove
- Click casting on group frames: mouse buttons, wheel, Shift, Ctrl and Alt
- Action bars in five layouts with drawers that open on click; your spells and key bindings carry over
- Nameplates, cast bars, buffs, breath bar, combat text, damage meter and buff reminders
- One bag window sorted by category, with the bank and your other characters' bags to look at anywhere
- Loot feed and roll cards, vendor with junk selling and repair, merchant and mailbox
- Spellbook, trainer, professions with a crafting queue, and character window
- Quest windows, quest tracker and world map
- Chat, chat bubbles, tooltips, minimap and a top strip with the game menu
- Hawk tracker for hunters
- Gamepad play with the game's Gamepad UI: bars, rings and windows; a compact layout for handhelds
- A short setup at the first login, and an Edit Mode for frames on Desktop
- Every part can be switched off: the game's own comes back

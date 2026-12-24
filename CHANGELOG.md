# Changelog

What changed for players, newest first. New lines go under Unreleased, in Added, Changed or Fixed, in plain words: what
the player sees, not how the code does it. `node scripts/release.js <version>` turns Unreleased into a release (store/README.md).

## Unreleased

### Added
- Nameplates: one choice for friendly players (only names, the game's own plates, or nothing), in the settings, the gamepad's settings and the first setup. It is the game's own switch, so its options and Shards always agree

### Changed
- Out of the box only names stand over friendly players, with no plates; enemies have Shards' nameplates
- The first setup always ends with a reload; "Arrange frames" opens Edit Mode after it
- Quest Tracker: "Hide Questie's tracker" is in the settings only when Questie is on, and in the gamepad's settings too

### Fixed
- "Hide Questie's tracker" now hides it: before, Questie's list could still show up after login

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

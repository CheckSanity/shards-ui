# Changelog

What changed for players, newest first. New lines go under Unreleased, in Added, Changed or Fixed, in plain words: what
the player sees, not how the code does it. `node scripts/release.js <version>` turns Unreleased into a release (store/README.md).

## Unreleased

## 0.3.3 (2027-01-01)

### Added
- Professions, spellbook, trainer, character and inspect: an icon beside the close button switches between our window and Blizzard's, and back. Addons that build on Blizzard's window, like ForeverRecipes, work there as usual. With a gamepad, click the left stick. A window always opens as ours
- Chat with a gamepad: click the left stick to put the keyboard away and read. The lines take its place, D-pad up / down turns the pages, the right stick scrolls. The left stick again, or B, brings the keyboard back with what you had written
- Professions: while you craft, the line at the bottom of the window shows the cast with its time, which one of how many it is, and how long the whole series will take. With a gamepad, X stops it

### Changed
- Books and letters: the text starts level with the title and uses the full width of the window; on a monitor it is a step larger, like in our other windows

### Fixed
- Books and letters with a gamepad: the page arrows are in the title row by the page number, no longer yellow ones over the line under it, and gone when there is only one page. D-pad left / right turns the page, up / down scrolls a long one, and the key hints are ours
- Books and letters: pages that fill the whole window are no longer cut off on the right
- Gamepad: after switching between professions, talking to an NPC no longer fails with "action blocked"
- Professions: a recipe's description no longer runs into the "Reagents" heading
- Gamepad hints: two buttons that do the same now stand together before their words, instead of one that looks empty
- Quest translations from Forever Rosetta Stone: required items and rewards are rows in our style, with names that fit

## 0.3.2 (2026-12-31)

### Fixed
- Chat with many tabs: pointing at the chat no longer brings the Combat Log's tab back under the others. While the tabs don't all fit, it is in the list behind the arrow, and in the row when you open it

## 0.3.1 (2026-12-31)

### Changed
- Friends window: a friend in the game has their class's icon; the grey square of someone in another version of the game is now that game's icon
- The professions window is narrower: the side with the recipe and its reagents had too much empty room. "Add to queue" is now "Queue"

### Fixed
- Chat with many tabs: names are no longer cut in half, and tabs no longer hide under the buttons on the right. When they don't all fit, an arrow at the end of the row lists every tab, amber when one you can't see has news
- Chat: the copy button copies the tab you see, also after picking it from the list of tabs
- Quest and NPC windows: the text on Cancel, Continue and Goodbye is no longer drawn twice
- Gamepad: with the Old bronze skin the window in focus has its gold glow again; the bronze edge covered it

## 0.3.0 (2026-12-30)

### Added
- Skins: how your HUD is drawn is now a choice, on the General page. Old bronze is the new default; Simple is the look you know, one click away. Old bronze puts dark iron and worn bronze around the unit frames, cast bars, the breath bar and the action buttons, a thin iron rim around party and raid tiles, buffs and debuffs, items, panels and tooltips, a frame on your target's nameplate and a thin rim on the others, and bronze corners on windows. Quests, NPC dialogue and your stats are on dark parchment, the bronze corners of the action buttons and unit frames differ from one to the next, and their iron is worn. With a gamepad too, its action buttons included. Close the game and start it again after this update, or the new pictures are missing
- Fonts, on the General page: Alegreya Sans for titles and large text with Inter for the rest, or one of the two for everything. Both together is the default, and any choice goes with any skin
- A new first setup that shows you around: chapters down the side, the skin and fonts on one page with a picture of both together, a picture and a switch for each part of Shards, and a page that teaches click casting with two frames to try it on. In a hurry: "Quick start" asks only for the look and your role. Open it again with "Set up again" on the General page
- Emotes, macros and the language you speak are back in the chat: a smile at its top right, beside the copy button and the eye, opens them. Emotes with icons, the rest of the game's emotes as commands, and a second tab for the ones your character says aloud ("heal me", "charge", "for the Horde"). It can be turned off under Chat
- Eight more quick emotes with icons of their own: chicken, train, kiss, applaud, flex, roar, bow and salute
- Emotes with a gamepad: a smile beside Space on the chat's keyboard opens a page of them; X changes to the voice emotes, B goes back to the letters. Macros open from there too
- Chat: typing the start of an emote offers the rest, "/da" gives /dance
- A new inspect window, in the look of the character window: the other player's items by name around their model, what their gear adds up to beside yours, their talent trees side by side on a page of their own, honor and guild. Click an item to see it against the one you wear. With a gamepad: A compares, the D-pad picks the tabs down the side and walks the talents, B goes back; on a handheld the side panel opens with LB / RB. It can be turned off under Interface
- Bank: the bag slots you buy can be used. The bag button at the top of the bank shows them all, with a lock on those not bought yet: drag a bag onto a slot to put it in, drag it off to take it out. Swapping a bag that holds items moves them to free slots in the bank first. Click a bag to see only its items. With a gamepad: pick a bag up with A and place it on the slot, Y takes one out
- A new friends window: friends in the game are cards with their class, level and place and buttons to whisper and invite, everyone else is one line each, in groups you can fold. The tabs are at the top: friends, recent allies, requests, groups to join and raid. Search finds BattleTags, characters, places and your notes. Right-click someone for everything else. With a gamepad: A invites, X whispers, Y makes a favorite, LB / RB change the tab. It can be turned off under Blizzard Windows
- Fishing: cast it without a pole on and the best pole from your bags goes on, press again to cast. Your weapons return to the hands they were in after a pause (30 seconds, you choose), on a mount, and when you target an enemy or are attacked. Attacked with the bobber in the water, one click on the weapons button does it, or a key you give it in the key bindings. It can be turned off under Items

### Changed
- Character window with a gamepad: the same keys as in Professions. The D-pad picks the tabs down the side (A or right opens one, left comes back to them), LB / RB change the tabs inside a page: stats, sets and titles, or the filters of Reputation and Skills. On a handheld LB / RB open the side panel
- The red "Out of range", "Not enough rage" and "not ready yet" messages no longer show, and the voice that says them is quiet. To have them back: Combat Text, "Hide "can't use that yet""
- Cast bars: a soft glow follows the end of the bar in place of the moving light, and the bar lights up once when the cast succeeds
- The game menu: its buttons are narrower than the window, with space around them
- Character and inspect windows: a soft shadow behind the character in place of the grey plate
- Text in windows, lists and tooltips is a little larger (not on a handheld), most of all in the reputation and skills lists; the quest list on the screen too
- The quest list on the map: its filters and a quest's buttons share the width evenly and no longer overlap, and Abandon is a button like the others, with red text
- The professions window is larger, with more room between its parts: more recipes at once, longer names, a wider search. On a handheld it stays as it was
- Nameplates: after your debuffs an enemy's plate shows only its short buffs, a minute or less (shields, cooldowns), so hour-long ones no longer fill the row. "Enemy buffs" under Nameplates has the choice: None, Short, Removable or All

### Fixed
- Changing the UI scale with the settings, a quest or the character window open no longer leaves text sticking out of its row
- Quest window: Continue is no longer written twice while you can't hand the quest in yet
- Nameplates: "Enemy buffs: Removable" shows only the buffs you can remove, also in a fight; before, it showed them all. Debuffs of yours that the game keeps for nameplates only are shown too
- The first setup reloads the UI again when you finish it with the mouse ("Reload and play", "Arrange frames"); the game refused it and asked you to type /reload
- Opening professions, the character window or another menu window while the spellbook is open works: the spellbook closes and the new window stays. Before, the new window could close at once
- Less work for your computer in groups, raids and big fights: group tiles, unit frames, nameplates and action buttons redraw only the part that changed (health, threat, a cooldown), buff reminders and the quest tracker no longer wake up when nothing about them changed, plain health and power bars no longer run a hidden effect, and a closed merchant window no longer redraws on every bag change
- Less work for your computer in windows and lists too: bags, professions, the quest list, the map's quest panel, chat and the settings redraw only what changed, and with a gamepad Shards no longer keeps checking sticks, keys and hints while you are out in the world
- Without the game's Gamepad UI none of the gamepad code is loaded any more: it is a part of its own, `Shards_Gamepad`. After this update close the game and start it again: a /reload doesn't find the new folder
- Settings: the search waits until you pause typing, and the sliders for interface scale and hover darkness take effect when you stop moving them, so they no longer stutter
- The role "From talents" (stats and gear verdicts, buff reminders) follows the talent tree with the most points again; before, it always gave the class's first choice
- The game menu opened in a fight no longer shows "Interface action failed", and "Shards UI" in it can't press another button by mistake: the settings open when you close the menu
- Professions: items in the shopping list and among the reagents beside the recipes show their tooltip and can be linked in chat
- Enemy plates in dungeons and raids (Group Mode) go back to your own setting when you leave, also after a /reload inside
- Casts that can't be interrupted show it again on your target, your focus and nameplates: grey bar, and the words "can't interrupt" on the cast bar. Before, every cast of another unit looked interruptible
- "Low health" works on real units, not only in the preview: below the limit the health bar, its text and the ring turn red
- Health text "Missing" shows the missing health instead of percent, and nothing at full health
- Character window, Honor: the number beside the day's kills is called what it is, dishonorable kills; it was shown as honor
- Character window: a tank's Defense shows its number again
- Mail: the items in an open letter show their rarity, and the list of letters follows at once when you open or close one
- Interface scale: choosing one in Shards no longer switches itself off when the game's "Use UI Scale" was off

## 0.2.4 (2026-12-28)

### Added
- Professions: the All page shows each profession's spells (Fishing, Basic Campfire, Find Minerals...). Drag one to your action bar; with a gamepad, move to it and press X to put it on the gamepad bar. The spellbook lists them too, under Professions

### Changed
- Gamepad: a new professions window. It opens on the list, and the recipe in focus is previewed beside it: what it makes, its stats and the reagents. A opens the recipe, where left / right set how many to make. The buttons are gone: X creates, holding X creates all you can, Y adds to the queue. The queue is now beside the filters over the list, LB / RB go through them; the professions on the left are chosen with the D-pad (left from the list, then A or right to go into one)
- Handheld: the bags and the bank have bigger item slots, with smaller marks on them ("BoE", counts, item level, upgrade arrow)

### Fixed
- Gamepad: the list of recipes in the professions window scrolls with the D-pad and the sticks
- Bags: the hint in the search field no longer runs past its edge
- Character window: Equip on an item from your bags works again, with the mouse and with a gamepad
- Gamepad: bags opened during a fight take the focus and close with B; before, they stayed on the screen out of reach until the fight ended. Items can be looked at, moved and destroyed there; using or equipping one from the bags has to wait for the end of the fight. The focus button goes between the game and any Shards window opened in a fight, the loot window too

## 0.2.3 (2026-12-28)

### Added
- Graphics Tweaks (experimental, off until you turn it on under Interface): presets for grass, shadows, weather and view distance beyond the game's own sliders. Your own graphics settings are saved before anything changes and come back with Off, when the module is off, and at every logout
- Gamepad: the chat keyboard has a row of channels over the letters: Say, Party, Raid, Guild, a reply to the last whisper and your channels, one press each; More has the rest. A "/" key for commands is beside Space
- Gamepad: a Nameplates section in the settings: how far plates reach, when they show, pets and minor mobs, and the game's own names over NPCs, enemies and friendly players

### Changed
- Handheld: the quest list starts right under the minimap and is a little narrower
- Handheld: the loot window has smaller icons and more room between an item's name and its details
- Handheld: your target's target lines up with the left edge of the target frame (with the party as a row it stays on the right, clear of the row)
- Handheld: the missing buffs sit right under the experience bar, their warning line under the icons; the breath bar moved down a little to make room
- Gamepad: an item's tooltip in the bags and the bank opens beside the window, as in the character window, instead of over the items
- Gamepad: the game's Edit Mode no longer shows boxes for what Shards draws (bars, chat, unit frames, damage meter, loot), nor the game's own focus and boss frames

### Fixed
- Chat: the text no longer slips out of its panel near a corner of the screen, most visible on a handheld
- Gamepad: opening the game's Edit Mode no longer changes the size of the chat
- Chat: a repeated message now replaces the earlier line and shows a count (×2, ×3); before, the earlier lines stayed. It also no longer causes an error when the window holds messages the game keeps secret

## 0.2.2 (2026-12-27)

### Added
- First setup: a Tooltips step: whether other players have a tooltip in cities, and which units go without one in combat. With a gamepad these are in the settings too, under Combat
- Bags: on a rogue, poisons and what they are made of (Deathweed, dusts, essences, vials), Flash Powder, Blinding Powder, Thieves' Tools and Thistle Tea have a section of their own
- Top menu: a Performance button turns a small window on and off: frame rate, latency, traffic, memory, and which addons take the most time. It stays open while you play; drag it by its title

### Changed
- Group frames: the Tank and Damage setups show mana bars in a party; raids stay without them
- Tooltips: other players have one in capitals too; "Other players" in the Tooltips settings hides them there again
- Nameplates: what shows over friendly players and NPCs is set in the game's own options only. Shards no longer has switches for it, in the settings or the first setup, and no longer changes it on the first run
- Item comparison: the stats that change are in two columns, one per line: what you gain on the left, what you lose on the right
- Combat text: the game's own damage and experience numbers are smaller out of the box; "Size" in the Combat Text settings changes it
- Top menu: no separate world map button; the quest log opens the same window
- Lists that drop down in Blizzard's windows (map filters, zones, right-click menus) look like Shards' own: flat, a check mark on what is on
- The check mark in every list is bright gold instead of dark brown, so you can see it

### Fixed
- Quests, NPC dialogue and books: the Forever Rosetta Stone addon's translation beside the window looks like the window: no torn parchment, the text in its full width
- Tooltips: the game's own tooltip (white text, no background) no longer flashes for a moment when the mouse leaves a player or a creature
- Tooltips and other panels: no more error when the game keeps a panel's size secret, as it can in a fight
- Trainer: reagents you have never seen get their icon instead of a red question mark
- Trainer: a long list of reagents scrolls instead of running over the Train buttons
- Less memory and less work in a fight: nameplates, unit frames, action bars, the quest list and the damage meter no longer redo or rebuild what did not change
- Nameplates: the game's plates and names over friendly players keep their own size; before, Shards made them narrower and long names could be cut
- Top menu: the game menu button works
- Action bars: the game's own menu and bag buttons, hidden behind the bottom bar, no longer show tooltips or open windows
- Character window: a poison, stone or armor kit used from the action bar opens it without an error
- World map: no stray cross beside the eye button (it reset the map filters)

## 0.2.1 (2026-12-27)

Mostly fixes, and a better time with a gamepad or a handheld.

### Added
- Nameplates: one choice for friendly players (only names, the game's own plates, or nothing), in the settings and the first setup. It is the game's own switch, so its options and Shards always agree
- Unit frames: "Points" as a choice for the health text of every frame
- Bags: "Small sections share a row", for one column of categories
- Gamepad: with no window open, the focus button goes to the loot feed, then to the quest list, then back to the game. In the feed you can go through the items and change the filter; in the quest list A shows a quest on the map, X points the way, Y has the rest (pin, stop tracking, share, abandon)
- Gamepad: "Health numbers" in the settings and the first setup: percent, points or both, on your own frame and your target's
- Handheld: your target's target, a small frame under the target's cast bar

### Changed
- Item comparison is new: one block for each place an item can go to (both rings, main hand and off hand), with what you wear there, one word (Better, Worse, About the same) and only the stats that change. No more percentages, also in loot, quest rewards and the character window
- Item card: one short line under the name, such as "Finger, item level 38"
- Nameplates: out of the box friendly players have only names, enemies have Shards' plates
- The first setup asks before it closes, closes every other window when it opens, and always ends with a reload; "Arrange frames" opens Edit Mode after it
- Quest Tracker: "Hide Questie's tracker" is in the settings only when Questie is on, and in the gamepad's settings too
- Gamepad: A takes a quest all the way: it accepts, continues and completes. With a reward to choose, the first A picks it and the next one completes the quest
- Gamepad: the window in focus is always on top of the others
- Gamepad: the bags and the character window close when you put a poison, a stone or an enchant on something, so you see the cast
- Gamepad: while you put a spell or an item on the action bar, the open window goes faint, so only the bar stands out
- Gamepad: bigger button pictures in hint bars, tooltips and beside tabs
- Handheld: the character window opens narrow, with only your gear; X opens the stats beside it and B closes them
- Handheld: bag categories are in one column that scrolls, and leave more of the game in view
- Handheld: the chat in the corner is a little wider

### Fixed
- The game's own Edit Mode should no longer be blocked by Shards when it opens
- The first setup scrolls when a step is taller than its window; before, the lower rows ran out of it
- "Hide Questie's tracker" now hides it; before, Questie's list could still show up after login
- Tooltips: with the MultiLanguage addon set to the game's own language, a second box no longer repeats a creature's name
- Emotes: the button and its picker no longer end up under the action bars after a change of the UI scale or a bar's size
- Professions: no more error when the mouse passes over an "Open" button on the All page
- Gamepad: potions, poisons and other items from the bags can be put on the action bar; before, it said there was nothing to move
- Gamepad: questions such as "Switch to the Monitor size?" take the focus when they open, so you can answer them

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

# Questions and answers

Something missing here? [Ask](https://github.com/CheckSanity/shards-ui/issues/new/choose).

[Turning parts off](#turning-parts-off) · [Other addons](#other-addons) · [Settings and layout](#settings-and-layout) ·
[Frames and fighting](#frames-and-fighting) · [Bags and items](#bags-and-items) · [Windows, quests and chat](#windows-quests-and-chat) ·
[Gamepad and handheld](#gamepad-and-handheld) · [Install, update, remove](#install-update-remove)

## Turning parts off

### How do I turn off a part I don't like?

Type `/shards`. The **Home** page lists every module with its switch. Turn one off, press **Apply**, and after the reload the game's own is back.
With a gamepad the switches are in the settings under Modules.

By command: `/shards modules` lists them, `/shards disable loot` and `/shards enable loot` switch one.

### Can I see Blizzard's window without turning anything off?

Yes, in **Professions, Spellbook, Trainer, Character** and **Inspect**. The icon beside the close button switches to Blizzard's window and back at once,
without a reload. With a gamepad, click the left stick. In a fight it waits until the fight ends, and the next time you open the window it is ours again.
(In versions after 0.3.2.)

The other windows have only the switch of their module.

### Which module is it?

| You want back the game's own... | Turn off |
|---|---|
| player, target, focus and pet frames | Unit Frames |
| party and raid frames | Group Frames |
| action bars | Action Bars (with a gamepad: Gamepad Bars) |
| buffs by the minimap | Auras |
| menu buttons, experience bar | Top Strip |
| bags and bank | Bags |
| loot window and rolls | Loot |
| item tooltips | Item Tooltips |
| tooltips of players, NPCs and objects | Tooltips |
| quest list on the screen | Quest Tracker |
| quest and dialogue windows | Quest Windows |
| friends window, talents, game menu, books, popups | Blizzard Windows: it has a switch for each |

### Do parts that are off still cost anything?

No. Their code doesn't run, and a group of modules that are all off isn't even loaded.

## Other addons

### Which addons does Shards work with?

These have something made for them in Shards:

| Addon | What happens |
|---|---|
| **Questie** | Its map icons and tooltips stay, and our quest lists say who to hand a quest in to. To have one quest list and not two: Quest Tracker > Hide Questie's tracker |
| **ForeverRecipes** | Works in Blizzard's professions window: switch to it with the icon beside the close button (after 0.3.2) |
| **Forever Rosetta Stone** | Its translations of quests, dialogue and books stand beside our windows, in the same look |
| **MultiLanguage** | Its quest translation stands beside our quest window, in the same look |
| **TomTom** | Keeps `/way`. Without it `/way 45 62` is ours and sets the game's map pin |
| **Addons with a minimap button** | The buttons are gathered behind the three dots at the minimap. To leave them on the map: Minimap > Gather in a tray |

The world map stays Blizzard's under our look, so pins from addons such as HandyNotes still show.
BugSack and other error catchers still get every error.

Anything else may work too; we just haven't made something for it. Tell us if it doesn't.

### I already have an addon for bags, bars, nameplates...

Keep the one you like and turn off our module for it. Two addons that replace the same thing get in each other's way. The same goes for another full UI: use one of
them, or switch off what overlaps.

### An addon adds something to a Blizzard window, and I can't see it

Our window covers Blizzard's. In the five windows [named above](#can-i-see-blizzards-window-without-turning-anything-off), switch to Blizzard's. Elsewhere turn off the module.

### Does my click casting addon work on your party frames?

No. Our frames have click casting of their own. To use another addon for it, turn off Group Frames and Click Casting.

## Settings and layout

### How do I move or resize things?

`/shards move`, or **Edit layout** in the settings. Drag a frame to move it, click it for its size and look. `/shards reset all` puts every frame back in its place.

Windows such as the character window or the merchant open in a row at the top left and can't be dragged. Bags and the loot window can, by their title.

### Everything is too small, or too large

Settings > General > UI scale. With a gamepad, pick your screen size there first.

### How do I get the plain look?

Settings > General > Skin > Simple. Fonts are chosen there too.

### Why do chat, quests and my frame fade?

They are quiet while nothing happens. Each has "Fade when idle" on its page; the eye button on a panel keeps that one visible. How faint and how soon:
Settings > General > Fade.

### Can my characters share settings? Can I send mine to a friend?

Yes to both. In Settings > Profiles, characters on the same profile share everything but their click casting, role and buff reminders. Export gives you a text to copy, and
Import takes one.

### How do I see the first questions again?

`/shards setup`.

## Frames and fighting

### Can the party be a row and not a column?

Group Frames > Layout. The Healer, Tank and Damage setups on that page change several options at once. The raid has its own place and order.

### How do I set up click casting?

Settings > Click Casting. Click a slot to pick a spell, or drag one from the spellbook. It works on party and raid frames; your own, target, focus and pet frames are a
choice on the same page. Left click still targets and right click opens the menu until you put something else there. Mouse and keyboard only.

### I can't drag a spell off my bar

Hold Shift while you drag, or turn off Action Bars > Lock buttons.

### Where are "Out of range" and "Not enough mana"?

Hidden, with the voice. To have them back: Combat Text > Hide "can't use that yet".

### The damage meter shows nothing

It shows the game's own numbers, so the game's meter must be on: Damage Meter > Show the damage meter. Damage, healing, interrupts and more are behind the chip on its line.

### How do I silence a buff reminder?

Remove it from the list on the Buff Reminders page, or hide it there with its eye. "Quiet in" on the same page names the places where none show.

### Why do enemies show only some of their buffs?

Only short ones show, so the plate stays readable. Nameplates > Enemy buffs has None, Short, Removable and All.

## Bags and items

### Just give me the game's bags back

`/shards bags blizzard`, and `/shards bags shards` to return. Or turn off Bags in the settings.

### I don't see my other character's items

Shards knows what it has seen: log in once with that character, and open its bank once.

### What does Shards sell or spend by itself?

Unless you chose otherwise in the first setup, at a merchant it sells grey items and repairs with your own gold. Both are under Vendor: Off or Ask for selling, Off for
repairs, and a list of grey items to keep. It also loots everything at once: Loot > Fast loot.

### How do I see Blizzard's item tooltip?

Hold Shift. For good: Item Tooltips > Shards item card.

### The "upgrade" verdict is wrong for me

It follows your role. Check Item Tooltips > Score gear for. It is a guide from the stats: the worth of a special effect is for you to judge.

### What does Fishing do with my weapons?

Cast Fishing and your best pole goes on. After a pause, on a mount or for a fight your weapons go back. If you are attacked with the bobber out, the game wants one click
from you: the weapons button, or a key for it in Key Bindings > AddOns.

## Windows, quests and chat

### Can quests be accepted and handed in by themselves?

Yes, but it is off at first: Quest Windows. Holding Shift stops it for one NPC, and with several rewards you always choose.

### Opening one window closes the other

Top Strip > One window at a time. A merchant, a trainer and your bags stay open beside it anyway.

### Where are the menu buttons?

Point at the strip at the top of the screen. Top Strip > Menu row can keep them there.

### How do I update old spell ranks on my bars?

Spellbook > Old ranks > Update bars.

### What is Graphics Tweaks?

Presets for grass, shadows, weather and view distance beyond the game's sliders. Experimental, and off until you turn it on. Your own graphics settings come back when it goes off.

### Is Shards translated?

Not yet: its own words are in English. Spells, items and quests are in your game's language. For quests in Russian there is Settings > General > Reading font > Golos.

## Gamepad and handheld

### How do I turn on gamepad support?

Turn on **Gamepad UI** in the game's Options > Gamepad and reload when asked. Without it you get the mouse and keyboard version, even with a controller plugged in.

### Why are there fewer settings, and why can't I move frames?

With a gamepad the layout is fixed, with one for each screen size: `/shards size monitor`, `laptop` or `handheld`. Your mouse and keyboard layout is kept for when you go back.

### My windows close when a fight starts

On purpose: in a fight the buttons must reach your spells. You can open your bags again during it.

### Where are the emotes and the keyboard?

Both are in the chat. The smile beside Space opens the emotes.

## Install, update, remove

### Which version of the game is it for?

The **Forever** client (interface 16001). Retail and other Classic versions are not supported yet.

### After an update something is missing or looks broken

Close the game and start it again. New files aren't found by `/reload`. Updating by hand, replace all the `Shards...` folders together.

### How do I remove Shards cleanly?

Type `/shards wipe` first and confirm. It puts the game's settings back and deletes everything Shards saved, for every character. Then log out and delete the `Shards` and `Shards_...`
folders, or uninstall in your addon app. Removed without that, some game settings may stay as Shards set them.

### I found a bug

Try it with your other addons off, then [report it](https://github.com/CheckSanity/shards-ui/issues/new/choose) with what `/shards errors` says.
[What to write](README.md#something-is-broken).

<!-- The pictures: a "shot" comment names a screenshot; `node scripts/store-art.js shots` puts it under the comment once it is taken. -->
![Shards UI](store/art/banner.png)

# Shards UI

**Shards UI replaces the interface of World of Warcraft, and much of what you would otherwise install one by one is already in it:**
sorted bags, the banks of your other characters, click casting, gear comparison, nameplates, a crafting queue, fishing and more. It all shares one look and works with a
mouse, a gamepad or a handheld. Any part can be switched off, and the game's own comes back.

[Install](#install) · [What it does](#what-it-does) · [Gamepad and handheld](#gamepad-and-handheld) ·
[Questions and answers](FAQ.md) · [Report a problem](#something-is-broken) · [Help out](#help-the-project) · [What changed](CHANGELOG.md)

> [!NOTE]
> For the **Forever** client (interface 16001). Retail and other Classic versions are not supported yet.
> This is an early version: expect rough edges, and please tell us about them.

<!-- shot: desktop-party | Shards UI in a five-player group -->
![Shards UI in a five-player group](store/shots/01-desktop-party.jpg)

## What it does

### Choose how it looks

Two skins: Old bronze, with worn metal around bars and buttons, and Simple, flat and plain. Three sets of fonts go with either.

<!-- shot: skins | The two skins side by side -->
![The two skins side by side](store/shots/02-skins.jpg)

### Arrange it your way

Five action bar layouts, with drawers for what you rarely press. The party as a column or a row above your bars, the raid at the side or in the
middle. Move any frame in Edit Mode. Your spells and key bindings carry over.

<!-- shot: bars | The five action bar layouts -->
![The five action bar layouts](store/shots/03-bars.jpg)
<!-- shot: groups | Party and raid in different places -->
![Party and raid in different places](store/shots/05-groups.jpg)

### Click casting

Cast on a party member by clicking their frame: mouse buttons, the wheel or keys of your choice, with Shift, Ctrl and Alt. It uses your highest rank
unless you pick one. Priests, druids, paladins and shamans can start from a suggested set.

<!-- shot: clickcast | The click casting page -->
![The click casting page](store/shots/04-clickcast.png)

### Bags, banks and all your characters

One window sorted by category, with search such as `boe`, `epic+` or `ilvl>60`. Look into your bank and your other characters' bags from anywhere. An
item's tooltip says how many you have and who has them.

<!-- shot: bags | Bags, sorted by category -->
![Bags, sorted by category](store/shots/06-bags.png)
<!-- shot: characters | All your characters and their gold -->
![All your characters and their gold](store/shots/07-characters.png)

### Is it better than mine?

Gear is compared with what you wear, slot by slot, for your class and role: in tooltips, loot, rolls, quest rewards and the character window.

<!-- shot: itemtip | The verdict in an item's tooltip -->
![The verdict in an item's tooltip](store/shots/08-itemtip.png)

### Character and inspect

Your items by name, with what needs repair and what has something better in your bags. Inspect someone and their gear and talents open in
the same window, beside your own numbers.

<!-- shot: character | The character window -->
![The character window](store/shots/13-character.png)

### Professions

All of them in one window. Queue what you want to make, and the shopping list follows you to merchants and the Auction House.

<!-- shot: professions | Professions and the crafting queue -->
![Professions and the crafting queue](store/shots/12-professions.png)

### Map and quests

Your quests and the page of each one are beside the map. The tracker on the screen puts the nearest quest first.

<!-- shot: map | The world map with the quest list -->
![The world map with the quest list](store/shots/14-map.jpg)

### Buff reminders

Missing buffs, forms, poisons, pet and reagents show as icons. Click one to cast it.

<!-- shot: buffs | Buff reminders -->
![Buff reminders](store/shots/15-buffs.png)

### And the rest

- **Frames:** player, target, focus, pet, party and raid, with incoming heals and debuffs you can remove; cast bars, breath bar, your buffs
- **Fighting:** nameplates, a damage meter, combat text, stance, pet and totem bars, a hawk tracker for hunters
- **Items:** a loot feed and compact roll cards, fast looting, junk selling and repair, merchants on one list, a mailbox with previews
- **Fishing:** cast it and your best pole goes on; stop, and your weapons return
- **Spells:** a spellbook on one list, with what is missing from your bars or still on an old rank; trainers with what it all costs
- **Chat and people:** short channel tags, mentions, links and copying, speech bubbles, emotes with icons, a friends window
- **The rest:** minimap, tooltips, quest and dialogue windows, a strip at the top with your experience and the game menu, settings you can export and import

### Only what you like

Every part has its own switch on the Home page of `/shards`. Turn one off and, after a reload, the game's own comes back. Parts you don't use aren't loaded.
The HUD can fade while nothing is going on, or stay as it is.

Professions, spellbook, trainer, character and inspect need no reload: an icon beside the close button switches to Blizzard's window and back.

<!-- shot: setup | The first setup -->
![The first setup](store/shots/22-setup.png)

## Gamepad and handheld

Turn on the game's own **Gamepad UI** (Options > Gamepad) and Shards UI changes with it: gamepad bars and rings, windows you walk
with the D-pad, hints for the buttons, letters on the screen for the chat. **A** acts, **B** goes back. Pick your screen size (monitor, laptop or handheld) and each has
sizes made for it.

<!-- shot: handheld-party | Shards UI on a handheld -->
![Shards UI on a handheld](store/shots/09-handheld-party.png)
<!-- shot: handheld-bank | Bags and bank on a handheld -->
![Bags and bank on a handheld](store/shots/10-handheld-bank.png)
<!-- shot: handheld-chat | Writing in the chat with the on-screen keyboard -->
![Writing in the chat with the on-screen keyboard](store/shots/11-handheld-chat.png)

## Works with other addons

Made to fit: **Questie**, **ForeverRecipes**, **Forever Rosetta Stone**, **MultiLanguage** and **TomTom**. Minimap buttons of other addons are gathered in one place,
and their pins stay on the world map. [What happens with each](FAQ.md#which-addons-does-shards-work-with)

Have a favourite for bags, bars or nameplates? Keep it and [turn off our part](FAQ.md#turning-parts-off).

## Install

1. Download the newest zip from [Releases](https://github.com/CheckSanity/shards-ui/releases).
2. Unpack it into `World of Warcraft\_forever_\Interface\AddOns`. You get `Shards` and several `Shards_...` folders: keep them all.
3. Start the game, log in and answer a few short questions.

Using another full UI addon? Turn one of them off, or switch off the parts that overlap.

| Command | What it does |
|---|---|
| `/shards` | Settings |
| `/shards setup` | The first questions again |
| `/shards move` | Arrange the frames (mouse and keyboard) |
| `/shards size` | With a gamepad: show or pick the screen size |
| `/shards reset all` | Every frame back to its place (mouse and keyboard) |
| `/shards errors` | What went wrong, for a report |
| `/shards help` | Every command |

## Something is broken

Is it a question and not a bug? Look in [Questions and answers](FAQ.md) first.

1. Type `/reload`. If it is still there, turn your other addons off and try once more.
2. Look whether [someone reported it already](https://github.com/CheckSanity/shards-ui/issues). If so, add what you know there.
3. If not, [open a report](https://github.com/CheckSanity/shards-ui/issues/new/choose). The form asks for what we need:
   - what you did, what happened, what you expected
   - mouse, gamepad or handheld
   - the version (first line of `/shards help`) and what `/shards errors` says
   - a screenshot, if there is something to see. Mind other players' names and your chat

"The bags don't open at the mailbox after a fight, with a gamepad" can be fixed. "Bags are broken" can't.

Something in your way right now? Switch that part off in `/shards`: the rest keeps working.

## Help the project

You don't need to write code.

- **Play and report.** Classes, levels and group sizes we don't play ourselves find the most
- **Try it on a real handheld or an unusual controller** and say what is too small, too far or missing
- **Suggest something.** [Start with what gets in your way](https://github.com/CheckSanity/shards-ui/issues/new/choose), not only with the solution
- **Help others** in the [issues](https://github.com/CheckSanity/shards-ui/issues): confirm a bug, narrow it down
- **Write code or documentation.** [CONTRIBUTING.md](CONTRIBUTING.md) has the setup, the rules and the checks;
  [docs/PLAN.md](docs/PLAN.md) is what is left to do

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md). In short (the licence itself is what counts):

- **Yes:** use it, change it, share it, build your own addon on it, for free
- **Always:** pass on the licence and its "Required Notice" lines, which name Shards UI and its author. Please also link to this page where
  people find your version
- **Not without our agreement:** selling it, putting it or parts of it behind a payment, or using it commercially in any other way.
  [Ask first](https://github.com/CheckSanity/shards-ui/issues/new/choose)

## Thanks

Text is set in [Inter](https://github.com/rsms/inter), Golos Text and Alegreya Sans, all under the SIL Open Font License.

Shards UI is a fan project, not made or endorsed by Blizzard Entertainment.

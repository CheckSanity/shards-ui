<!-- The pictures: a "shot" comment names a screenshot; `node scripts/store-art.js shots` puts it under the comment once it is taken. -->
![Shards UI](store/art/banner.png)

# Shards UI

**One calm interface for World of Warcraft.** Frames, bars, bags, chat, quests and windows share one look, fade when nothing is
going on, and work with a mouse, a gamepad or a handheld. One download, no other addons needed.

[Install](#install) · [What it does](#what-it-does) · [Gamepad and handheld](#gamepad-and-handheld) ·
[Report a problem](#something-is-broken) · [Help out](#help-the-project) · [What changed](CHANGELOG.md)

> [!NOTE]
> For the **Forever** client (interface 16001). Retail and other Classic versions are not supported yet.
> This is an early version: expect rough edges, and please tell us about them.

<!-- shot: desktop-party | Shards UI in a five-player group -->
![Shards UI in a five-player group](store/shots/01-desktop-party.jpg)

## What it does

### Fighting

- Player, target, focus, pet, party and raid frames, with incoming heals and debuffs you can remove
- Click casting on group frames: mouse buttons, wheel, Shift, Ctrl and Alt
- Action bars in five layouts, with drawers for what you rarely press. Your spells and key bindings carry over
- Nameplates, cast bars, combat text, a damage meter and reminders for missing buffs

<!-- shot: desktop-raid | Raid frames for 20 players and the damage meter -->
![Raid frames for 20 players and the damage meter](store/shots/03-desktop-raid.jpg)
<!-- shot: desktop-plates | Nameplates: the target stands out -->
![Nameplates: the target stands out](store/shots/10-desktop-plates.png)

### Items

- One bag window sorted by category, with search such as `boe`, `epic+` or `ilvl>60`
- Your bank and your other characters' bags, to look at from anywhere
- Item tooltips that say whether something is an upgrade for you
- A loot feed, compact roll cards, junk selling and repair

<!-- shot: desktop-bags | The bag window, sorted by category -->
![The bag window, sorted by category](store/shots/07-desktop-bags.jpg)
<!-- shot: desktop-loot | The loot feed and roll cards -->
![The loot feed and roll cards](store/shots/11-desktop-loot.png)

### Quests, spells and professions

- Quest windows, a tracker that puts the nearest quest first, and a world map with your quests beside it
- Every spell on one list, with what is missing from your bars or still on an old rank
- All professions in one window, with a crafting queue and its shopping list

<!-- shot: desktop-map | The world map with the quest list -->
<!-- shot: desktop-spellbook | The spellbook -->
<!-- shot: desktop-professions | Professions and the crafting queue -->

### Quiet when you are

Chat, quest list, loot, meter and your own frame fade after a few seconds of nothing, and come back when you need them. Or
switch the fading off.

<!-- shot: desktop-quiet | The same screen when nothing is going on -->
![The same screen when nothing is going on](store/shots/04-desktop-quiet.jpg)

### Only what you like

Every part has its own switch. Turn one off and the game's own comes back. Parts you don't use aren't loaded.

<!-- shot: desktop-settings | The settings window -->
![The settings window](store/shots/15-desktop-settings.jpg)

## Gamepad and handheld

Turn on the game's own **Gamepad UI** (Options > Gamepad) and Shards UI changes with it: gamepad bars and rings, windows you walk
with the D-pad, hints for the buttons. **A** acts, **B** goes back. Pick your screen size (monitor, laptop or handheld) and
each has sizes made for it.

<!-- shot: handheld-party | Shards UI on a handheld -->
![Shards UI on a handheld](store/shots/02-handheld-party.png)
<!-- shot: handheld-bags | Bags on a handheld -->
![Bags on a handheld](store/shots/05-handheld-bags.png)
<!-- shot: handheld-chat | Writing in the chat with the on-screen keyboard -->
![Writing in the chat with the on-screen keyboard](store/shots/06-handheld-chat.png)
<!-- shot: handheld-wheel | The menu wheel -->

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

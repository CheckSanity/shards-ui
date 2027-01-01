# Spellbook — design

Built (`Shards_Interface/Spellbook/`). Not a reskin: Blizzard's book is laid out in two fixed pages of parchment entries, and
dressing it left a half-empty, unreadable window.

## 1. API on this client (`_forever_`, 16001)

What the repo has already confirmed (`docs/GROUP_FRAMES.md` 6; `ClickCasting.lua`,
`MissingBuffs.lua`):

| API | State | Use |
|---|---|---|
| `C_SpellBook.GetNumSpellBookSkillLines`, `GetSpellBookSkillLineInfo(l)` | ✅ used | lines: `name`, `itemIndexOffset`, `numSpellBookItems` |
| `C_SpellBook.GetSpellBookItemName(i, bank)` | ✅ used | name + rank text ("Rank 4"); 46 of 53 entries ranked |
| `C_SpellBook.GetSpellBookItemInfo(i, bank)` | ✅ used | `spellID` / `actionID`, `itemType`, `isPassive` |
| `C_Spell.GetSpellInfo(name)` | ✅ | a name gives the **highest rank you know** |
| `C_Spell.GetSpellTexture`, `GetSpellSubtext` | ✅ used | icon, "Rank 2" for an ID |
| `GetActionInfo(slot)` | ✅ used (ActionBars) | which spell each action slot holds |
| `PickupAction` / `PlaceAction` | ✅, **protected in combat** | moving actions |
| `SecureActionButtonTemplate` `type=spell` | ✅ (action bars, click casting) | casting from our buttons |
| `GameTooltip:SetSpellByID` | ✅ used | the game's own spell tooltip |
| `GetSpellInfo`, `GetSpellBookItemName`, `GetNumSpellTabs`, `GetSpellSubtext` (old globals) | ❌ missing | everything goes through `C_Spell` / `C_SpellBook` |

Confirmed by `/shards spellbook` (2026-12-13, hunter: 4 lines, 44 spells / 74 ranks, 7 passive,
6 not on bars, 3 with an old rank on bars):

- ✅ `C_SpellBook.PickupSpellBookItem`, `C_Spell.PickupSpell`: drag a spell or a given rank to the bars
- ✅ `C_Spell.GetSpellDescription`: available; the spell's tooltip already shows it
- ✅ `C_Spell.GetSpellLink`: Shift-click links in chat
- ✅ `C_SpellBook.GetSpellBookItemLevelLearned`, `Enum.SpellBookItemType.FutureSpell` exist, **but the
  book lists no future spells** (0 upcoming at this level): the Upcoming chip stays hidden. Spells to
  come would have to come from trainer data (Trainer module) instead.
- ✅ `C_SpellBook.HasPetSpells`: the pet's spells are reachable (Pet bank): their own **Pet** tab (chip, shown
  with a pet out; back to All when it goes), headed "Pet: <name>", kept out of the other tabs (commands like Attack / Follow left out); "on bars" means the pet bar (`GetPetActionInfo`); cast by name
- Secret values: none expected in the book (names, IDs, ranks are plain). Cooldowns could be secret:
  the list doesn't show them.

### Constraints that shape the design

- **The window stays Blizzard's.** `PlayerSpellsFrame` is the UI panel the game opens and closes
  (key binding, micro button, Escape, in combat). Opening or closing it from our code taints it
  (`Strip.lua`: its OnHide is then blocked in combat). So, as Character and Trainer do, Blizzard's
  frame stays, its title row gets the kit, and our content covers the book below it.
- **Casting needs secure buttons.** The icon in each row is a `SecureActionButtonTemplate`
  (`type = spell`, `spell = <ID>`). Attributes, showing / hiding and anchoring them are blocked in
  combat, so **the list freezes in combat**: the page you have open keeps working (click to cast),
  search, chips and scrolling apply when the fight ends (a line in the footer says so).
- **The Blizzard addon loads on first open** (`Blizzard_PlayerSpells`, load-on-demand). We never
  load it ourselves (loading it from our code would run its file tainted); if it first opens in
  combat our view is built after the fight.

## 2. What it does

- **One list**, a header per line (General, schools, professions). No pages.
- **Ranks folded**: one row per spell; a click on the row opens every rank, each draggable.
- **Not on bars** and **Old ranks** chips; **Update bars** puts the highest rank in every slot that holds an older one, out of combat.
- **Passives** after the actives, muted, with a switch. **Pet** spells on a tab of their own. **Professions**: what they let you cast, not counted in "Not on bars".
- **Upcoming** shows only when the client provides such spells (now it doesn't).
- No detail pane (dropped 2026-12-13): the tooltip says what a spell does and which slots hold it.
- With a gamepad: `SpellbookPad.lua` (PAD_FLOW.md 3).

Open: `PLAN.md`.

## 3. Layout (desktop)

Covers Blizzard's book under its own title row (title and close keep the kit look). One width
(640 px desktop, a Width setting); Blizzard's maximize button is hidden. Its place in the window row (`docs/WINDOWS.md`: fixed, beside a vendor or trainer) instead of Blizzard's left or centre slot, and a "left, pushable" panel like Character (a "center" one closed the vendor); the width is put back in the same frame Blizzard changes it, at most three times per open (seen flickering on ruRU: if Blizzard insists on its own width, fighting it every frame flickers).

```
┌ Spellbook ─────────────────────────────────────── ✕ ┐
│ All 42 · Not on bars 6 · Old ranks 3   [Passives] [Search…] │
├─────────────────────────────────────────────────────┤
│ HOLY                                            12  │
│ [■] Renew  Rank 4                  Old rank on bars │
│     [1][2][3][4]                      [Update bars] │  ← open row
│ [■] Flash Heal  Rank 2                              │
│ DISCIPLINE                                      10  │
│ ...                                                 │
├─────────────────────────────────────────────────────┤
│ 42 spells · 3 old ranks on your bars   In combat: … │
└─────────────────────────────────────────────────────┘
```

Row: icon (secure: click casts, drag picks it up, Shift-click links), name + rank, a chip
(**Old rank on bars** amber, **Not on bars** muted, **Passive**, **Level N**). Tooltip: the spell's
own, plus "On your bars: slots …" and "Older rank in …". Click elsewhere on the row: opens a line
under it with every rank (drag one to your bars, Shift-click links) and Update bars when an older
rank is on your bars; click again to close.

## 4. Module

`Spellbook` (Interface pack, `Shards_Interface/Spellbook/Spellbook.lua`), replaces "spellbook
window". Settings: show passives (also a box in the window); window width (layout preset); window position (Reset). `/shards spellbook` prints the probe
above and what the window sees.

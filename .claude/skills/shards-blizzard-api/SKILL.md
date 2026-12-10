---
name: shards-blizzard-api
description: How to look up and verify Blizzard's API for the _forever_ client before using it in Shards. Use when calling a game function, event, mixin or CVar you haven't checked, hooking Blizzard code, handling secret values, replacing a deprecated function, seeing "attempt to call a nil value" for a game function, or after a client patch.
---

# Blizzard's API on this client

`_forever_` (interface 16001) is Classic-era content on the modern engine: **retail-style API**, no Classic-era globals. Don't
write from memory and don't guard with `X or OldX`: look the function up, then call the one that exists.

## Look it up

Blizzard's own code is the reference: github.com/Gethe/wow-ui-source, branch `forever`. A shallow clone is enough, outside
the repo:

```
git clone --depth 1 --branch forever --single-branch https://github.com/Gethe/wow-ui-source.git <folder>
```

| Question | Where, under `Interface/AddOns` |
|---|---|
| Does it exist, arguments, returns, may a value be secret | `Blizzard_APIDocumentationGenerated/*Documentation.lua` |
| How Blizzard uses it, what a frame does on show / hide | the addon itself, e.g. `Blizzard_PlayerSpells` |
| What is different on this client | `Camelot/` subfolders and `*Overrides.lua` (game type `camelot`, family `mainline`) |
| What an old name became | `Blizzard_Deprecated*`: its body is the new call |

Skip folders of other games: `Vanilla`, `Classic`, `TBC`, `Wrath`, `Cata`, `Mists`. The load conditions are in the `.toc`
(`AllowLoadGameType`). Not documented and never used by Blizzard doesn't prove it is missing (`IsMouselooking` is real): ask in
game with `/dump type(Name)` before deleting code.

## Check the repo

```
node scripts/check-api.js <folder>
```

Deprecated and missing functions, unknown events. A name you have looked at and keep goes in `scripts/api-known.json` with the
reason. Run it after adding game calls and after each client patch (update the checkout first).

## Rules

- **Deprecated names** exist only while the CVar `loadDeprecationFallbacks` is on. Blizzard's code calls the new ones, so a
  `hooksecurefunc` on an old name never fires.
- **A missing function fails silently** behind `if X then` or `pcall`: the feature is just dead. That is how pet happiness, quest
  timers, master loot and profession ranks were lost. Guard only what differs between clients we ship to, or load order.
- **Structs, not lists:** many calls return one table (`C_Item.GetItemInfo` is an exception). Read the fields' names in the docs.
- **Enums, not strings or numbers:** `Enum.LootMethod.Masterlooter`, not `"master"`.
- **Secret values:** health, power, aura timers, cast times, range. Show them through widgets; `ns.Compat.IsSecret` /
  `ns.Compat.Plain` before any compare, maths, table key or `..`. In a fight aura reads can throw: `pcall`.
  Boolean secrets: `SetAlphaFromBoolean`, `SetVertexColorFromBoolean`. Timers: `StatusBar:SetTimerDuration`.
- **No combat log** for addons: `COMBAT_LOG_EVENT_UNFILTERED` gives nothing. Your own hits: `UNIT_COMBAT`; your casts:
  `UNIT_SPELLCAST_SUCCEEDED`; damage totals: `C_DamageMeter`.
- **Hooks:** `hooksecurefunc(frame, "Method", fn)` on the instance; a hook on a mixin table misses frames already made. Never replace
  a method, never call a Blizzard function that writes its own state from our code when a secure button can press it.
- **Protected** (marked in the docs, `HasRestrictions` / `IsProtectedFunction`): only from a click or a secure snippet, and out of
  combat. Taint: `docs/GAMEPAD.md` "Taint" and the skill `shards-ingame-check`.
- Useful modern homes: `C_ActionBar`, `C_SpellBook`, `C_Spell`, `C_Item`, `C_Container`, `C_Bank`, `C_PaperDollInfo` (weapon
  enchants), `C_PetInfo`, `C_SkillInfo`, `C_QuestLog`, `C_PartyInfo`, `C_PvP`, `C_MerchantFrame`, `ChatFrameUtil`.

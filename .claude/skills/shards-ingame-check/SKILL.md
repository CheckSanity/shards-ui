---
name: shards-ingame-check
description: How to check Shards in the game and read what it left behind - error log, probes, taint log. Use after a change that needs an in-game check, when the user reports a bug, an "action blocked" message, taint, or something invisible that eats clicks.
---

# Checking in the game

Claude can't play: scripts prove syntax and rules, only the user proves behaviour. Say which of the two you have.

## Before asking the user

```
node scripts/luacheck.js <changed files>
node scripts/check-pad.js
node scripts/check-setup.js
```

New game calls: `node scripts/check-api.js <wow-ui-source>` (skill `shards-blizzard-api`). `luacheck.js` lists the globals a file
reads: a misspelt local shows up there.

## What to ask for

- Give 3 to 6 short steps with the expected result, on Desktop and with a pad when both changed, in and out of a fight.
- `/reload` is enough for changed Lua. A **new file, a `.toc` change, a new font or texture** needs the game restarted.
- SavedVariables reach the disk only on `/reload` or logout: ask for one before reading them.
- Then `/shards errors`. The steps go in your answer, not in `docs/PLAN.md`: that is open work only. A bug the check finds and
  nobody fixes now goes there, under "Known bugs". Never call something checked on your own word.

## Where to read

Game folder: `World of Warcraft/_forever_`. Read only: never write to `WTF`.

| What | Where |
|---|---|
| Shards' errors (last 50, with stack) | `WTF/Account/<account>/SavedVariables/Shards.lua`, `global.errors` |
| Pad trace | the same file, `global.padProbe` |
| Blizzard's errors that aren't ours | `Logs/General.log` |
| Taint | `Logs/taint.log` |

| Command | For |
|---|---|
| `/shards debug`, `errors [clear]` | our messages, the error log |
| `/shards pad [watch]` | gamepad state, tainted entries |
| `/shards mouse` | the frames under the cursor: what eats a click |
| `/shards find <text>` | which frame shows a text |
| `/shards windows`, `cvars <text>`, `auras`, `gear <link>` | window row, game settings, readable auras, an upgrade verdict |
| `/shards spellbook`, `character`, `trainer`, `professions`, `mail`, `merchant` | what that window sees |

## "Action blocked" and taint

1. `/console taintLog 2` (1 lists only the blocked calls, 2 says which variable was tainted and by whom), `/reload`, reproduce once.
2. **Copy `Logs/taint.log` before any `/reload` or logout**: both empty it.
3. Read upwards from the blocked call to the **first** "tainted by Shards" entry. The blocked function is rarely the cause.
4. Check it against the rules in `docs/GAMEPAD.md` "Taint" and `CLAUDE.md`. If the log doesn't settle it, bisect: turn modules off,
   then halves of the module's `OnEnable`.
5. Write what was found into `docs/GAMEPAD.md` "Taint": the symptom, the cause, the date. `/console taintLog 0` at the end.

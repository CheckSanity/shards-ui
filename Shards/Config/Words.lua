local addonName, ns = ...

-- Words for rows that say less away from their own page: { label, description } by
-- "Module.key". For the onboarding (Setup.lua) and the gamepad's settings
-- (Shards_Gamepad/Config/Quick.lua), so none speaks of a mouse.

local FADE = "Faint while nothing happens; back at once with news."
ns.Words = {
  ["Chat.size"] = { "Chat window size", "How tall the chat is. It is never wider than the room beside the action bars." },
  ["Chat.fontSize"] = { "Chat text size", "Text size in every chat tab." },
  ["Chat.fadeIdle"] = { "Fade chat when idle", FADE },
  ["QuestTracker.fadeIdle"] = { "Fade quest list when idle", FADE },
  ["QuestTracker.sort"] = { "Sort quests" },
  ["QuestTracker.compact"] = { "Compact quest list" },
  ["Loot.fadeIdle"] = { "Fade loot feed when idle", FADE },
  ["Meter.fadeIdle"] = { "Fade damage meter when idle", "Faint out of a fight; back at once in one." },
  ["Meter.display"] = { "How the damage meter shows" },
  ["Loot.idle"] = { "How the loot feed shows", "One line has only the latest drop; Opens on a drop shows the list when you loot something and folds back. The focus button opens it too." },
  ["QuestTracker.display"] = { "How the quest list shows" },
  ["Meter.gameMeter"] = { "Damage meter", "The same switch as in the game's own options." },
  ["Meter.newInstance"] = { "Meter starts over in a new instance", "Cleared when you enter a new dungeon or raid." },
  ["Nameplates.showEnemies"] = { "Enemy nameplates", "Shards' plates over enemies. The same switch as in the game's own options." },
  ["Nameplates.maxDistance"] = { "Nameplate distance" },
  ["Nameplates.npcNames"] = { "Names of NPCs and monsters" },
  ["Tooltips.players"] = { "Tooltips of other players", "Strangers can go without one where crowds gather. Your group always has it." },
  ["Tooltips.combatFriendly"] = { "Hide friendly tooltips in combat", "None for friendly players and NPCs in the world while you fight." },
  ["Tooltips.combatEnemy"] = { "Hide enemy tooltips in combat", "None for enemies while you fight: your target frame shows them." },
  ["MissingBuffs.role"] = { "How you play", "This character's role: which buffs you are reminded of, which stats and gear count." },
  ["MissingBuffs.sound"] = { "Buff reminder sound" },
  ["UnitFrames.fadeIdle"] = { "Fade your frame when idle", "Faint until you fight, take damage or have a target." },
  ["UnitFrames.healthNumbers"] = { "Health numbers", "On your own frame and your target's: percent, points or both." },
  ["GroupFrames.partyLayout"] = { "Party layout" },
  ["GroupFrames.raidArrange"] = { "Raid order" },
}

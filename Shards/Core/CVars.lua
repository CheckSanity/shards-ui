local addonName, ns = ...

-- CVar guard. Game settings (CVars) are saved by the game, so a module that
-- changes one would leave it changed after it is turned off. Every change
-- goes through here instead: the value from before Shards is kept
-- (ShardsDB.global.cvarBackup) and put back at login when the module that
-- changed it is off. Advanced > "Game settings changed by Shards" lists them.
--
--   CVars:Set(owner, name, value)   change a CVar for module `owner`
--   CVars:Restore(name)             put one back now
--   CVars:List()                    { { name, value, original, owner }, ... }
--
-- Chat message groups (loot / money lines removed from chat windows) are
-- guarded the same way: RemoveChatGroup / RestoreChatGroups. So are chat
-- colours (kept per character, as the game saves them): SetChatColor /
-- RestoreChatColors.

local CVars = {}
ns.CVars = CVars

local function backups()
  local g = ns.db and ns.db.global
  if not g then return {} end
  g.cvarBackup = g.cvarBackup or {}
  return g.cvarBackup
end

local function str(v)
  if v == true then return "1" elseif v == false then return "0" end
  return tostring(v)
end

local function get(name)
  local ok, v = pcall(GetCVar, name)
  if ok then return v end
end

function CVars:Exists(name)
  return get(name) ~= nil
end

function CVars:Get(name)
  return get(name)
end

function CVars:GetBool(name)
  local v = get(name)
  return v == "1" or v == "true"
end

-- "1" and "1.000000" are the same setting
local function same(a, b)
  if a == b then return true end
  local na, nb = tonumber(a), tonumber(b)
  return na ~= nil and nb ~= nil and math.abs(na - nb) < 1e-4
end

function CVars:Set(owner, name, value)
  value = str(value)
  local current = get(name)
  if current == nil then return false end -- not on this client
  local b = backups()
  if not b[name] then
    if same(current, value) then return true end
    b[name] = { value = current, owner = owner }
  end
  if not same(current, value) then
    local ok = pcall(SetCVar, name, value)
    if not ok then return false end
  end
  -- back at the value from before Shards: nothing left to undo
  if b[name] and same(b[name].value, value) then b[name] = nil end
  return true
end

function CVars:Original(name)
  local e = backups()[name]
  return e and e.value
end

-- Some CVars (nameplates) are protected in combat: then it waits for combat
-- to end, and the backup is only dropped once the old value is really back.
function CVars:Restore(name)
  local e = backups()[name]
  if not e then return end
  if InCombatLockdown() then
    ns:RunAfterCombat(function() CVars:Restore(name) end)
    return
  end
  local ok = pcall(SetCVar, name, e.value)
  if ok and same(get(name), e.value) then backups()[name] = nil end
end

function CVars:RestoreOwner(owner)
  for name, e in pairs(backups()) do
    if e.owner == owner then self:Restore(name) end
  end
  self:RestoreChatGroups(owner)
  self:RestoreChatColors(owner)
end

function CVars:List()
  local list = {}
  for name, e in pairs(backups()) do
    table.insert(list, { name = name, value = get(name), original = e.value, owner = e.owner })
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

--------------------------------------------------------------------------
-- Chat message groups (e.g. LOOT, MONEY) removed from chat windows
--------------------------------------------------------------------------

local function chatBackups()
  local g = ns.db and ns.db.global
  if not g then return {} end
  g.chatGroupBackup = g.chatGroupBackup or {}
  return g.chatGroupBackup
end

function CVars:RemoveChatGroup(owner, frameIndex, group)
  local frame = _G["ChatFrame" .. frameIndex]
  if not frame then return end
  frame:RemoveMessageGroup(group)
  chatBackups()[frameIndex .. ":" .. group] = owner
end

function CVars:AddChatGroup(frameIndex, group)
  local frame = _G["ChatFrame" .. frameIndex]
  if frame then frame:AddMessageGroup(group) end
  chatBackups()[frameIndex .. ":" .. group] = nil
end

function CVars:RestoreChatGroups(owner)
  for key, who in pairs(chatBackups()) do
    if not owner or who == owner then
      local i, group = key:match("^(%d+):(.+)$")
      if i then self:AddChatGroup(tonumber(i), group) end
    end
  end
end

--------------------------------------------------------------------------
-- Chat colours (ChangeChatColor): saved by the game per character, so the
-- originals are kept per character too
--------------------------------------------------------------------------

local function colorBackups()
  local g = ns.db and ns.db.global
  if not g then return {} end
  g.chatColorBackup = g.chatColorBackup or {}
  local key = ns.Database.charKey or "?"
  g.chatColorBackup[key] = g.chatColorBackup[key] or {}
  return g.chatColorBackup[key]
end

local function closeColor(info, r, g, b)
  return math.abs(info.r - r) < 0.005 and math.abs(info.g - g) < 0.005 and math.abs(info.b - b) < 0.005
end

function CVars:SetChatColor(owner, chatType, r, g, b)
  local info = ChatTypeInfo and ChatTypeInfo[chatType]
  if not info or not ChangeChatColor then return end
  local c = colorBackups()
  if not c[chatType] then
    if closeColor(info, r, g, b) then return end
    c[chatType] = { info.r, info.g, info.b, owner = owner }
  end
  if not closeColor(info, r, g, b) then pcall(ChangeChatColor, chatType, r, g, b) end
end

function CVars:RestoreChatColor(chatType)
  local e = colorBackups()[chatType]
  if not e then return end
  if ChatTypeInfo and ChatTypeInfo[chatType] and ChangeChatColor then
    pcall(ChangeChatColor, chatType, e[1], e[2], e[3])
  end
  colorBackups()[chatType] = nil
end

function CVars:RestoreChatColors(owner)
  local c = colorBackups()
  for chatType, e in pairs(c) do
    if not owner or e.owner == owner then
      if ChatTypeInfo and ChatTypeInfo[chatType] and ChangeChatColor then
        pcall(ChangeChatColor, chatType, e[1], e[2], e[3])
      end
      c[chatType] = nil
    end
  end
end

-- Everything back, whoever changed it. Returns the settings the game didn't take
-- (out of combat only; what this client no longer has is dropped).
function CVars:RestoreAll()
  local names, stuck = {}, {}
  for name in pairs(backups()) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    if self:Exists(name) then self:Restore(name) else backups()[name] = nil end
    local e = backups()[name]
    if e then stuck[#stuck + 1] = ("%s (was %s)"):format(name, tostring(e.value)) end
  end
  self:RestoreChatGroups()
  self:RestoreChatColors()
  return stuck
end

-- At login: anything changed by a module that is now off goes back.
function CVars:RestoreDisabled()
  local owners = {}
  for _, e in pairs(backups()) do owners[e.owner] = true end
  for _, who in pairs(chatBackups()) do owners[who] = true end
  for _, e in pairs(colorBackups()) do owners[e.owner] = true end
  for owner in pairs(owners) do
    if not ns:IsModuleActive(owner) then self:RestoreOwner(owner) end
  end
end

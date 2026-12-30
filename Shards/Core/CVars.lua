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
--
-- Settings a player tunes by hand and must never lose (graphics) have a stricter
-- guard of their own: "Kept settings" below.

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

-- the module that changed it, nil when it is as the player had it
function CVars:Owner(name)
  local e = backups()[name]
  return e and e.owner
end

-- Some CVars (nameplates) are protected in combat: then it waits for combat
-- to end, and the backup is only dropped once the old value is really back.
function CVars:Restore(name)
  if self:IsKept(name) then return self:ForceKept(name) end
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
  self:ReleaseKept(owner)
  self:RestoreChatGroups(owner)
  self:RestoreChatColors(owner)
end

function CVars:List()
  local list = {}
  for name, e in pairs(backups()) do
    table.insert(list, { name = name, value = get(name), original = e.value, owner = e.owner })
  end
  self:ListKept(list)
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

--------------------------------------------------------------------------
-- Kept settings: a stricter guard, for what the player tuned by hand
--
-- The backup above is written to disk only at a reload or logout, while the
-- game saves its CVars on its own. If the game crashes in between, the disk can hold
-- our value without the player's. For graphics that must not happen, so:
--
--   1. Nothing is changed until the player's value is in the file this session
--      was loaded from (`onDisk`). The first time that takes one reload.
--   2. The entry also lists every value Shards may write (`ours`), saved
--      with it. After a crash that tells our value from the player's.
--   3. A value that is neither the player's old one nor ours was set by the
--      player in the game's options. It is never overwritten on its own.
--   4. A value the game doesn't take exactly is undone at once.
--   5. The player's values go back at every logout and reload (Bootstrap), and
--      ours come again at login. So the game's own config holds the player's
--      values whenever Shards isn't running, also once it is uninstalled.
--
-- ShardsDB.global.cvarKept[name] = {
--   value = the player's,  owner = module,  ours = { values Shards may write },
--   used  = true while a value of ours is on top (or the player replaced it) }
--
-- State(name): "player"   the player's value from the entry is in the game
--              "ours"     a value of ours is (also when the player picks that very number)
--              "changed"  neither: the player set another one since
--              nil        not kept
--------------------------------------------------------------------------

local onDisk = {} -- the entries as they were loaded; empty means nothing may be written

-- Once, right after the saved variables are loaded and before any module runs.
function CVars:RememberDisk()
  onDisk = ns.Utils.DeepCopy(self:Kept())
end

function CVars:Kept()
  local g = ns.db and ns.db.global
  if not g then return {} end
  g.cvarKept = g.cvarKept or {}
  return g.cvarKept
end

function CVars:IsKept(name)
  return self:Kept()[name] ~= nil
end

function CVars:KeptValue(name)
  local e = self:Kept()[name]
  return e and e.value
end

local function has(list, value)
  for _, v in ipairs(list) do
    if same(v, value) then return true end
  end
  return false
end

function CVars:State(name)
  local e, now = self:Kept()[name], get(name)
  if not e or now == nil then return nil end
  if same(now, e.value) then return "player" end
  return has(e.ours, now) and "ours" or "changed"
end

-- Did the player change it over a value of ours? Then it stays theirs.
function CVars:TakenOver(name)
  local e = self:Kept()[name]
  return e ~= nil and e.used == true and self:State(name) == "changed"
end

-- Remember the player's value before a module changes it. `values`: all the
-- module may ever write. `adopt`: the player asked for a change just now, so
-- what they have at this moment is what to go back to, even over ours.
-- Returns true when it is safe on disk and Write may be called.
function CVars:Keep(owner, name, values, adopt)
  local now = get(name)
  if now == nil or backups()[name] then return false end -- not on this client, or guarded above
  local kept = self:Kept()
  local e = kept[name]
  if not e then
    e = { value = now, owner = owner, ours = {} }
    kept[name] = e
  elseif e.owner ~= owner then
    return false
  elseif self:State(name) == "changed" and (adopt or not e.used) then
    e.value, e.used = now, nil
  end
  for _, v in ipairs(values) do
    if not has(e.ours, v) then table.insert(e.ours, str(v)) end
  end
  local saved = onDisk[name]
  if not saved or not same(saved.value, e.value) then return false end
  for _, v in ipairs(values) do
    if not has(saved.ours, v) then return false end
  end
  return true
end

-- Change a kept setting. False: refused, and the value from before is in place.
-- Checks everything again itself: a caller that forgot Keep can't cost a value.
function CVars:Write(name, value)
  local e, saved, before = self:Kept()[name], onDisk[name], get(name)
  if not e or before == nil then return false end
  if not saved or not same(saved.value, e.value) or not has(saved.ours, value) then return false end
  if self:State(name) == "changed" then return false end -- the player's newer value, saved nowhere
  if same(before, value) then return true end
  pcall(SetCVar, name, str(value))
  if same(get(name), value) then
    e.used = true
    return true
  end
  pcall(SetCVar, name, before) -- refused or cut to its limits: no half-way value
  return false
end

-- The player's value back, unless they changed it themselves since.
-- False only when the game didn't take it; the entry stays then.
function CVars:PutBack(name)
  local e = self:Kept()[name]
  if not e then return true end
  if self:State(name) == "ours" then pcall(SetCVar, name, e.value) end
  local state = self:State(name)
  if state == "player" then e.used = nil end
  return state ~= "ours"
end

-- Every kept setting; the names the game didn't take go into `stuck`.
function CVars:PutBackAllKept(stuck)
  for name, e in pairs(self:Kept()) do
    if not self:PutBack(name) and stuck then
      stuck[#stuck + 1] = ("%s (was %s)"):format(name, tostring(e.value))
    end
  end
end

-- "Restore" in Advanced: the player asks for the old value, whatever is there now.
function CVars:ForceKept(name)
  local e = self:Kept()[name]
  pcall(SetCVar, name, e.value)
  if self:State(name) == "player" then e.used = nil end
end

-- The module is off: values back, then the entries can go. One the game didn't
-- take or the player took over stays, so that its old value is still in Advanced.
function CVars:ReleaseKept(owner)
  local kept = self:Kept()
  for name, e in pairs(kept) do
    if e.owner == owner and self:PutBack(name) and not e.used then kept[name] = nil end
  end
end

-- For Advanced: only what differs from the player's value because of us.
function CVars:ListKept(list)
  for name, e in pairs(self:Kept()) do
    if e.used and self:State(name) ~= "player" then
      table.insert(list, { name = name, value = get(name), original = e.value, owner = e.owner })
    end
  end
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
  self:PutBackAllKept(stuck)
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
  for _, e in pairs(self:Kept()) do owners[e.owner] = true end
  for owner in pairs(owners) do
    if not ns:IsModuleActive(owner) then self:RestoreOwner(owner) end
  end
end

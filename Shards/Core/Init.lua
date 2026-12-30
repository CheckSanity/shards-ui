local addonName, ns = ...

ns.name = addonName
ns.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "dev"
ns.title = "|cffe6b450Shards|r UI"

_G.Shards = ns -- exported for /dump debugging only; addon code uses ns

--------------------------------------------------------------------------
-- Printing, debug, error log
--------------------------------------------------------------------------

function ns:Print(...)
  print(self.title .. ":", ...)
end

function ns:Printf(fmt, ...)
  self:Print(fmt:format(...))
end

function ns:IsDebug()
  return self.db and self.db.global.debug
end

-- debug lines also go to global.debugLog (last 100) so they can be read from
-- the saved variables after /reload
function ns:Debug(...)
  if self:IsDebug() then
    print("|cff888888[Shards debug]|r", ...)
    local parts = {}
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      parts[i] = (self.Compat and self.Compat.IsSecret(v)) and "<secret>" or tostring(v)
    end
    local log = self.db.global.debugLog or {}
    self.db.global.debugLog = log
    table.insert(log, date("%H:%M:%S") .. " " .. table.concat(parts, " "))
    while #log > 100 do table.remove(log, 1) end
  end
end

local MAX_ERRORS = 50

function ns:LogError(context, err)
  local entry = { time = date("%Y-%m-%d %H:%M:%S"), context = context, message = tostring(err) }
  if self.db then
    local errors = self.db.global.errors
    table.insert(errors, entry)
    while #errors > MAX_ERRORS do table.remove(errors, 1) end
  else
    -- before the database exists (startup): kept until Database:Init
    self.pendingErrors = self.pendingErrors or {}
    table.insert(self.pendingErrors, entry)
  end
  if self:IsDebug() then
    self:Printf("|cffff5555error|r in %s: %s", context, entry.message)
  elseif not self.errorNoticeShown then
    -- once per session, so silent failures don't go unnoticed
    self.errorNoticeShown = true
    self:Printf("|cffff5555an error was logged|r (%s). Type |cffffd200/shards errors|r for details.", context)
  end
end

local function errorHandler(err)
  return tostring(err) .. "\n" .. (debugstack and debugstack(2, 8, 0) or "")
end

-- Lua errors raised in Shards' own files outside SafeCall (a pack file that
-- fails while loading, a script handler): logged too, then passed on to the
-- handler that was there (Blizzard's error frame, BugSack...) unchanged.
do
  local previous = geterrorhandler and geterrorhandler()
  if seterrorhandler and previous then
    seterrorhandler(function(msg, ...)
      if type(msg) == "string" and msg:find("AddOns[/\\]Shards") then
        pcall(ns.LogError, ns, "Lua error", msg .. "\n" .. (debugstack and debugstack(2, 8, 0) or ""))
      end
      return previous(msg, ...)
    end)
  end
end

-- Calls fn(...) and logs (instead of raising) any error. Returns ok, results...
-- Runs for every event and ticker: no table per call (the results go through finish).
local function finish(self, context, ok, ...)
  if not ok then self:LogError(context, (...)) end
  return ok, ...
end

function ns:SafeCall(context, fn, ...)
  return finish(self, context, xpcall(fn, errorHandler, ...))
end

--------------------------------------------------------------------------
-- Event dispatcher
-- ns:RegisterEvent(event, owner, handler) where handler is a function or a
-- method name on owner. Handlers are called as handler(owner, event, ...).
--------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local eventHandlers = {} -- [event] = { [owner] = handler }
ns.eventFrame = eventFrame

local function dispatch(handlers, event, ...)
  if not handlers then return end
  for owner, handler in pairs(handlers) do
    local fn = type(handler) == "string" and owner[handler] or handler
    if fn then
      ns:SafeCall(event, fn, owner, event, ...)
    end
  end
end

eventFrame:SetScript("OnEvent", function(_, event, ...) dispatch(eventHandlers[event], event, ...) end)

-- ns:RegisterUnitEvent(event, unit, owner, handler): the same for one unit. The game
-- itself leaves the others out; UNIT_* events fire for everyone around, so never take
-- one through RegisterEvent and compare the unit in Lua.
local unitFrames = {} -- [unit] = its frame; frame.handlers[event] = { [owner] = handler }

local function onUnitEvent(self, event, ...) dispatch(self.handlers[event], event, ...) end

function ns:RegisterUnitEvent(event, unit, owner, handler)
  owner = owner or ns
  local f = unitFrames[unit]
  if not f then
    f = CreateFrame("Frame")
    f.handlers = {}
    f:SetScript("OnEvent", onUnitEvent)
    unitFrames[unit] = f
  end
  if not f.handlers[event] then
    f.handlers[event] = {}
    f:RegisterUnitEvent(event, unit)
  end
  f.handlers[event][owner] = handler or event
end

-- "Interface action failed because of an AddOn": record which protected
-- function was blocked, so /shards errors shows it (the stack shows the caller)
local blocked = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do pcall(blocked.RegisterEvent, blocked, e) end
blocked:SetScript("OnEvent", function(_, event, addon, fn)
  if type(addon) ~= "string" or not addon:find("^Shards") then return end -- the core or one of its packs
  ns:LogError(event, tostring(fn) .. " [" .. addon .. "]" .. (InCombatLockdown() and " (in combat)" or "") .. "\n"
    .. (debugstack and debugstack(1, 24, 0) or "")) -- deep enough to reach the addon call that started it
end)

-- Blizzard's gamepad code refuses an addon's call with the same words on the screen but
-- without an event: found by its message function (each different stack once)
if type(DisplayInterfaceActionBlockedMessage) == "function" then
  local seen = {}
  hooksecurefunc("DisplayInterfaceActionBlockedMessage", function()
    local stack = debugstack and debugstack(2, 30, 0) or ""
    if seen[stack] or not stack:find("AddOns[/\\]Shards") then return end
    seen[stack] = true
    ns:LogError("Blizzard refused a call", (InCombatLockdown() and "(in combat)" or "(out of combat)") .. "\n" .. stack)
  end)
end

function ns:RegisterEvent(event, owner, handler)
  owner = owner or ns
  handler = handler or event
  local handlers = eventHandlers[event]
  if not handlers then
    handlers = {}
    eventHandlers[event] = handlers
    eventFrame:RegisterEvent(event)
  end
  handlers[owner] = handler
end

function ns:UnregisterEvent(event, owner)
  owner = owner or ns
  local handlers = eventHandlers[event]
  if not handlers then return end
  handlers[owner] = nil
  if next(handlers) == nil then
    eventHandlers[event] = nil
    eventFrame:UnregisterEvent(event)
  end
end

--------------------------------------------------------------------------
-- Internal callbacks (addon-wide messages, not game events)
--------------------------------------------------------------------------

local callbacks = {} -- [name] = { [owner] = fn }

function ns:RegisterCallback(name, owner, fn)
  callbacks[name] = callbacks[name] or {}
  callbacks[name][owner] = fn
end

function ns:UnregisterCallback(name, owner)
  if callbacks[name] then callbacks[name][owner] = nil end
end

function ns:FireCallback(name, ...)
  local list = callbacks[name]
  if not list then return end
  for owner, fn in pairs(list) do
    local f = type(fn) == "string" and owner[fn] or fn
    if f then ns:SafeCall("callback:" .. name, f, owner, name, ...) end
  end
end

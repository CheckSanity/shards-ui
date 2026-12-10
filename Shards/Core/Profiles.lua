local addonName, ns = ...

-- Profile sharing: a profile as one line of text to copy and paste.
--
--   local text = ProfileIO:Export(name)          -> "!SHARDS1!<base64>"
--   local data, err = ProfileIO:Decode(text)     -> { name, version, profile, ... }
--   local newName, err = ProfileIO:Import(text, name)
--
-- The string holds only what differs from the defaults (so it stays short and
-- takes later default changes), without per-session state (chat history and
-- such). It is plain data: importing never runs code. A checksum catches
-- strings cut short when copying. Compatibility:
--   * FORMAT is the envelope version. A string from a newer format is refused
--     with "update Shards". Keys this version doesn't know are kept untouched.

local Utils = ns.Utils
local ProfileIO = {}
ns.ProfileIO = ProfileIO

local PREFIX = "!SHARDS"
local FORMAT = 1

-- state that is not a setting (per session or per character): never exported
local SKIP = {
  Chat = { "history", "log", "defaultTabs", "recentNames" },
  QuestTracker = { "focus", "pinned" },
  Nameplates = { "turnedOn", "distanceSet", "distanceLimit" },
  UnitFrames = { "editUnit" },
  ActionBars = { "editBar" },
  Bags = { "collapsed" },
}

--------------------------------------------------------------------------
-- Serializer: a small tagged format, length-prefixed strings (no escaping)
--   T ... t  table (key, value pairs)   S<len>:<bytes>  string
--   N<number>;  number                   B1 / B0  boolean
--------------------------------------------------------------------------

local function serialize(v, out)
  local t = type(v)
  if t == "table" then
    out[#out + 1] = "T"
    local keys = {}
    for k in pairs(v) do
      local kt = type(k)
      if kt == "string" or kt == "number" then keys[#keys + 1] = k end
    end
    -- stable order: the same profile gives the same string
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    for _, k in ipairs(keys) do
      local val = v[k]
      local vt = type(val)
      if vt == "table" or vt == "string" or vt == "number" or vt == "boolean" then
        serialize(k, out)
        serialize(val, out)
      end
    end
    out[#out + 1] = "t"
  elseif t == "string" then
    out[#out + 1] = "S" .. #v .. ":" .. v
  elseif t == "number" then
    out[#out + 1] = "N" .. string.format("%.17g", v) .. ";"
  elseif t == "boolean" then
    out[#out + 1] = v and "B1" or "B0"
  end
end

local MAX_DEPTH = 32

local function deserialize(s, pos, depth)
  if depth > MAX_DEPTH then error("too deep") end
  local tag = s:sub(pos, pos)
  if tag == "T" then
    local t = {}
    pos = pos + 1
    while true do
      if pos > #s then error("cut short") end
      if s:sub(pos, pos) == "t" then return t, pos + 1 end
      local k, v
      k, pos = deserialize(s, pos, depth + 1)
      if type(k) ~= "string" and type(k) ~= "number" then error("bad key") end
      v, pos = deserialize(s, pos, depth + 1)
      t[k] = v
    end
  elseif tag == "S" then
    local len, after = s:match("^(%d+):()", pos + 1)
    if not len then error("bad string") end
    len = tonumber(len)
    local value = s:sub(after, after + len - 1)
    if #value ~= len then error("cut short") end
    return value, after + len
  elseif tag == "N" then
    local num, after = s:match("^([^;]+);()", pos + 1)
    local n = tonumber(num)
    if not n then error("bad number") end
    return n, after
  elseif tag == "B" then
    local b = s:sub(pos + 1, pos + 1)
    if b ~= "0" and b ~= "1" then error("bad boolean") end
    return b == "1", pos + 2
  end
  error("unknown tag")
end

--------------------------------------------------------------------------
-- Base64 (no bit library needed) and a checksum
--------------------------------------------------------------------------

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64INDEX = {}
for i = 1, 64 do B64INDEX[B64:sub(i, i)] = i - 1 end

local function encode64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
      .. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
  end
  return table.concat(out)
end

local function decode64(s)
  s = s:gsub("[^%w%+/=]", "") -- copy / paste may add spaces or line breaks
  if #s % 4 ~= 0 then return nil end
  local out = {}
  for i = 1, #s, 4 do
    local q = { s:byte(i, i + 3) }
    local n, pad = 0, 0
    for j = 1, 4 do
      local ch = string.char(q[j])
      local v = B64INDEX[ch]
      if ch == "=" then v = 0; pad = pad + 1 elseif not v then return nil end
      n = n * 64 + v
    end
    local a, b, c = math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
    out[#out + 1] = string.char(a)
    if pad < 2 then out[#out + 1] = string.char(b) end
    if pad < 1 then out[#out + 1] = string.char(c) end
  end
  return table.concat(out)
end

-- Adler-32 style sum, as 8 hex digits
local function checksum(s)
  local a, b = 1, 0
  for i = 1, #s do
    a = (a + s:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return string.format("%04x%04x", b, a)
end

--------------------------------------------------------------------------
-- Export / import
--------------------------------------------------------------------------

-- the settings worth sharing: defaults and per-session state left out
local function exportable(profile)
  local copy = Utils.DeepCopy(profile)
  Utils.StripDefaults(copy, ns.Database:Defaults())
  for module, keys in pairs(SKIP) do
    local m = copy.modules and copy.modules[module]
    if type(m) == "table" then
      for _, k in ipairs(keys) do m[k] = nil end
      if next(m) == nil then copy.modules[module] = nil end
    end
  end
  return copy
end

function ProfileIO:Export(name)
  local DB = ns.Database
  DB:Save()
  name = name or DB:GetProfileName()
  local profile = DB.sv.profiles[name]
  if not profile then return nil, "No profile named " .. tostring(name) .. "." end
  local envelope = { f = FORMAT, v = ns.version, n = name, d = date("%Y-%m-%d"), profile = exportable(profile) }
  local out = {}
  serialize(envelope, out)
  local body = table.concat(out)
  return PREFIX .. FORMAT .. "!" .. checksum(body) .. encode64(body)
end

-- Read a pasted string. Returns data { name, version, date, profile,
-- modules = count } or nil, reason (in words for the user).
function ProfileIO:Decode(text)
  text = strtrim(text or "")
  if text == "" then return nil, "Paste a profile string first." end
  local format, rest = text:match("^" .. PREFIX .. "(%d+)!(.*)$")
  if not format then return nil, "This isn't a Shards profile string." end
  format = tonumber(format)
  if format > FORMAT then
    return nil, "This string comes from a newer Shards UI. Update Shards to import it."
  end
  local sum, payload = rest:match("^(%x%x%x%x%x%x%x%x)(.*)$")
  local body = sum and decode64(payload)
  if not body or checksum(body) ~= sum then
    return nil, "The string is damaged or cut short. Copy all of it again."
  end
  local ok, envelope = pcall(deserialize, body, 1, 0)
  if not ok or type(envelope) ~= "table" or type(envelope.profile) ~= "table" then
    return nil, "The string is damaged or cut short. Copy all of it again."
  end
  local modules = 0
  for _ in pairs(type(envelope.profile.modules) == "table" and envelope.profile.modules or {}) do modules = modules + 1 end
  return {
    name = type(envelope.n) == "string" and envelope.n or "Imported",
    version = tostring(envelope.v or "?"),
    date = envelope.d,
    profile = envelope.profile,
    modules = modules,
  }
end

-- Store a pasted profile as a new profile (never over an existing one).
-- Returns the profile's name, or nil and a reason.
function ProfileIO:Import(text, name)
  local data, err = self:Decode(text)
  if not data then return nil, err end
  local DB = ns.Database
  name = DB:UniqueProfileName(strtrim(name or "") ~= "" and strtrim(name) or data.name)
  -- somebody's finished settings: not asked again (Config/Setup.lua)
  if type(data.profile.setup) ~= "table" then data.profile.setup = { desktop = true } end
  DB.sv.profiles[name] = Utils.MergeDefaults(data.profile, DB:Defaults())
  ns:FireCallback("PROFILES_CHANGED")
  return name
end

local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The profile with a gamepad (docs/REFACTOR.md 3 "Settings").
--
-- What is saved in a profile is always Desktop's. The pad's own values are a small
-- tree beside them, profile.pad:
--   modules[name]          own values, the same on every screen size
--   general                padMarker
--   [size].modules[name]   own values whose default depends on the size (a preset's)
--   [size].scale           { custom, value }: the UI scale
-- With a pad ns.db.profile is a working copy, put together from the two (Compose) and
-- taken apart again (Save): at logout, and before a profile is switched or copied.
--
-- Which value a key gets says its settings row (or its section), pad = ...
--   nil        not shown; the module's pad default, whatever Desktop has
--   "own"      shown; the pad's own value
--   "shared"   shown; the same value as Desktop
--   "follow"   not shown; Desktop's value
-- padDefault on a row: its default with a pad.
-- Keys with no row are shared (what a module remembers: folded groups, sent lines), but
-- for those a preset or padDefaults sets (pad default), or the module names in
--   ns:NewModule(id, { pad = { collapsed = "own", overrides = false } })  -- false: as nil
--
-- Frame positions with a pad come from the code: `positions` starts empty, isn't saved.

local Utils = ns.Utils
local PadProfile = {}
ns.PadProfile = PadProfile

local GENERAL_OWN = { "padMarker" }
-- belongs to the raw profile, or to a size (the scale)
local GENERAL_KEEP = { "useCustomScale", "uiScale", "padMarker" }

--------------------------------------------------------------------------
-- Paths: arrays of keys
--------------------------------------------------------------------------

local function split(key)
  local path = {}
  for part in key:gmatch("[^%.]+") do path[#path + 1] = part end
  return path
end

local function getAt(t, path)
  for _, key in ipairs(path) do
    if type(t) ~= "table" then return nil end
    t = t[key]
  end
  return t
end

local function setAt(t, path, value)
  for i = 1, #path - 1 do
    local key = path[i]
    if type(t[key]) ~= "table" then
      if value == nil then return end
      t[key] = {}
    end
    t = t[key]
  end
  t[path[#path]] = Utils.DeepCopy(value)
end

local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

-- every leaf of a preset's values; a list (a point) is one leaf
local function leaves(values, fn, path)
  path = path or {}
  for k, v in pairs(values) do
    local p = {}
    for i, key in ipairs(path) do p[i] = key end
    p[#p + 1] = k
    if type(v) == "table" and v[1] == nil and next(v) ~= nil then leaves(v, fn, p) else fn(p) end
  end
end

--------------------------------------------------------------------------
-- What a module's keys are
--------------------------------------------------------------------------

-- list of { path, tag, sized, default }: every key that isn't simply shared
local function keysOf(module)
  if module.padKeyList then return module.padKeyList end
  local list, byId = {}, {}
  local function id(path)
    local s = {}
    for i, key in ipairs(path) do s[i] = tostring(key) end
    return table.concat(s, ".")
  end
  local function add(path, tag, default)
    local key = id(path)
    if byId[key] then return byId[key] end
    local e = { path = path, tag = tag or nil, default = default }
    byId[key] = e
    list[#list + 1] = e
    return e
  end
  for key, tag in pairs(module.padKeys or {}) do add(split(key), tag) end
  local section
  for _, row in ipairs(module.settings or {}) do
    local tag = row.pad
    if row.section then
      section = row
      if row.toggle then add(split(row.toggle), tag, row.padDefault) end
    elseif row.key and not row.cvar and not row.scope and row.type ~= "button" and row.type ~= "note" then
      if tag == nil and section then tag = section.pad end
      if row.type == "chips" then
        for _, it in ipairs(row.items or {}) do add(split(it[1]), tag) end
      else
        add(split(row.key), tag, row.padDefault)
      end
    end
  end
  for _, values in pairs(module.presets or {}) do
    leaves(values, function(path) add(path).sized = true end)
  end
  for key, value in pairs(module.padDefaults or {}) do add(split(key)).default = value end
  module.padKeyList = list
  return list
end

-- is a row shown in the pad's settings?
function PadProfile:Shown(row, section)
  local tag = row.pad
  if tag == nil and section then tag = section.pad end
  return tag == "own" or tag == "shared"
end

-- a module's pad defaults that differ by row (Database: laid over the presets')
function PadProfile:LayDefaults(module, defaults)
  for _, e in ipairs(keysOf(module)) do
    if e.default ~= nil then setAt(defaults, e.path, e.default) end
  end
end

--------------------------------------------------------------------------
-- The pad's tree
--------------------------------------------------------------------------

local function sub(t, key)
  if type(t[key]) ~= "table" then t[key] = {} end
  return t[key]
end

-- where an own value lives; create: make the way there
local function home(pad, size, name, e, create)
  local t = pad
  if create then
    if e.sized then t = sub(t, size) end
    return sub(sub(t, "modules"), name)
  end
  if e.sized then t = t[size] end
  t = type(t) == "table" and t.modules
  return type(t) == "table" and t[name] or nil
end

local function prune(t)
  for k, v in pairs(t) do
    if type(v) == "table" then
      prune(v)
      if next(v) == nil then t[k] = nil end
    end
  end
end

--------------------------------------------------------------------------
-- Compose / Save
--------------------------------------------------------------------------

local function defaultsOf(module)
  return ns.Database:ModuleDefaults(module.name) or {}
end

function PadProfile:ComposeModule(raw, name)
  local saved = type(raw.modules) == "table" and raw.modules[name]
  local live = type(saved) == "table" and Utils.DeepCopy(saved) or {}
  local module = ns.modules[name]
  if not module then return live end -- its pack isn't loaded: only its switch matters
  local size, pad = ns.Input:Size(), raw.pad or {}
  for _, e in ipairs(keysOf(module)) do
    if e.tag == "own" then
      setAt(live, e.path, getAt(home(pad, size, name, e), e.path))
    elseif not e.tag then
      setAt(live, e.path, nil)
    end
  end
  return Utils.MergeDefaults(live, defaultsOf(module))
end

-- the scale a size has until the player picks one: its own, else Desktop's
local function startScale(general)
  local scale = ns.Input:DefaultScale()
  if scale then return true, scale end
  return general.useCustomScale and true or false, general.uiScale
end

function PadProfile:Compose(raw)
  raw.general = type(raw.general) == "table" and raw.general or {}
  raw.theme = type(raw.theme) == "table" and raw.theme or {}
  raw.modules = type(raw.modules) == "table" and raw.modules or {}
  local pad = sub(raw, "pad")
  local defaults = ns.Database.profileDefaults
  local size = ns.Input:Size()

  local general = Utils.DeepCopy(raw.general)
  general.padMarker = nil
  for _, key in ipairs(GENERAL_OWN) do general[key] = pad.general and pad.general[key] end
  local scale = pad[size] and pad[size].scale
  if scale then
    general.useCustomScale, general.uiScale = scale.custom and true or false, scale.value
  else
    general.useCustomScale, general.uiScale = startScale(raw.general)
  end
  Utils.MergeDefaults(general, defaults.general)

  -- the theme is the same table: one look for both
  Utils.MergeDefaults(raw.theme, defaults.theme)
  local live = { general = general, theme = raw.theme, positions = {}, modules = {} }
  for name in pairs(raw.modules) do live.modules[name] = self:ComposeModule(raw, name) end
  for name in pairs(ns.modules) do
    if not live.modules[name] then live.modules[name] = self:ComposeModule(raw, name) end
  end
  return live
end

function PadProfile:SaveModule(raw, name, live)
  local module = ns.modules[name]
  local old = type(raw.modules[name]) == "table" and raw.modules[name] or {}
  local out = Utils.DeepCopy(live)
  if module then
    local defaults, size, pad = defaultsOf(module), ns.Input:Size(), raw.pad
    Utils.StripDefaults(out, defaults)
    for _, e in ipairs(keysOf(module)) do
      if e.tag == "own" then
        local value = getAt(live, e.path)
        if same(value, getAt(defaults, e.path)) then value = nil end
        setAt(home(pad, size, name, e, true), e.path, value)
      end
      -- Desktop's value stays as it was
      if e.tag ~= "shared" and e.tag ~= "follow" then setAt(out, e.path, getAt(old, e.path)) end
    end
  end
  raw.modules[name] = out
end

function PadProfile:Save(raw, live)
  local pad, size = sub(raw, "pad"), ns.Input:Size()
  for name, settings in pairs(live.modules) do
    if type(settings) == "table" then self:SaveModule(raw, name, settings) end
  end

  local general = live.general
  local out = Utils.DeepCopy(general)
  for _, key in ipairs(GENERAL_KEEP) do out[key] = raw.general[key] end
  for _, key in ipairs(GENERAL_OWN) do
    local value = general[key]
    if value == ns.Database.profileDefaults.general[key] then value = nil end
    sub(pad, "general")[key] = value
  end
  local custom, value = startScale(raw.general)
  local mine = general.useCustomScale and true or false
  if mine == custom and (not mine or math.abs((general.uiScale or 0) - (value or 0)) < 0.005) then
    if pad[size] then pad[size].scale = nil end
  else
    sub(pad, size).scale = { custom = mine, value = general.uiScale }
  end
  raw.general = out
  prune(pad)
end

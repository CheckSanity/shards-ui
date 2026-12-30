local addonName, ns = ...

-- Settings schema. A module describes its settings once; that gives its
-- defaults and its page in the settings window (Config/Page.lua), with a
-- description, reset and "needs reload" marker on every row.
--
--   ns:NewModule("Bags", { settings = {
--     { section = "Layout", desc = "..." },
--     { key = "columns", type = "range", label = "Columns", desc = "...",
--       default = 10, min = 6, max = 20, step = 1 },
--     { key = "sellJunk", type = "choice", label = "Sell junk", default = "ask",
--       options = { { "off", "Off" }, { "ask", "Ask" }, { "auto", "Automatically" } } },
--   } })
--
-- Row fields
--   key       path in the module's db ("player.icon" = db.player.icon)
--   type      toggle | choice (segments, up to 5) | select (dropdown) | range |
--             text | chips | button | note
--   label, desc
--   default   (omit for values that come from the layout preset: preset = true)
--   options   { { value, "Label" }, ... } or function(module) returning that
--   min, max, step, unit ("px", "%", "s", ...), fmt (number format), scale
--             (shown value = stored value * scale, e.g. 100 for 0-1 alpha)
--   items     chips: { { key, "Label", default }, ... } (each a boolean key)
--   reload    true: applies after /reload (the window shows a banner)
--   cvar      a game setting instead of a db key (goes through ns.CVars);
--             cvarOn / cvarOff: the values a toggle writes ("1" / "0").
--             Its default is the game's value from before Shards, unless the
--             row has `default` (Shards' own; the module pushes it to the game)
--   scope     "char": stored in ShardsCharDB[module]; "global": ShardsDB.global[module]
--   get(module) / set(module, value)  custom storage
--   apply(module, value, key)         live update (else module:OnSettingChanged)
--   show(module)    visible only while this returns true
--   only      only with this input or size ("desktop" | "pad" | "handheld", ns.Input:Fits); also on sections
--   pad       with a gamepad: "own" shown, its own value; "shared" shown, the same value as
--             Desktop; "follow" not shown, Desktop's value; none: not shown, the pad default
--             (Shards_Gamepad/Core/Profile.lua). On a section: for its rows
--   padDefault  the default with a gamepad, where it differs
--   enable(module)  greyed out while this returns false
--   func(module)    button: what it does; button = its label
--   isDefault(module) / reset(module)  custom "changed" test and reset
--   advanced  true: under "More settings"
--   layout    a mover key ("bags") or prefix ("unit:"): edited in Edit Mode
--             (click the frame), not on the module page. Also on sections.
--
-- Section fields
--   section   title;  desc
--   toggle    a boolean key that switches this part of the module on or off
--             (rows under it grey out while it is off); toggleDefault, toggleReload
--   custom    function(module, parent, width, page) -> frame (its height set): a
--             block the module draws itself (previews, tables)
--   show(module)

local Settings = {}
ns.Settings = Settings

--------------------------------------------------------------------------
-- Paths
--------------------------------------------------------------------------

function Settings.GetPath(t, path)
  if type(t) ~= "table" then return nil end
  for part in path:gmatch("[^%.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

function Settings.SetPath(t, path, value)
  local parts = {}
  for part in path:gmatch("[^%.]+") do table.insert(parts, part) end
  for i = 1, #parts - 1 do
    local p = parts[i]
    if type(t[p]) ~= "table" then t[p] = {} end
    t = t[p]
  end
  t[parts[#parts]] = value
end

local function setDefault(defaults, key, value)
  if value == nil then return end
  if Settings.GetPath(defaults, key) == nil then Settings.SetPath(defaults, key, value) end
end

-- Fill module defaults from the schema (explicit `defaults` win).
function Settings:CollectDefaults(schema, defaults)
  for _, row in ipairs(schema) do
    if row.section then
      if row.toggle then setDefault(defaults, row.toggle, row.toggleDefault == nil and true or row.toggleDefault) end
    elseif not row.cvar and not row.scope and not row.get and row.key then
      if row.type == "chips" then
        for _, it in ipairs(row.items or {}) do setDefault(defaults, it[1], it[3] == nil and true or it[3]) end
      else
        setDefault(defaults, row.key, row.default)
      end
    end
  end
end

--------------------------------------------------------------------------
-- Owners: a module, or a pseudo-module (General, Advanced) with .name/.db
--------------------------------------------------------------------------

local function store(owner, row)
  if row.scope == "char" then
    local c = ns.db.char
    c[owner.name] = c[owner.name] or {}
    return c[owner.name]
  elseif row.scope == "global" then
    local g = ns.db.global
    g[owner.name] = g[owner.name] or {}
    return g[owner.name]
  end
  return owner.db
end

local function cvarValue(row, raw)
  if raw == nil then return nil end
  if row.type == "toggle" then return raw == (row.cvarOn or "1") end
  if row.type == "range" then return tonumber(raw) end
  return raw
end

-- the stored value for `key` (a row key, a chip key or a section toggle)
function Settings:Get(owner, row, key)
  key = key or row.key or row.cvar
  if row.get then return row.get(owner, key) end
  if row.cvar then return cvarValue(row, ns.CVars:Get(row.cvar)) end
  return Settings.GetPath(store(owner, row), key)
end

-- default of `key`, preset values included
function Settings:Default(owner, row, key)
  key = key or row.key or row.cvar
  if row.cvar then
    if row.default ~= nil then return row.default end -- Shards' own default
    local orig = ns.CVars:Original(row.cvar)
    if orig ~= nil then return cvarValue(row, orig) end
    return self:Get(owner, row, key) -- untouched: its current value is its own
  end
  if row.type == "chips" or row.section then
    for _, it in ipairs(row.items or {}) do
      if it[1] == key then return it[3] == nil and true or it[3] end
    end
    if row.section then return row.toggleDefault == nil and true or row.toggleDefault end
  end
  if row.default ~= nil and not (ns.Input:IsPad() and not owner.defaultsFor) then return row.default end
  local d = owner.defaultsFor and owner:defaultsFor() or (ns.Database.ModuleDefaults and ns.Database:ModuleDefaults(owner.name))
  return d and Settings.GetPath(d, key)
end

function Settings:IsDefault(owner, row, key)
  if row.isDefault then return row.isDefault(owner, key) and true or false end
  if row.type == "button" or row.type == "note" then return true end
  if row.type == "chips" and not key then
    for _, it in ipairs(row.items or {}) do
      if not self:IsDefault(owner, row, it[1]) then return false end
    end
    return true
  end
  return self:Get(owner, row, key) == self:Default(owner, row, key)
end

-- values at login, for the "needs reload" banner
local atLogin = {}

local function reloadKey(owner, key) return owner.name .. "." .. key end

function Settings:Set(owner, row, value, key)
  key = key or row.key or row.cvar
  local old = self:Get(owner, row, key)
  local rk = reloadKey(owner, key)
  if atLogin[rk] == nil then atLogin[rk] = { v = old } end
  if row.set then
    row.set(owner, value, key)
  elseif row.cvar then
    local v = value
    if row.type == "toggle" then v = value and (row.cvarOn or "1") or (row.cvarOff or "0") end
    ns.CVars:Set(owner.name, row.cvar, v)
  else
    Settings.SetPath(store(owner, row), key, value)
  end
  if row.reload or row.toggleReload then
    ns.Reload:Track(rk, atLogin[rk].v, value)
  elseif row.apply then
    ns:SafeCall(owner.name .. ":apply " .. key, row.apply, owner, value, key)
  elseif owner.OnSettingChanged and owner.enabled then
    ns:SafeCall(owner.name .. ":OnSettingChanged", owner.OnSettingChanged, owner, key, value)
  end
  ns:FireCallback("SETTING_CHANGED", owner.name, key, value)
end

function Settings:Reset(owner, row, key)
  if row.reset then ns:SafeCall(owner.name .. ":reset", row.reset, owner, key); return end
  if row.cvar then
    if row.default ~= nil then
      self:Set(owner, row, row.default, key)
    elseif ns.CVars:Original(row.cvar) ~= nil then
      local orig = cvarValue(row, ns.CVars:Original(row.cvar))
      self:Set(owner, row, orig, key)
    end
    return
  end
  if row.type == "chips" and not key then
    for _, it in ipairs(row.items or {}) do self:Set(owner, row, self:Default(owner, row, it[1]), it[1]) end
    return
  end
  self:Set(owner, row, self:Default(owner, row, key), key)
end

function Settings:Options(owner, row)
  local o = row.options
  if type(o) == "function" then o = o(owner) end
  return o or {}
end

-- every row of a schema with its section, for search
function Settings:Rows(schema)
  local list, section = {}, nil
  for _, row in ipairs(schema or {}) do
    if row.section then section = row else table.insert(list, { row = row, section = section }) end
  end
  return list
end

--------------------------------------------------------------------------
-- Layout rows: sizes and looks of a frame are edited in Edit Mode (click the
-- frame), not on the module's page. A row or section carries
--   layout = "<moverKey>"   e.g. "bags", "meter"
--   layout = "<prefix>:"    every mover whose key starts with it ("unit:")
-- Before its panel is built the module's OnLayoutSelect(moverKey) runs, so
-- per-frame rows (one unit, one bar) know which frame they edit.
--------------------------------------------------------------------------

-- A window's spot (bags, merchant, trainer...: windows aren't in Edit Mode,
-- see Movers): a settings row that puts it back at its default spot.
--   { section = "Window" }, ns.Settings.WindowRow("merchant"),
function Settings.WindowRow(moverKey, label, what)
  return { type = "button", label = label or "Position", button = "Reset",
    desc = "Drag " .. (what or "the window") .. " by its title row to move it; it stays there. Reset puts it back at its default spot (right-clicking the title row does too).",
    func = function() ns.Movers:ResetPosition(moverKey) end }
end

function Settings.LayoutOf(row, section)
  return row.layout or (section and section.layout)
end

function Settings.LayoutMatches(tag, moverKey)
  if type(tag) ~= "string" or type(moverKey) ~= "string" then return false end
  if tag:sub(-1) == ":" then return moverKey:sub(1, #tag) == tag end
  return tag == moverKey
end

-- does the schema have any row for this mover (or any layout row at all)?
function Settings:HasLayout(schema, moverKey)
  local section
  for _, row in ipairs(schema or {}) do
    if row.section then section = row end
    local tag = Settings.LayoutOf(row, section)
    if tag and (not moverKey or Settings.LayoutMatches(tag, moverKey)) then return true end
  end
  return false
end

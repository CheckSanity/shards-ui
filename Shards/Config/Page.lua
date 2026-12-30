local addonName, ns = ...

-- A settings page drawn from a schema (Core/Settings.lua): section headers,
-- one row per setting (label, description, control, "changed" dot, reset,
-- Reload / Game setting badges) and module-drawn blocks (previews, tables).
--
--   local page = ns.ConfigPage:Build(owner, schema, parent, width)
--   page:Layout() -> height     (rows shown by show() may change it)
--   page:Refresh()              re-read every value
--   page:Soon()                 the same once, on the next frame: however many changes came
--
-- owner: a module, or a table with .name and .db (General, Advanced).
-- parent.stacked (a small screen): a row's text takes the whole width and a wide
-- control stands under it; a switch or a short button stays on the right.

local Theme, Kit, Widgets, Settings = ns.Theme, ns.Kit, ns.Widgets, ns.Settings
local Page = {}
ns.ConfigPage = Page

local ROW_PAD_X, ROW_GAP, SECTION_GAP = 14, 2, 22
local RESET_W = 46
local BESIDE_W = 120 -- stacked: a control up to this wide stays beside the text

local function plain(v) return ns.Compat.Plain(v) or 0 end

local function controlFor(owner, row, parent, page)
  local function get(key) return Settings:Get(owner, row, key) end
  local function set(v, key)
    Settings:Set(owner, row, v, key)
    page:Soon()
  end
  local t = row.type
  if t == "toggle" then
    return Widgets:Switch(parent, function() return get() end, function(v) set(v) end)
  elseif t == "choice" or t == "select" then
    local options = Settings:Options(owner, row)
    local width = 0
    for _, o in ipairs(options) do width = width + #tostring(o[2]) * 7 + 22 end
    if t == "choice" and #options <= 5 and width <= 400 then
      return Widgets:Segments(parent, options, function() return get() end, function(v) set(v) end)
    end
    local dd = Kit:Dropdown(parent, row.width or 210, function()
      local items = {}
      for _, o in ipairs(Settings:Options(owner, row)) do
        table.insert(items, { text = o[2], checked = get() == o[1], func = function() set(o[1]) end })
      end
      return items
    end, function()
      local v = get()
      for _, o in ipairs(Settings:Options(owner, row)) do if o[1] == v then return o[2] end end
      return tostring(v or "")
    end)
    function dd:SetActive(v) self:SetEnabled(v); self:SetAlpha(v and 1 or 0.4) end
    return dd
  elseif t == "range" then
    return Widgets:Range(parent, { get = function() return get() end, set = function(v) set(v) end,
      min = row.min, max = row.max, step = row.step or 1, unit = row.unit, fmt = row.fmt, scale = row.scale })
  elseif t == "text" then
    return Widgets:Input(parent, row.width or 220, function() return get() end, function(v) set(v) end, row.placeholder)
  elseif t == "chips" then
    return Widgets:Chips(parent, row.items, function(key) return get(key) end, function(key, v) set(v, key) end, 380)
  elseif t == "button" then
    local b = Kit:Button(parent, row.button or row.label, row.variant or "secondary", function()
      if row.func then ns:SafeCall(owner.name .. ":" .. (row.button or "button"), row.func, owner) end
      page:Soon()
    end)
    function b:Refresh() end
    function b:SetActive(v) self:SetEnabled(v) end
    return b
  end
end

-- one setting row ---------------------------------------------------------

-- With a pad the whole row is one stop (Shards_Gamepad/Config/Quick.lua): A does what the
-- control is for, left / right change a number or a choice, X resets. Several
-- switches in one row (chips) stay stops of their own.
local function padRow(page, f, owner, row)
  local t, control = row.type, f.control
  local segments = control ~= nil and control.buttons ~= nil
  local function reset(out)
    if f.reset and f.reset:IsShown() then out.PAD3 = { "Reset", function() f.reset:Click() end } end
    return out
  end
  if t == "chips" and control then
    for _, chip in ipairs(control.chips) do
      chip.padActions = function(c)
        if not f.padOn then return reset({}) end
        return reset({ PAD1 = { Settings:Get(owner, row, c.key) and "Turn off" or "Turn on", function() c:Click() end } })
      end
      table.insert(page.padRows, chip)
    end
    return
  end
  f.padShape, f.padClip, f.padInfo = "row", true, true
  f.padActions = function()
    local out = {}
    if f.padOn and control then
      if t == "toggle" then
        out.PAD1 = { Settings:Get(owner, row) and "Turn off" or "Turn on", function() control:Click() end }
      elseif t == "button" then
        out.PAD1 = { row.button or row.label or "Select", function() control:Click() end }
      elseif t == "text" then
        out.PAD1 = { "Type", function() control:SetFocus() end }
      elseif segments and row.confirm then
        -- a choice that asks first: from a list, never by stepping over it
        out.PAD1 = { "Choose", function()
          local items = {}
          for _, o in ipairs(Settings:Options(owner, row)) do
            items[#items + 1] = { text = o[2], checked = Settings:Get(owner, row) == o[1], func = function()
              Settings:Set(owner, row, o[1])
              page:Soon()
            end }
          end
          Kit:Menu(control, items, { width = 180 })
        end }
      elseif segments then
        out.PAD1 = { "Next", function() control:Step(1, true) end }
      elseif t == "choice" or t == "select" then
        out.PAD1 = { "Choose", function() control:Click() end }
      end
    end
    return reset(out)
  end
  local steps = t == "range" or (segments and not row.confirm)
  if steps then
    f.padSide = function(_, step)
      if f.padOn then control:Step(step) end
      return true
    end
    f.padHints = function() return f.padOn and { PADDLEFT = "", PADDRIGHT = "Change" } or nil end
  end
  table.insert(page.padRows, f)
end

local function buildRow(page, owner, row, section)
  local f = CreateFrame("Frame", nil, page.frame)
  f.row, f.section = row, section
  f.bg = Widgets.Tex(f, "BACKGROUND", "settingsRow")
  f.bg:SetAllPoints()

  f.dot = Widgets.Tex(f, "ARTWORK", "warning")
  f.dot:SetSize(6, 6)
  f.label = Theme:CreateFontString(f, 13, "OVERLAY", nil, "semibold")
  f.label:SetJustifyH("LEFT")
  f.label:SetText(row.label or "")
  f.reloadBadge = Widgets:Badge(f, "Reload", "warning")
  f.cvarBadge = row.cvar and Widgets:Badge(f, "Game setting", "neutral") or nil
  f.desc = Theme:CreateFontString(f, 12, "OVERLAY", nil, "medium")
  f.desc:SetJustifyH("LEFT")
  f.desc:SetTextColor(Theme:Color("textMuted"))
  f.desc:SetText(row.desc or "")
  if f.desc.SetSpacing then f.desc:SetSpacing(2) end

  f.control = controlFor(owner, row, f, page)
  if f.control then
    f.control:SetParent(f)
    f.below = page.stacked and plain(f.control:GetWidth()) > BESIDE_W
    if f.below then
      f.control:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", ROW_PAD_X, 12)
    else
      f.control:SetPoint("RIGHT", f, "RIGHT", -(RESET_W + 8), 0)
    end
  end
  if row.type ~= "button" and row.type ~= "note" then
    f.reset = Kit:Button(f, "Reset", "ghost", function()
      Settings:Reset(owner, row)
      page:Soon()
    end, RESET_W)
    if f.below then f.reset:SetPoint("BOTTOMRIGHT", -6, 12) else f.reset:SetPoint("RIGHT", -6, 0) end
  end
  if page.padRows then padRow(page, f, owner, row) end

  function f:Measure(width)
    local cw = self.control and plain(self.control:GetWidth()) or 0
    local textW = self.below and width - ROW_PAD_X * 2 or width - ROW_PAD_X - cw - RESET_W - 30
    self.label:SetWidth(0)
    self.desc:SetWidth(math.max(160, textW))
    local h = 20 + plain(self.label:GetStringHeight())
    if (row.desc or "") ~= "" then h = h + 3 + plain(self.desc:GetStringHeight()) end
    if self.below then h = h + plain(self.control:GetHeight()) + 12
    elseif self.control then h = math.max(h, plain(self.control:GetHeight()) + 16) end
    self:SetHeight(math.max(44, math.floor(h + 0.5)))
  end

  function f:Refresh()
    local active = page:SectionOn(section) and (not row.enable or row.enable(owner) ~= false)
    self.padOn = active
    if self.control then
      if self.control.Refresh then self.control:Refresh() end
      if self.control.SetActive then self.control:SetActive(active) end
    end
    self.label:SetAlpha(active and 1 or 0.45)
    self.desc:SetAlpha(active and 1 or 0.6)
    local changed = not Settings:IsDefault(owner, row)
    self.dot:SetShown(changed)
    if self.reset then self.reset:SetShown(changed) end
    self.label:ClearAllPoints()
    local top = ((row.desc or "") ~= "" or self.below) and -10 or nil
    if top then
      self.label:SetPoint("TOPLEFT", ROW_PAD_X + (changed and 12 or 0), top)
    else
      self.label:SetPoint("LEFT", ROW_PAD_X + (changed and 12 or 0), 0)
    end
    self.dot:ClearAllPoints()
    self.dot:SetPoint("RIGHT", self.label, "LEFT", -6, 0)
    -- reload: any key of this row waiting for a reload
    local pending = false
    if row.type == "chips" then
      for _, it in ipairs(row.items or {}) do
        if ns.Reload:IsPending(owner.name .. "." .. it[1]) then pending = true end
      end
    elseif row.key or row.cvar then
      pending = ns.Reload:IsPending(owner.name .. "." .. (row.key or row.cvar))
    end
    local anchor = self.label
    self.reloadBadge:ClearAllPoints()
    self.reloadBadge:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
    self.reloadBadge:SetShown(pending)
    if pending then anchor = self.reloadBadge end
    if self.cvarBadge then
      self.cvarBadge:ClearAllPoints()
      self.cvarBadge:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
    end
    self.desc:ClearAllPoints()
    self.desc:SetPoint("TOPLEFT", self.label, "BOTTOMLEFT", changed and -12 or 0, -3)
  end
  return f
end

-- section header ------------------------------------------------------------

local function buildHeader(page, owner, section)
  local f = CreateFrame("Frame", nil, page.frame)
  f.title = Theme:CreateFontString(f, 13, "OVERLAY", nil, "semibold")
  f.title:SetPoint("TOPLEFT", 2, 0)
  f.title:SetJustifyH("LEFT")
  f.title:SetText(section.section)
  if section.cvar then
    f.badge = Widgets:Badge(f, "Game settings", "neutral")
    f.badge:SetPoint("LEFT", f.title, "RIGHT", 8, 0)
  end
  f.desc = Theme:CreateFontString(f, 12, "OVERLAY", nil, "medium")
  f.desc:SetJustifyH("LEFT")
  f.desc:SetTextColor(Theme:Color("textMuted"))
  f.desc:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.desc:SetText(section.desc or "")
  if section.toggle then
    f.switch = Widgets:Switch(page.frame, function() return Settings:Get(owner, section, section.toggle) end,
      function(v) Settings:Set(owner, section, v, section.toggle); page:Soon() end)
    f.switch:SetParent(f)
    f.switch:SetPoint("TOPRIGHT", -6, 0)
  end
  function f:Measure(width)
    self.desc:SetWidth(width - 70)
    local h = plain(self.title:GetStringHeight())
    if (section.desc or "") ~= "" then h = h + 3 + plain(self.desc:GetStringHeight()) end
    self:SetHeight(math.floor(h + 8.5))
  end
  function f:Refresh()
    if self.switch then self.switch:Refresh() end
  end
  return f
end

--------------------------------------------------------------------------

-- filter(row, section) -> include? (rows); sections show when one of their
-- rows does, or when filter(nil, section) says so (custom blocks, toggles)
local built = setmetatable({}, { __mode = "k" }) -- every page there is

function Page:Build(owner, schema, parent, width, filter)
  local page = setmetatable({ owner = owner, items = {}, width = width }, { __index = self.Mixin })
  built[page] = true
  page.frame = CreateFrame("Frame", nil, parent)
  page.frame:SetWidth(width)
  page.padRows = parent.padWalk and {} or nil -- the settings window with a pad
  page.stacked = parent.stacked
  -- which rows and sections pass the filter
  local keep, keepSection = {}, {}
  do
    local sec
    for _, row in ipairs(schema or {}) do
      if row.section then
        sec = row
        if not filter or filter(nil, row) then keepSection[row] = true end
      elseif not filter or filter(row, sec) then
        keep[row] = true
        if sec then keepSection[sec] = true end
      end
    end
  end
  local section
  for _, row in ipairs(schema or {}) do
    if row.section and not keepSection[row] then
      section = nil
    elseif not row.section and not keep[row] then
      -- filtered out
    elseif row.section then
      section = row
      local header = buildHeader(page, owner, row)
      table.insert(page.items, { kind = "header", frame = header, section = row })
      if row.custom then
        local ok, block = ns:SafeCall(owner.name .. ":custom", row.custom, owner, page.frame, width, page)
        if ok and block then
          block:SetParent(page.frame)
          table.insert(page.items, { kind = "block", frame = block, section = row })
        end
      end
    else
      local f = buildRow(page, owner, row, section)
      table.insert(page.items, { kind = "row", frame = f, section = section, row = row })
    end
  end
  return page
end

Page.Mixin = {}
local Mixin_ = Page.Mixin

function Mixin_:SectionOn(section)
  if not section or not section.toggle then return true end
  return Settings:Get(self.owner, section, section.toggle) and true or false
end

local function visible(owner, spec)
  if not spec then return true end
  if not ns.Input:Fits(spec.only) then return false end -- a row or section for the other input
  return not spec.show or spec.show(owner) ~= false
end

local function isUp(page, it)
  return visible(page.owner, it.section) and (it.kind ~= "row" or visible(page.owner, it.row))
    and not (it.row and it.row.advanced and not page.advanced)
end

-- place everything top to bottom; returns the height
function Mixin_:Layout()
  local y, prevKind = 0, nil
  local head = 0 -- the pad on a section's first row: its title shows too
  local width = self.width
  for _, it in ipairs(self.items) do
    local show = isUp(self, it)
    it.up = show
    it.frame:SetShown(show)
    if show then
      if it.kind == "header" then
        if prevKind then y = y + SECTION_GAP end
        it.frame:SetWidth(width)
        it.frame:Measure(width)
      elseif it.kind == "row" then
        it.frame:SetWidth(width)
        it.frame:Measure(width)
        if prevKind == "row" or prevKind == "block" then y = y + ROW_GAP end
      elseif it.kind == "block" then
        if prevKind == "row" then y = y + ROW_GAP end
      end
      it.frame:ClearAllPoints()
      it.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 0, -y)
      y = y + plain(it.frame:GetHeight())
      prevKind = it.kind
      local h = plain(it.frame:GetHeight())
      it.tall = h
      if it.kind == "row" then it.frame.padMargin = math.max(26, head + 12) end
      head = it.kind == "header" and h or 0
    end
  end
  self.frame:SetHeight(math.max(1, y))
  self.height, self.stale = y, nil
  return y
end

-- what the pad stops at on this page (only the settings window with a pad)
function Mixin_:PadRows() return self.padRows or {} end

function Mixin_:HasAdvanced()
  for _, it in ipairs(self.items) do
    if it.row and it.row.advanced then return true end
  end
  return false
end

-- the same rows are up and every drawn block is as tall as when it was placed
function Mixin_:IsPlaced()
  if not self.height or self.stale then return false end
  for _, it in ipairs(self.items) do
    if isUp(self, it) ~= it.up then return false end
    if it.up and it.kind == "block" and plain(it.frame:GetHeight()) ~= it.tall then return false end
  end
  return true
end

function Mixin_:Soon()
  if self.due then return end
  self.due = true
  C_Timer.After(0, function()
    if self.due then ns:SafeCall("Page:refresh", self.Refresh, self) end
  end)
end

function Mixin_:Refresh()
  self.due = nil
  for _, it in ipairs(self.items) do
    if it.frame.Refresh then it.frame:Refresh() end
  end
  if self:IsPlaced() then return end
  local h = self.height
  self:Layout()
  if self.onResize and h ~= self.height then self.onResize(self.height) end
end

-- y offset of the first row whose key or label matches (search jumps)
function Mixin_:Find(text)
  for _, it in ipairs(self.items) do
    if it.row and it.frame:IsShown() and (it.row.key == text or it.row.label == text) then
      local _, _, _, _, y = it.frame:GetPoint(1)
      return -(y or 0), it.frame
    end
  end
end

-- the rows are as tall as their words, which break elsewhere at another UI scale
ns:RegisterCallback("SCALE_CHANGED", Page, function()
  for page in pairs(built) do
    page.stale = true
    if page.frame:IsVisible() then page:Soon() end
  end
end)

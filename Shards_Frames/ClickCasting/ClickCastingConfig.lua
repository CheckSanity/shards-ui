local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Click Casting — the bindings grid on its settings page (the "Bindings"
-- custom row of its schema, ClickCasting.lua). Columns are mouse buttons,
-- rows are modifiers; each slot opens a picker (actions, ranks, then your
-- spells in a column per spellbook tab) or takes a spell dragged from the spellbook.

local Theme, Widgets, Kit = ns.Theme, ns.Widgets, ns.Kit
local M = ns:GetModule("ClickCasting")

local PAGE_KEY = "ClickCasting"
local PAD_X, LABEL_W, GAP, CELL_H, HEAD_H = 14, 52, 4, 40, 22

local function rebuild() ns.Config:RebuildPage(PAGE_KEY) end

local function text(parent, size, weight, colorKey)
  local fs = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight)
  fs:SetJustifyH("LEFT")
  fs:SetTextColor(Theme:Color(colorKey))
  return fs
end

-- the spell on the cursor (dragged from the spellbook or an action button)
local function cursorSpell()
  local kind, _, _, spellID = GetCursorInfo()
  if kind ~= "spell" or not spellID then return nil end
  local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
  return info and info.name
end

--------------------------------------------------------------------------
-- The picker a slot opens: a strip of actions (and the spell's ranks) on
-- top, then your spells in columns, one per spellbook tab (a long tab
-- continues in a second column). Closes on a pick, Escape or a click elsewhere.
--------------------------------------------------------------------------

local P_PAD, COL_W, COL_GAP, ROW_H, MAX_ROWS, CHIP_H = 12, 172, 10, 22, 14, 24

local picker

local function chip(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(CHIP_H)
  b.bg = Widgets.Tex(b, "BACKGROUND", "raised")
  b.bg:SetAllPoints()
  b.text = text(b, 12, "medium", "text")
  b.text:SetPoint("CENTER")
  b:SetScript("OnEnter", function(self) if not self.on then self.bg:SetVertexColor(Theme:Color("raisedHover")) end end)
  b:SetScript("OnLeave", function(self) if not self.on then self.bg:SetVertexColor(Theme:Color("raised")) end end)
  return b
end

local function row(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(COL_W, ROW_H)
  b.bg = Widgets.Tex(b, "BACKGROUND", "raisedHover")
  b.bg:SetAllPoints()
  b.bg:Hide()
  b.bar = Widgets.Tex(b, "ARTWORK", "text") -- the picked spell: 2 px bar on the left (list-row focus style)
  b.bar:SetPoint("TOPLEFT")
  b.bar:SetPoint("BOTTOMLEFT")
  b.bar:SetWidth(2)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(16, 16)
  b.icon:SetPoint("LEFT", 6, 0)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.text = text(b, 12, "medium", "text")
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
  b.text:SetPoint("RIGHT", -4, 0)
  b.text:SetWordWrap(false)
  b:SetScript("OnEnter", function(self) self.bg:Show() end)
  b:SetScript("OnLeave", function(self) if not self.on then self.bg:Hide() end end)
  return b
end

local function setOn(b, on)
  b.on = on
  if b.bar then
    b.bar:SetShown(on)
    b.bg:SetShown(on)
  else
    b.bg:SetVertexColor(Theme:Color(on and "primary" or "raised"))
    b.text:SetTextColor(Theme:Color(on and "primaryText" or "text"))
  end
end

local function createPicker()
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  Kit:Panel(f)
  f.title = text(f, 13, "semibold", "text")
  f.title:SetPoint("TOPLEFT", P_PAD, -P_PAD)
  f.chips, f.rows, f.labels = {}, {}, {}
  -- a click anywhere else closes it
  f:SetScript("OnUpdate", function(self)
    if self.owner and not self.owner:IsVisible() then self:Hide() return end -- settings closed or page rebuilt
    if (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) and not self:IsMouseOver()
      and not (self.owner and self.owner:IsMouseOver()) then
      self:Hide()
    end
  end)
  -- Escape closes it; every other key goes on to the game
  f:EnableKeyboard(true)
  f:SetPropagateKeyboardInput(true)
  f:SetScript("OnKeyDown", function(self, key)
    if key == "ESCAPE" and not InCombatLockdown() then
      self:SetPropagateKeyboardInput(false)
      self:Hide()
    end
  end)
  f:SetScript("OnShow", function(self) if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end end)
  return f
end

function M:OpenPicker(cell, mod, button)
  picker = picker or createPicker()
  local f = picker
  if f:IsShown() and f.owner == cell then f:Hide() return end
  f.owner = cell
  for _, b in ipairs(f.chips) do b:Hide() end
  for _, b in ipairs(f.rows) do b:Hide() end
  for _, l in ipairs(f.labels) do l:Hide() end
  local nChip, nRow, nLabel = 0, 0, 0
  local chipsRight = 0 -- widest chip strip, so the panel fits it
  local function label(msg, x, y)
    nLabel = nLabel + 1
    local l = f.labels[nLabel] or text(f, 11, "semibold", "textMuted")
    f.labels[nLabel] = l
    l:ClearAllPoints()
    l:SetPoint("TOPLEFT", x, -y)
    l:SetText(msg)
    l:Show()
  end
  local current = self:Binding(mod.key, button.key)
  local function pick(b)
    self:SetBinding(mod.key, button.key, b)
    cell:Refresh()
    f:Hide()
  end

  f.title:SetText((mod.key ~= "" and (mod.label .. " + ") or "") .. button.label)
  local y = P_PAD + 22

  -- a strip of chips; returns the next y
  local function strip(title, entries)
    label(title, P_PAD, y)
    local x, top = P_PAD, y + 16
    for _, e in ipairs(entries) do
      nChip = nChip + 1
      local c = f.chips[nChip] or chip(f)
      f.chips[nChip] = c
      c.text:SetText(e.label)
      c:SetWidth(math.max(56, (ns.Compat.Plain(c.text:GetStringWidth()) or 40) + 20))
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", x, -top)
      setOn(c, e.on)
      c:SetScript("OnClick", function() pick(e.binding) end)
      c:Show()
      x = x + c:GetWidth() + 6
    end
    chipsRight = math.max(chipsRight, x - 6)
    return top + CHIP_H + 12
  end

  -- ranks of the current spell
  if current and current.kind == "spell" then
    local ranks = self:Ranks(current.spell)
    if ranks and #ranks > 1 then
      local entries = { { label = "Highest", on = not current.id, binding = { kind = "spell", spell = current.spell } } }
      for i = #ranks, 1, -1 do
        local r = ranks[i]
        entries[#entries + 1] = { label = (r.rank or ("#" .. i)):gsub("Rank ", "R"), on = current.id == r.id,
          binding = { kind = "spell", spell = current.spell, id = r.id } }
      end
      y = strip("Rank of " .. current.spell, entries)
    end
  end

  -- actions
  local actions = {}
  for _, a in ipairs(self.ACTIONS) do
    actions[#actions + 1] = { label = a.label, on = current ~= nil and current.kind == a.kind, binding = { kind = a.kind } }
  end
  actions[#actions + 1] = { label = "Nothing", on = current == nil, binding = nil }
  y = strip("Actions", actions)

  -- spells: one column per spellbook tab (long tabs wrap into another column)
  local col, colsTop, maxRows = 0, y, 0
  for _, line in ipairs(self:Spellbook()) do
    local i = 0
    while i < #line.spells do
      local x = P_PAD + col * (COL_W + COL_GAP)
      label(i == 0 and line.name or (line.name .. " (more)"), x, colsTop)
      local count = math.min(MAX_ROWS, #line.spells - i)
      for r = 1, count do
        local s = line.spells[i + r]
        nRow = nRow + 1
        local b = f.rows[nRow] or row(f)
        f.rows[nRow] = b
        b.icon:SetTexture(self:SpellIcon(s.name))
        b.text:SetText(s.name)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -(colsTop + 16 + (r - 1) * ROW_H))
        setOn(b, current ~= nil and current.kind == "spell" and current.spell == s.name)
        b:SetScript("OnClick", function() pick({ kind = "spell", spell = s.name }) end)
        b:Show()
      end
      maxRows = math.max(maxRows, count)
      i = i + count
      col = col + 1
    end
  end
  if col == 0 then
    label("Your spellbook is empty or still loading.", P_PAD, colsTop)
    col, maxRows = 1, 1
  end

  local width = math.max(P_PAD * 2 + col * COL_W + (col - 1) * COL_GAP, chipsRight + P_PAD, 300)
  f:SetSize(width, colsTop + 16 + maxRows * ROW_H + P_PAD)
  f:ClearAllPoints()
  f:SetPoint("RIGHT", UIParent, "RIGHT", -16, 0) -- docked to the screen edge: never covers the grid
  f:Show()
  f:Raise()
end

-- A grid of slots: one column per button (mouse buttons, or your keys), one
-- row per modifier. Cells are sized for the mouse grid's column count so both
-- grids line up. Returns the frame and its height so far (the caller adds a note).
function M:BuildSlotGrid(f, width, buttons, top)
  local cells = {}
  local cols = #self.BUTTONS
  local cellW = math.floor((width - PAD_X * 2 - LABEL_W - GAP * cols) / cols)

  -- column titles; a key's title removes the key on right-click
  for i, b in ipairs(buttons) do
    local x = PAD_X + LABEL_W + GAP + (i - 1) * (cellW + GAP)
    if b.isKey then
      local h = CreateFrame("Button", nil, f)
      h:SetSize(cellW, HEAD_H)
      h:SetPoint("TOPLEFT", x, -top)
      h:RegisterForClicks("RightButtonUp")
      local fs = text(h, 11, "semibold", "text")
      fs:SetPoint("LEFT", 0, 0)
      fs:SetPoint("RIGHT", 0, 0)
      fs:SetText(b.label)
      h:SetScript("OnClick", function() M:RemoveKey(b.bindKey); rebuild() end)
      h:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(b.label)
        GameTooltip:AddLine("Right-click: remove this key and its bindings.", Theme:Color("textSecondary"))
        GameTooltip:Show()
      end)
      h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    else
      local fs = text(f, 11, "semibold", "textMuted")
      fs:SetPoint("TOPLEFT", x, -(top + 4))
      fs:SetWidth(cellW)
      fs:SetText(b.label)
    end
  end

  local y = top + HEAD_H
  for _, mod in ipairs(self.MODS) do
    local rowBg = Widgets.Tex(f, "BACKGROUND", "settingsRow")
    rowBg:SetPoint("TOPLEFT", 0, -y)
    rowBg:SetSize(width, CELL_H + 8)
    local label = text(f, 12, "semibold", "text")
    label:SetPoint("LEFT", f, "TOPLEFT", PAD_X, -(y + 4 + CELL_H / 2))
    label:SetText(mod.label)

    for i, b in ipairs(buttons) do
      local cell = CreateFrame("Button", nil, f)
      cell:SetSize(cellW, CELL_H)
      cell:SetPoint("TOPLEFT", PAD_X + LABEL_W + GAP + (i - 1) * (cellW + GAP), -(y + 4))
      cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      cell.bg = Widgets.Tex(cell, "BACKGROUND", "raised")
      cell.bg:SetAllPoints()
      cell.icon = cell:CreateTexture(nil, "ARTWORK")
      cell.icon:SetSize(16, 16)
      cell.icon:SetPoint("TOPLEFT", 5, -5)
      cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      cell.label = text(cell, 11, "medium", "text")
      cell.label:SetPoint("TOPLEFT", 5, -23)
      cell.label:SetPoint("RIGHT", -4, 0)
      cell.label:SetWordWrap(false)
      cell.newRank = cell:CreateTexture(nil, "OVERLAY")
      cell.newRank:SetSize(6, 6)
      cell.newRank:SetPoint("TOPRIGHT", -5, -5)
      cell.newRank:SetColorTexture(Theme:Color("warning"))

      function cell:Refresh()
        local bind = M:Binding(mod.key, b.key)
        local isSpell = bind and bind.kind == "spell"
        cell.icon:SetShown(isSpell and true or false)
        if isSpell then cell.icon:SetTexture(M:SpellIcon(bind.spell)) end
        cell.label:SetText(M:SlotText(bind))
        -- a spell you no longer know is greyed
        cell.label:SetTextColor(Theme:Color((isSpell and not M:Knows(bind.spell)) and "textMuted" or "text"))
        cell.newRank:SetShown(M:HasNewerRank(bind))
      end

      local function take()
        local name = cursorSpell()
        if not name then return false end
        ClearCursor()
        M:SetBinding(mod.key, b.key, { kind = "spell", spell = name })
        cell:Refresh()
        return true
      end
      cell:SetScript("OnReceiveDrag", take)
      cell:SetScript("OnClick", function(self, mouse)
        if take() then return end
        if mouse == "RightButton" then -- right-click clears
          M:SetBinding(mod.key, b.key, nil)
          self:Refresh()
          return
        end
        M:OpenPicker(self, mod, b)
      end)
      cell:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(Theme:Color("raisedHover"))
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local bind = M:Binding(mod.key, b.key)
        GameTooltip:SetText((mod.key ~= "" and (mod.label .. " + ") or "") .. b.label)
        if bind and bind.kind == "spell" then
          GameTooltip:AddLine(bind.spell .. (bind.id and (" · " .. (M:RankText(bind.id) or "fixed rank")) or " · highest rank"), 1, 1, 1)
          if M:HasNewerRank(bind) then GameTooltip:AddLine("You know a higher rank now.", Theme:Color("warning")) end
          if not M:Knows(bind.spell) then GameTooltip:AddLine("You don't know this spell: the slot does nothing.", Theme:Color("textMuted")) end
        end
        GameTooltip:AddLine("Click: choose. Right-click: clear. Drop a spell here to bind it.", Theme:Color("textSecondary"))
        GameTooltip:Show()
      end)
      cell:SetScript("OnLeave", function(self)
        self.bg:SetVertexColor(Theme:Color("raised"))
        GameTooltip:Hide()
      end)
      cell:Refresh()
      table.insert(cells, cell)
    end
    y = y + CELL_H + 8 + 2
  end
  f.cells = cells
  function f:Refresh()
    for _, c in ipairs(cells) do c:Refresh() end
  end
  return y
end

local function note(f, width, y, msg)
  local fs = text(f, 11, "medium", "textMuted")
  fs:SetPoint("TOPLEFT", PAD_X, -(y + 6))
  fs:SetWidth(width - PAD_X * 2)
  fs:SetText(msg)
  return y + 6 + 30
end

-- the mouse grid (Bindings section)
function M:BuildGrid(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width)
  local y = self:BuildSlotGrid(f, width, self.BUTTONS, 0)
  y = note(f, width, y, "An amber dot: you picked a rank and know a higher one now. Changes made in combat apply when it ends.")
  f:SetHeight(y)
  return f
end

--------------------------------------------------------------------------
-- Keys: "Add key" listens for the next key you press
--------------------------------------------------------------------------

local capture -- one invisible frame that takes the next key press

local function listen(button, onKey)
  if InCombatLockdown() then return end -- keyboard capture is locked in combat
  if not capture then
    capture = CreateFrame("Frame", nil, UIParent)
    capture:SetSize(1, 1) -- shown and sized, so it gets the keyboard
    capture:SetPoint("TOPLEFT")
  end
  capture:SetFrameStrata("TOOLTIP")
  capture:EnableKeyboard(true)
  capture:SetPropagateKeyboardInput(false)
  capture:SetScript("OnKeyDown", function(self, key)
    if key == "LSHIFT" or key == "RSHIFT" or key == "LCTRL" or key == "RCTRL" or key == "LALT" or key == "RALT" then
      return -- modifiers are the grid's rows: wait for the real key
    end
    self:Hide()
    if key ~= "ESCAPE" then onKey(key) else button:Refresh() end
  end)
  if capture.EnableGamePadButton then
    -- a pad button isn't a key for these: it cancels
    capture:EnableGamePadButton(true)
    capture:SetScript("OnGamePadButtonDown", function(self) self:Hide(); button:Refresh() end)
  end
  capture:SetScript("OnHide", function(self)
    self:EnableKeyboard(false)
    if self.EnableGamePadButton then self:EnableGamePadButton(false) end
  end)
  capture:Show()
  button:SetLabel("Press a key... (Esc: cancel)", true)
end

function M:BuildKeyGrid(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width)
  local keys = self:KeyButtons()

  local add
  add = Kit:Button(f, "Add key", "secondary", function()
    listen(add, function(key)
      if not self:AddKey(key) then
        add:Refresh()
        UIErrorsFrame:AddMessage(#self:CharDB().keys >= self.MAX_KEYS and ("Up to " .. self.MAX_KEYS .. " keys.")
          or ((GetBindingText and GetBindingText(key) or key) .. " can't be added (already there, or a modifier)."), 1, 0.3, 0.3)
        return
      end
      rebuild()
    end)
  end, 200)
  function add:Refresh() self:SetLabel("Add key", true) end
  add:SetPoint("TOPLEFT", PAD_X, -4)
  local count = text(f, 11, "medium", "textMuted")
  count:SetPoint("LEFT", add, "RIGHT", 10, 0)
  count:SetText(("%d of %d keys. Right-click a key's name to remove it."):format(#keys, self.MAX_KEYS))
  local y = 4 + Kit.BUTTON_H + 8

  if #keys > 0 then
    y = self:BuildSlotGrid(f, width, keys, y)
    y = note(f, width, y, "While the mouse is over a frame these keys cast on it and leave your action bars alone; anywhere else they work as usual.")
  end
  f:SetHeight(y)
  return f
end

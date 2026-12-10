local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Buff Reminders (MissingBuffs) — the per-character check table on its
-- settings page: a block the module draws itself (the "Reminders" section of
-- its schema, MissingBuffs.lua). Lists the checks that are on: each can be told when to show,
-- hidden with its eye (kept in the list) or removed with its trash button; checks are per character (class, role, professions).

local Theme, Widgets, Kit = ns.Theme, ns.Widgets, ns.Kit
local M = ns:GetModule("MissingBuffs")
local Catalogue = ns.MissingBuffsCatalogue

local PAGE_KEY = "MissingBuffs"
local WHEN = { { "always", "Always" }, { "combat", "In combat" }, { "ooc", "Out of combat" } }
local WHEN_LABEL = { always = "Always", combat = "In combat", ooc = "Out of combat" }

local PAD_X, ROW_GAP = 14, 2
local WHEN_W, PICK_W, COL_GAP = 130, 140, 10

local function rebuild() ns.Config:RebuildPage(PAGE_KEY) end
local function plain(v) return ns.Compat.Plain(v) or 0 end

local function text(parent, size, weight, colorKey)
  local fs = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight)
  fs:SetJustifyH("LEFT")
  fs:SetTextColor(Theme:Color(colorKey))
  return fs
end

--------------------------------------------------------------------------
-- Confirmations: a new setup or a reset puts your on / off choices back
--------------------------------------------------------------------------

local function confirm(message, onAccept)
  StaticPopupDialogs["SHARDS_BUFFS_CONFIRM"] = StaticPopupDialogs["SHARDS_BUFFS_CONFIRM"] or {
    text = "%s",
    button1 = OKAY or "OK",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then data() end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
  }
  ns.Popup:Show("SHARDS_BUFFS_CONFIRM", message, nil, onAccept)
end

function M:ConfirmRole(role)
  local label = role
  for _, r in ipairs(self:Roles()) do if r[1] == role then label = r[2] end end
  confirm(("Switch Buff Reminders to the %s setup?\nYour on / off choices for this character's checks go back to that setup's defaults.")
    :format(label), function()
    self:SetRole(role)
    rebuild()
  end)
end

function M:ConfirmResetChecks()
  confirm("Put every Buff Reminders check back to its default for this setup?\nYour own checks are kept.", function()
    self:ResetChecks()
    rebuild()
  end)
end

--------------------------------------------------------------------------
-- Live apply for the look rows (profile settings)
--------------------------------------------------------------------------

function M:OnSettingChanged(key)
  if key == "role" then return end
  if key == "size" or key == "maxIcons" then self:ApplyLayout() else self:Update() end
end

--------------------------------------------------------------------------
-- The reminder list: what you are reminded of on this character. Remove a
-- row to stop it (the eye only hides it, keeping it listed), add a class check (or your own buff) back from the menu
-- under the list, or put the class's defaults back.
--------------------------------------------------------------------------

local ICON = 24
local ICON_BTN = 28 -- eye and trash buttons
local ICON_GAP = 4

function M:BuildCheckTable(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetWidth(width)
  local refreshers = {}
  local y = 0

  local trashX = width - PAD_X - ICON_BTN
  local eyeX = trashX - ICON_GAP - ICON_BTN
  local pickX = eyeX - COL_GAP - PICK_W
  local whenX = pickX - COL_GAP - WHEN_W
  local iconX = PAD_X
  local nameX = iconX + ICON + 10
  local nameW = math.max(120, whenX - COL_GAP - nameX)

  local function background(h)
    local bg = Widgets.Tex(f, "BACKGROUND", "settingsRow")
    bg:SetPoint("TOPLEFT", 0, -y)
    bg:SetSize(width, h)
    return bg
  end

  -- sort: what is on goes in the list, what is off goes in the Add menu
  local hidden = 0
  local onBy, offBy = {}, {}
  for _, r in ipairs(self.rules or {}) do
    if r.known and not r.merged then
      local into = self:IsOn(r.def) and onBy or offBy
      into[r.def.group] = into[r.def.group] or {}
      table.insert(into[r.def.group], r)
    elseif not r.known then
      hidden = hidden + 1
    end
  end

  local function titleOf(r)
    local title = self:RuleTitle(r)
    if r.mergedWith then title = title .. " or " .. self:RuleTitle(r.mergedWith) end
    return title
  end

  -- column titles
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", 0, 0)
  head:SetSize(width, 22)
  local function column(label, x)
    local fs = text(head, 11, "semibold", "textMuted")
    fs:SetPoint("LEFT", x, 0)
    fs:SetText(label)
  end
  column("Reminder", nameX)
  column("When", whenX)
  column("Click casts", pickX)
  y = 22

  local shown = 0
  for _, g in ipairs(Catalogue.groups) do
    local list = onBy[g.key]
    if list then
      -- group heading
      y = y + (shown > 0 and 8 or 0)
      local gl = text(f, 11, "semibold", "textMuted")
      gl:SetPoint("TOPLEFT", PAD_X, -(y + 6))
      gl:SetText(g.label:upper())
      y = y + 24

      for _, r in ipairs(list) do
        shown = shown + 1
        local def = r.def
        local name = text(f, 12, "semibold", "text")
        name:SetWidth(nameW)
        name:SetWordWrap(true)
        name:SetText(titleOf(r))
        local h = plain(name:GetStringHeight())
        local note
        if def.note then
          note = text(f, 11, "medium", "textMuted")
          note:SetWidth(nameW)
          note:SetText(def.note)
          h = h + 2 + plain(note:GetStringHeight())
        end
        local rowH = math.max(40, math.floor(h + 16.5))
        y = y + ROW_GAP
        background(rowH)
        local top = y
        local mid = -(top + rowH / 2)
        name:SetPoint("TOPLEFT", nameX, -(top + math.floor((rowH - h) / 2 + 0.5)))
        if note then note:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2) end

        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ICON, ICON)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetTexture(self:RuleIcon(r))
        icon:SetPoint("LEFT", f, "TOPLEFT", iconX, mid)

        -- a hidden reminder (eye off) stays in the list, dimmed
        local function dim()
          local a = self:IsHidden(def) and 0.45 or 1
          icon:SetAlpha(a)
          name:SetAlpha(a)
          if note then note:SetAlpha(a) end
        end
        dim()

        local when
        when = Kit:Dropdown(f, WHEN_W, function()
          local items = {}
          for _, w in ipairs(WHEN) do
            items[#items + 1] = { text = w[2], checked = function() return self:When(def) == w[1] end,
              func = function() self:SetWhen(def, w[1]); when:Refresh() end }
          end
          return items
        end, function() return WHEN_LABEL[self:When(def)] or WHEN_LABEL.always end)
        when:SetPoint("LEFT", f, "TOPLEFT", whenX, mid)
        table.insert(refreshers, when)

        if #r.castList > 1 then
          local pick
          pick = Kit:Dropdown(f, PICK_W, function()
            local items = { { text = "Click casts", isTitle = true } }
            for _, n in ipairs(r.castList) do
              items[#items + 1] = { text = n, checked = function() return self:CastName(r) == n end,
                func = function() self:SetPick(r, n); pick:Refresh() end }
            end
            return items
          end, function() return self:CastName(r) or "" end)
          pick:SetPoint("LEFT", f, "TOPLEFT", pickX, mid)
          table.insert(refreshers, pick)
        end

        -- the eye: shown or hidden, the row stays
        local eye = Kit:IconButton(f, "eye", "Shown", "Click to hide this reminder. It stays in the list.", nil, ICON_BTN)
        local function paintEye()
          local on = not self:IsHidden(def)
          eye.icon:SetTexture(Kit.ICONS .. (on and "eye" or "eye-off"))
          eye.hintTitle = on and "Shown" or "Hidden"
          eye.hintText = on and "Click to hide this reminder. It stays in the list."
            or "Click to show this reminder again."
          dim()
        end
        eye:SetScript("OnClick", function(b)
          self:SetHidden(def, not self:IsHidden(def))
          paintEye()
          if b:IsMouseOver() then ns.Hint:Show(b, b.hintTitle, b.hintText) end
        end)
        paintEye()
        eye:SetPoint("LEFT", f, "TOPLEFT", eyeX, mid)

        -- the trash: your own checks are deleted; class checks go back to the Add menu
        local trash = Kit:IconButton(f, "trash", "Remove",
          def.custom and "Delete this reminder." or "Take it out of the list. Add it back from the menu below.",
          function()
            local what = titleOf(r)
            confirm(def.custom and ("Delete the %s reminder?"):format(what)
              or ("Remove the %s reminder?\nYou can add it back from \"Add a class check\"."):format(what), function()
              if def.custom then self:RemoveCustom(def.custom) else self:SetOn(def, false) end
              rebuild()
            end)
          end, ICON_BTN)
        trash:SetPoint("LEFT", f, "TOPLEFT", trashX, mid)

        y = y + rowH
      end
    end
  end

  if shown == 0 then
    y = y + ROW_GAP
    background(40)
    local empty = text(f, 12, "medium", "textMuted")
    empty:SetPoint("LEFT", f, "TOPLEFT", PAD_X, -(y + 20))
    empty:SetText("No reminders. Add one below, or reset to your class defaults.")
    y = y + 40
  end

  -- add a class check (or one of your own you switched off), or your own buff
  y = y + 12
  background(48)
  local addMenu = Kit:Dropdown(f, 200, function()
    local items = {}
    for _, g in ipairs(Catalogue.groups) do
      local list = offBy[g.key]
      if list then
        items[#items + 1] = { text = g.label, isTitle = true }
        for _, r in ipairs(list) do
          items[#items + 1] = { text = titleOf(r), icon = self:RuleIcon(r),
            func = function() self:SetOn(r.def, true); rebuild() end }
        end
      end
    end
    if #items == 0 then
      items[1] = { text = "Every class check is in the list", disabled = true }
    end
    return items
  end, function() return "Add a class check" end)
  addMenu:SetPoint("LEFT", f, "TOPLEFT", PAD_X, -(y + 24))

  local pending = ""
  local input = Widgets:Input(f, 170, function() return pending end, function(v) pending = v end,
    "Your own: spell name or ID")
  input:SetPoint("LEFT", addMenu, "RIGHT", 16, 0)
  local function add()
    pending = input:GetText() or ""
    if self:AddCustom(pending) then
      pending = ""
      rebuild()
    end
  end
  input:SetScript("OnEnterPressed", function(eb) eb:ClearFocus(); add() end)
  local addB = Kit:Button(f, "Add", "secondary", add)
  addB:SetPoint("LEFT", input, "RIGHT", 8, 0)

  local reset = Kit:Button(f, "Reset to class defaults", "ghost", function() self:ConfirmResetChecks() end)
  reset:SetPoint("RIGHT", f, "TOPRIGHT", -PAD_X, -(y + 24))
  y = y + 48

  if hidden > 0 then
    local more = text(f, 11, "medium", "textMuted")
    more:SetPoint("TOPLEFT", PAD_X, -(y + 8))
    more:SetWidth(width - PAD_X * 2)
    more:SetText(hidden == 1 and "1 more class check appears once you learn its spell."
      or (hidden .. " more class checks appear once you learn their spell."))
    y = y + 8 + plain(more:GetStringHeight()) + 4
  end
  f:SetHeight(math.max(1, math.floor(y + 0.5)))

  function f:Refresh()
    for _, d in ipairs(refreshers) do d:Refresh() end
  end
  return f
end

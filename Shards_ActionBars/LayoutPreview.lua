local ns = Shards
if not ns.Input:Fits("desktop") then return end

-- Pictures of the action bar layouts (ActionBars.TEMPLATES), to scale: the small ones on
-- the settings page and the large one in the onboarding (Config/Setup.lua).

local M = ns:GetModule("ActionBars")
local Theme = ns.Theme

local anchors = { -- how far a rectangle's lower left corner is from its anchor point, in its own sizes
  BOTTOM = { -0.5, 0 }, BOTTOMLEFT = { 0, 0 }, BOTTOMRIGHT = { -1, 0 }, RIGHT = { -1, -0.5 },
  LEFT = { 0, -0.5 }, CENTER = { -0.5, -0.5 }, TOP = { -0.5, -1 },
}
local screen = { -- the same points on the screen
  BOTTOM = { 0.5, 0 }, BOTTOMLEFT = { 0, 0 }, BOTTOMRIGHT = { 1, 0 }, RIGHT = { 1, 0.5 },
  LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, TOP = { 0.5, 1 },
}
local GAP, LAUNCHER = 4, 36

local function place(point, w, h, sw, sh)
  local a, s = anchors[point[1]] or anchors.CENTER, screen[point[2]] or screen.CENTER
  return s[1] * sw + point[3] + a[1] * w, s[2] * sh + point[4] + a[2] * h
end

-- every bar the layout shows: fn(barKey, values, left, bottom, columns, rows, buttons, size)
local function eachBar(template, sw, sh, count, fn)
  local points = M:TemplatePoints(template.key)
  for barKey, v in pairs(template.bars) do
    local hidden = v.visibility == "custom" and v.visibilityCustom == "hide"
    local buttons = count(barKey, v)
    if v.enabled and not hidden and points[barKey] and buttons > 0 then
      local rows = math.min(v.rows or 1, buttons)
      local cols, size = math.ceil(buttons / rows), v.size or 36
      if v.drawer then cols, rows, buttons, size = 1, 1, 1, LAUNCHER end
      local left, bottom = place(points[barKey], cols * size + (cols - 1) * GAP, rows * size + (rows - 1) * GAP, sw, sh)
      fn(barKey, v, left, bottom, cols, rows, buttons, size)
    end
  end
end

-- Small: every bar one block at its real proportions on a 1366x768 screen, faded bars
-- lighter, drawers a single square, unit frames as two hints.
local THUMB_W, THUMB_H, SCREEN_W, SCREEN_H = 92, 52, 1366, 768

function M:DrawThumb(parent, template)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(THUMB_W, THUMB_H)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(Theme:Color("void"))
  local scale = THUMB_W / SCREEN_W
  local function rect(left, bottom, w, h, r, g, b, a)
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(r, g, b, a)
    t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", left * scale, bottom * scale)
    t:SetSize(math.max(1, w * scale), math.max(1, h * scale))
  end
  rect(SCREEN_W / 2 - 470, 300, 280, 60, 0.45, 0.4, 0.33, 0.8)
  rect(SCREEN_W / 2 + 190, 300, 280, 60, 0.45, 0.25, 0.22, 0.8)
  eachBar(template, SCREEN_W, SCREEN_H, function(key, v) return key == "class" and 4 or v.buttons or 12 end,
    function(_, v, left, bottom, cols, rows, _, size)
      rect(left, bottom, cols * size + (cols - 1) * GAP, rows * size + (rows - 1) * GAP,
        0.85, 0.85, 0.85, v.fade == "hover" and 0.3 or 0.85)
    end)
  return f
end

-- Large: the middle of the screen's bottom, every slot drawn. Preview:Draw(key, hovered);
-- hovered: the bars that wait for the cursor are drawn in full.
local VIEW_W, VIEW_H = 1000, 390

-- the bars this character has: forms and stances, a pet
local function slots(barKey, v)
  if barKey == "class" then return M.bars and M.bars.class and M.bars.class.visibleCount or 0 end
  if barKey == "pet" then
    local _, class = UnitClass("player")
    return (class == "HUNTER" or class == "WARLOCK") and v.buttons or 0
  end
  return v.buttons or 12
end

function M:CreateLayoutPreview(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  local scale = width / VIEW_W
  f:SetSize(width, VIEW_H * scale)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  local pool, used = {}, 0
  local function rect(left, bottom, w, h, color)
    used = used + 1
    local t = pool[used]
    if not t then
      t = f:CreateTexture(nil, "ARTWORK")
      pool[used] = t
    end
    t:SetColorTexture(Theme:Color(color))
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", left * scale, bottom * scale)
    t:SetSize(math.max(1, w * scale), math.max(1, h * scale))
    t:Show()
  end
  local function label(text, left)
    local fs = Theme:CreateFontString(f, 11, "OVERLAY", nil, "medium")
    fs:SetPoint("BOTTOMLEFT", (left + 12) * scale, 322 * scale)
    fs:SetText(text)
    fs:SetTextColor(Theme:Color("textSecondary"))
  end
  label("You", 30)
  label("Target", 690)

  function f:Draw(key, hovered)
    local template
    for _, t in ipairs(M.TEMPLATES) do if t.key == key then template = t end end
    if not template then return end
    self.bg:SetColorTexture(Theme:Color("void"))
    used = 0
    rect(30, 300, 280, 60, "raised")
    rect(690, 300, 280, 60, "raised")
    eachBar(template, VIEW_W, VIEW_H, slots, function(_, v, left, bottom, cols, rows, buttons, size)
      local color = v.drawer and "warning" or (v.fade == "hover" and not hovered and "selected") or "textSecondary"
      for i = 0, buttons - 1 do
        rect(left + (i % cols) * (size + GAP), bottom + (rows - 1 - math.floor(i / cols)) * (size + GAP), size, size, color)
      end
    end)
    for i = used + 1, #pool do pool[i]:Hide() end
  end
  return f
end

-- the real bars' empty slots, while a layout is being picked
function M:ShowSlots(on)
  ns.ActionButton.previewSlots = on and true or nil
  ns.ActionButton.RefreshGrid()
end

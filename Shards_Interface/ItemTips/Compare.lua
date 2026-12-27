local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The comparison with what you wear, on the item card and the panel by clicked links
-- (docs/DESIGN.md "Item comparison"). One block per place the item can go to, in the
-- slots' order: what it replaces, one word for the result, and only the stats that change:
-- gains in the left column, losses in the right one, always on the same side.
--
--   Instead of ring 1                    Better
--   Band of the Wolf
--   +6 Stamina          –4 Agility
--   +2 Spirit
--
--   local blocks = ns.GearBlocks(parent)
--   y = blocks:Layout(result of Gear:Evaluate or nil, y, left and right margin)

local Theme = ns.Theme
local Plain = ns.Compat.Plain

local INSET, GAP = 8, 4

local function text(parent, size, weight)
  local f = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight or "medium")
  f:SetJustifyH("LEFT")
  return f
end

local function newBlock(parent)
  local b = CreateFrame("Frame", nil, parent)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  Theme:Paint(b.bg, function(t) t:SetColorTexture(Theme:Color("raised")) end)
  b.word = text(b, 12, "semibold")
  b.word:SetPoint("TOPRIGHT", -INSET, -7)
  b.word:SetJustifyH("RIGHT")
  b.label = text(b, 11)
  b.label:SetPoint("TOPLEFT", INSET, -8)
  b.label:SetPoint("TOPRIGHT", b.word, "TOPLEFT", -8, -1)
  b.label:SetWordWrap(false)
  for _, key in ipairs({ "worn", "gains", "losses", "why" }) do
    b[key] = text(b, 12)
    b[key]:SetWordWrap(true)
    b[key]:SetSpacing(4)
  end
  return b
end

local Blocks = {}

-- what is worn there, a line each
local function wornText(o)
  local lines = {}
  for _, w in ipairs(o.worn or {}) do
    local r, g, b = ns.Kit.QualityRGB(w.quality)
    lines[#lines + 1] = ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, w.name or "?")
  end
  return table.concat(lines, "\n")
end

-- one text of the block at y, in the left half, the right half or all of it; returns its height
local function put(b, f, s, color, y, half)
  f:SetShown(s ~= "")
  if s == "" then return 0 end
  f:ClearAllPoints()
  if half == "right" then f:SetPoint("TOPLEFT", b, "TOP", GAP, -y) else f:SetPoint("TOPLEFT", INSET, -y) end
  if half == "left" then f:SetPoint("TOPRIGHT", b, "TOP", -GAP, -y) else f:SetPoint("TOPRIGHT", -INSET, -y) end
  f:SetTextColor(Theme:Color(color))
  f:SetText(s)
  return math.max(14, Plain(f:GetStringHeight()) or 14)
end

-- the lines under the label: what is worn there, the stats, what the stats can't say;
-- returns the block's height
local function fill(b, o)
  local y = 25
  local function below(h) if h > 0 then y = y + h + GAP end end
  below(put(b, b.worn, wornText(o), "text", y))
  local gains, losses, why = "", "", ""
  if o.verdict ~= "no" and not o.newSlot then gains, losses = ns.Gear:DiffLists(o) end
  local same = o.verdict ~= "no" and not o.newSlot and gains == "" and losses == ""
  if same then
    put(b, b.losses, "", "danger", y)
    below(put(b, b.gains, "The same stats", "textMuted", y))
  else
    below(math.max(put(b, b.gains, gains, "success", y, "left"), put(b, b.losses, losses, "danger", y, "right")))
  end
  if o.forced or o.verdict == "no" then why = o.reason or "" end
  below(put(b, b.why, why, "textSecondary", y))
  return y == 25 and 28 or y - GAP + 8
end

function Blocks:Layout(r, y, margin)
  local list = {}
  for _, o in ipairs(r and (r.options or { r }) or {}) do list[#list + 1] = o end
  table.sort(list, function(a, b) return (a.slot or 0) < (b.slot or 0) end)
  for i, o in ipairs(list) do
    local b = self[i]
    if not b then b = newBlock(self.parent); self[i] = b end
    y = y + (i == 1 and 10 or GAP)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.parent, "TOPLEFT", margin, -y)
    b:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -margin, -y)
    local word, key = ns.Gear:Word(o)
    local no = o.verdict == "no" -- nothing to compare: the word stands left, why under it
    b.word:SetText(no and "" or word)
    b.word:SetTextColor(Theme:Color(key))
    b.label:SetText(no and word or ns.Gear:PlaceText(o))
    b.label:SetTextColor(Theme:Color("textSecondary"))
    local h = fill(b, o)
    b:SetHeight(h)
    b:Show()
    y = y + h
  end
  for i = #list + 1, #self do self[i]:Hide() end
  local note = r and r.note
  self.note:SetShown(note ~= nil)
  if note then
    self.note:ClearAllPoints()
    self.note:SetPoint("TOPLEFT", self.parent, "TOPLEFT", margin, -(y + 6))
    self.note:SetPoint("TOPRIGHT", self.parent, "TOPRIGHT", -margin, -(y + 6))
    self.note:SetText(note)
    self.note:SetTextColor(Theme:Color("textSecondary"))
    y = y + 6 + math.max(14, Plain(self.note:GetStringHeight()) or 14)
  end
  return y
end

function ns.GearBlocks(parent)
  local blocks = Mixin({ parent = parent }, Blocks)
  blocks.note = text(parent, 11)
  blocks.note:SetWordWrap(true)
  blocks.note:Hide()
  return blocks
end

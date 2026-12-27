local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- The comparison with what you wear, on the item card and the panel by clicked links
-- (docs/DESIGN.md "Item comparison"). One block per place the item can go to, in the
-- slots' order: what it replaces, one word for the result, and only the stats that change.
--
--   Instead of ring 1                    Better
--   Band of the Wolf
--   +6 Stamina   –4 Agility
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
  b.body = text(b, 12)
  b.body:SetPoint("TOPLEFT", INSET, -25)
  b.body:SetPoint("TOPRIGHT", -INSET, -25)
  b.body:SetWordWrap(true)
  b.body:SetSpacing(4)
  return b
end

local Blocks = {}

-- the lines under the label: what is worn there, the stats, what the stats can't say
local function bodyOf(o)
  local lines = {}
  for _, w in ipairs(o.worn or {}) do
    local r, g, b = ns.Kit.QualityRGB(w.quality)
    lines[#lines + 1] = ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, w.name or "?")
  end
  if o.verdict ~= "no" and not o.newSlot then
    local diff = ns.Gear:DiffText(o)
    lines[#lines + 1] = diff ~= "" and diff or (Theme:Escape("textMuted") .. "The same stats|r")
  end
  if o.forced or o.verdict == "no" then lines[#lines + 1] = Theme:Escape("textSecondary") .. (o.reason or "") .. "|r" end
  return table.concat(lines, "\n")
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
    local body = bodyOf(o)
    b.body:SetText(body)
    local h = 28
    if body ~= "" then h = 25 + math.max(14, Plain(b.body:GetStringHeight()) or 14) + 8 end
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

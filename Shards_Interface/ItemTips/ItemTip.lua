local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- ItemTip: the Shards item tooltip, shown in place of Blizzard's.
-- Blizzard's GameTooltip keeps doing the work (it knows the item, other
-- addons add their lines to it, Blizzard places it); it is only made
-- invisible while ours shows the same content in our layout:
--   header   icon, name in its quality colour, slot · type · ilvl
--   verdict  Upgrade / Sidegrade / Downgrade / Not for you, the reason, vs
--            what you wear, and the stats that change (ns.Gear)
--   lines    every line of the item's tooltip (effects, sets, requirements,
--            other addons' lines), colours kept
--   footer   sell price; "Shift: Blizzard's view"
-- Hold Shift: Blizzard's own tooltip and its side-by-side compare.
-- Part of the Item Tooltips module (ItemTips.lua): T.module is set in its
-- OnEnable, and the card only takes over while that module runs with its
-- "card" setting on.

local Theme, Kit = ns.Theme, ns.Kit
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local T = {}
ns.ItemTip = T

local W, PAD, ROW_H, MAX_ROWS, MAX_LINES = 300, 12, 18, 8, 40
local EDGE = 20 -- distance kept from the screen edges

local VERDICT = {
  up = { "success", "Upgrade", "arrow", 0 },
  side = { "warning", "Sidegrade", "equal", 0 },
  down = { "danger", "Downgrade", "arrow", math.pi },
  no = { "textMuted", "Not for you", "close", 0 },
}

-- who has this item, and where: one short line per character
-- ("Gary   bags 10 · bank 2      12"); nil when nobody has it saved
local WHERE = { { "worn", "worn" }, { "bags", "bags" }, { "bank", "bank" }, { "mail", "mail" }, { "auction", "AH" } }
function T.OwnedLines(link)
  local inv = ns.Inventory
  local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
  local list = inv and inv.Owned and id and inv.Owned(id)
  if not list or #list == 0 then return nil end
  local lines, total = {}, 0
  for _, e in ipairs(list) do
    local parts = {}
    for _, w in ipairs(WHERE) do
      if (e[w[1]] or 0) > 0 then table.insert(parts, w[2] .. " " .. e[w[1]]) end
    end
    local c = e.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class]
    local name = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, e.name) or e.name
    table.insert(lines, { name .. "  " .. Theme:Escape("textMuted") .. table.concat(parts, " · ") .. "|r", tostring(e.total) })
    total = total + e.total
  end
  return lines, total
end

-- the row at the bottom: its text, and whether it takes the whole row (ItemTipPad.lua)
function T:HintText(slot) return slot and "Shift: Blizzard's view, side by side" or nil, false end

-- a setting of the Item Tooltips module, while it runs (nil otherwise)
function T:Setting(key)
  local m = self.module
  if not (m and m.enabled and m.db) then return nil end
  return m.db[key]
end

-- the Shards item card replaces Blizzard's item tooltip
function T:Enabled()
  return self:Setting("card") == true
end

function T:VerdictOn()
  return self:Setting("verdict") == true
end

local function verdictOn() return T:VerdictOn() end

local function itemInfo(link)
  return C_Item.GetItemInfo(link)
end

local function itemLevel(link)
  local f = C_Item.GetDetailedItemLevelInfo
  if not f then return nil end
  local ok, lvl = pcall(f, link)
  return ok and Plain(lvl) or nil
end

local qualityRGB = ns.Kit.QualityRGB

local function fmtNum(v)
  if math.abs(v) % 1 > 0.001 then return string.format("%.1f", v) end
  return tostring(math.floor(v + 0.5))
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

local function fs(parent, size, weight)
  local f = Theme:CreateFontString(parent, size, "OVERLAY", nil, weight or "medium")
  f:SetJustifyH("LEFT")
  return f
end

function T:Build()
  local f = CreateFrame("Frame", nil, ns.Tips:Layer(), "BackdropTemplate") -- the Tips layer: its alpha is Tips'
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(50)
  -- never against the screen edge: kept 20 px in on every side
  f:SetClampedToScreen(true)
  f:SetClampRectInsets(-EDGE, EDGE, EDGE, -EDGE)
  f:SetWidth(W)
  Theme:ApplyTooltip(f)
  f.qline = f:CreateTexture(nil, "OVERLAY")
  f.qline:SetHeight(2)
  f.qline:SetPoint("TOPLEFT")
  f.qline:SetPoint("TOPRIGHT")

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(36, 36)
  f.icon:SetPoint("TOPLEFT", PAD, -PAD)
  f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  f.name = fs(f, 14, "semibold")
  f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
  f.name:SetPoint("RIGHT", -PAD, 0)
  f.name:SetWordWrap(true)
  f.meta = fs(f, 11)
  f.meta:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
  f.meta:SetPoint("RIGHT", -PAD, 0)

  -- verdict
  f.banner = f:CreateTexture(nil, "BORDER")
  f.vicon = f:CreateTexture(nil, "OVERLAY")
  f.vicon:SetSize(14, 14)
  f.vtext = fs(f, 13.5, "semibold")
  f.reason = fs(f, 11.5)
  f.reason:SetWordWrap(true)
  f.vs = fs(f, 11)
  f.vs:SetWordWrap(false)
  f.note = fs(f, 11)
  f.note:SetWordWrap(true)
  -- rings, trinkets, one-handers: one line per slot, each with its verdict
  f.opts = {}
  for i = 1, 2 do
    local o = { text = fs(f, 11), badge = fs(f, 11, "semibold") }
    o.text:SetWordWrap(false)
    o.badge:SetJustifyH("RIGHT")
    f.opts[i] = o
  end
  f.rows = {}
  for i = 1, MAX_ROWS do
    local r = {}
    r.name = fs(f, 12); r.name:SetWordWrap(false)
    r.old = fs(f, 12); r.old:SetJustifyH("RIGHT"); r.old:SetWidth(30)
    r.to = f:CreateTexture(nil, "OVERLAY"); r.to:SetSize(9, 9)
    r.to:SetTexture(Kit.ICONS .. "chevron"); r.to:SetRotation(math.pi / 2)
    r.new = fs(f, 12, "semibold"); r.new:SetJustifyH("RIGHT"); r.new:SetWidth(30)
    r.delta = fs(f, 12, "semibold"); r.delta:SetJustifyH("RIGHT"); r.delta:SetWidth(36)
    r.track = f:CreateTexture(nil, "ARTWORK"); r.track:SetSize(44, 4)
    r.bar = f:CreateTexture(nil, "OVERLAY"); r.bar:SetHeight(4)
    f.rows[i] = r
  end
  f.divider = Kit:Divider(f)

  -- the item's own lines
  f.lines = {}
  f.foot = fs(f, 11)
  f.hint = fs(f, 10)
  f.id = fs(f, 9.5) -- the item id, small, bottom right
  f.id:SetJustifyH("RIGHT")
  f:Hide()

  -- sit exactly where Blizzard put its tooltip (it may follow the cursor)
  f:SetScript("OnUpdate", function(frame)
    local tip = T.tip
    if tip and tip:IsShown() then ns.TooltipStyle:Follow(frame, tip) end
    -- a refill that was shorter for a moment: drawn once it is complete
    if T.pending and tip and tip:IsShown() then T.pending = false; T:Draw(T.link, tip, true) end
  end)
  self.frame = f
  return f
end

local function lineFS(f, i)
  local l = f.lines[i]
  if l then return l end
  l = { left = fs(f, 12), right = fs(f, 12) }
  l.left:SetWordWrap(true)
  l.right:SetJustifyH("RIGHT")
  f.lines[i] = l
  return l
end

--------------------------------------------------------------------------
-- Render
--------------------------------------------------------------------------

-- a Blizzard format string ("Item Level %d") as a match pattern
local function pattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1") -- escape
  p = p:gsub("%%%%d", "%%d+"):gsub("%%%%s", ".+")           -- %d / %s back to wildcards
  return "^" .. p
end
local ITEM_LEVEL_P = pattern(ITEM_LEVEL)
-- "(12.5 damage per second)" -> "DPS 12.5"
local DPS_P = type(DPS_TEMPLATE) == "string"
  and ("^" .. DPS_TEMPLATE:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%%%%.1f", "([%%d%%.,]+)") .. "$") or nil
local function compact(text)
  if not DPS_P or IsSecret(text) then return text end
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local v = plain:match(DPS_P)
  return v and ("DPS " .. v) or text
end

-- lines we show ourselves (name, item level, sell price) are skipped
local function skipLine(text, name)
  if not text or text == "" then return true end
  if IsSecret(text) then return false end
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if plain == name then return true end
  if plain:find("^Item level ") then return true end
  if ITEM_LEVEL_P and plain:find(ITEM_LEVEL_P) then return true end
  if SELL_PRICE and plain:find("^" .. SELL_PRICE) then return true end
  return false
end

function T:RenderVerdict(f, link, y)
  local r = verdictOn() and ns.Gear and ns.Gear:Evaluate(link)
  local function hideAll()
    f.banner:Hide(); f.vicon:Hide(); f.vtext:Hide(); f.reason:Hide(); f.vs:Hide(); f.note:Hide()
    for _, e in ipairs(f.rows) do for _, w in pairs(e) do w:Hide() end end
    for _, o in ipairs(f.opts) do o.text:Hide(); o.badge:Hide() end
  end
  if not r then hideAll(); return y end
  local v = VERDICT[r.verdict] or VERDICT.side
  local cr, cg, cb = Theme:Color(v[1])
  local top = y + 10
  f.vicon:ClearAllPoints(); f.vicon:SetPoint("TOPLEFT", PAD + 6, -(top + 8))
  f.vicon:SetTexture(Kit.ICONS .. v[3]); f.vicon:SetRotation(v[4]); f.vicon:SetVertexColor(cr, cg, cb)
  local head = v[2]
  if r.newSlot then head = head .. "  |cffd6d6d6new slot|r"
  elseif r.pct then head = head .. string.format("  |cffd6d6d6%s%d%%|r", r.pct >= 0 and "+" or "", math.floor(r.pct + (r.pct >= 0 and 0.5 or -0.5))) end
  f.vtext:ClearAllPoints(); f.vtext:SetPoint("LEFT", f.vicon, "RIGHT", 6, 0)
  f.vtext:SetText(head); f.vtext:SetTextColor(cr, cg, cb)
  f.reason:ClearAllPoints()
  f.reason:SetPoint("TOPLEFT", PAD + 6, -(top + 28))
  f.reason:SetPoint("RIGHT", -(PAD + 6), 0)
  f.reason:SetText(r.reason or "")
  f.reason:SetTextColor(Theme:Color("text"))
  local bh = 28 + math.max(14, Plain(f.reason:GetStringHeight()) or 14) + 8
  f.banner:ClearAllPoints()
  f.banner:SetPoint("TOPLEFT", PAD - 2, -top)
  f.banner:SetPoint("RIGHT", -(PAD - 2), 0)
  f.banner:SetHeight(bh)
  f.banner:SetColorTexture(cr, cg, cb, 0.14)
  f.banner:Show(); f.vicon:Show(); f.vtext:Show(); f.reason:Show()
  y = top + bh

  for i, e in ipairs(f.opts) do
    local o = r.options and r.options[i]
    if o then
      e.badge:ClearAllPoints(); e.badge:SetPoint("TOPRIGHT", -PAD, -(y + (i == 1 and 6 or 2)))
      e.badge:SetText(ns.Gear:Badge(o))
      e.text:ClearAllPoints(); e.text:SetPoint("TOPLEFT", PAD, -(y + (i == 1 and 6 or 2)))
      e.text:SetPoint("RIGHT", e.badge, "LEFT", -8, 0)
      e.text:SetText(ns.Gear:OptionText(o))
      e.text:Show(); e.badge:Show()
      y = y + (i == 1 and 6 or 2) + 15
    else
      e.text:Hide(); e.badge:Hide()
    end
  end
  if r.options then
    f.vs:Hide()
  elseif r.vs and r.vs.name then
    local qr, qg, qb = qualityRGB(r.vs.quality)
    f.vs:ClearAllPoints()
    f.vs:SetPoint("TOPLEFT", PAD, -(y + 6))
    f.vs:SetPoint("RIGHT", -PAD, 0)
    f.vs:SetText(string.format("|cff8a8a8avs|r |cff%02x%02x%02x%s|r%s", qr * 255, qg * 255, qb * 255, r.vs.name,
      r.vs.ilvl and ("|cff8a8a8a · ilvl " .. r.vs.ilvl .. "|r") or ""))
    f.vs:Show()
    y = y + 6 + 15
  else
    f.vs:Hide()
  end

  local biggest = 0
  for i, row in ipairs(r.rows) do if i <= MAX_ROWS then biggest = math.max(biggest, math.abs(row.new - row.old)) end end
  local sr, sg, sb = Theme:Color("success")
  local dr, dg, db = Theme:Color("danger")
  local n = 0
  if #r.rows > 0 then y = y + 4 end
  for i, row in ipairs(r.rows) do
    if i > MAX_ROWS then break end
    n = i
    local e = f.rows[i]
    local d = row.new - row.old
    local up = d > 0
    local rr, rg, rb = (up and sr or dr), (up and sg or dg), (up and sb or db)
    e.track:ClearAllPoints(); e.track:SetPoint("RIGHT", f, "TOPRIGHT", -PAD, -(y + ROW_H / 2))
    e.track:SetColorTexture(1, 1, 1, 0.07)
    e.bar:ClearAllPoints()
    if up then e.bar:SetPoint("LEFT", e.track, "LEFT") else e.bar:SetPoint("RIGHT", e.track, "RIGHT") end
    e.bar:SetWidth(math.max(2, 44 * math.abs(d) / math.max(biggest, 0.001)))
    e.bar:SetColorTexture(rr, rg, rb, row.weight > 0 and 1 or 0.45)
    e.delta:ClearAllPoints(); e.delta:SetPoint("RIGHT", e.track, "LEFT", -6, 0)
    e.delta:SetText((up and "+" or "-") .. fmtNum(math.abs(d))); e.delta:SetTextColor(rr, rg, rb)
    e.new:ClearAllPoints(); e.new:SetPoint("RIGHT", e.delta, "LEFT", -4, 0)
    e.new:SetText(row.new ~= 0 and fmtNum(row.new) or "-"); e.new:SetTextColor(Theme:Color("text"))
    e.to:ClearAllPoints(); e.to:SetPoint("RIGHT", e.new, "LEFT", -3, 0); e.to:SetVertexColor(Theme:Color("textMuted"))
    e.old:ClearAllPoints(); e.old:SetPoint("RIGHT", e.to, "LEFT", -3, 0)
    e.old:SetText(row.old ~= 0 and fmtNum(row.old) or "-"); e.old:SetTextColor(Theme:Color("textMuted"))
    e.name:ClearAllPoints()
    e.name:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + ROW_H / 2))
    e.name:SetPoint("RIGHT", e.old, "LEFT", -6, 0)
    e.name:SetText(row.name)
    e.name:SetTextColor(Theme:Color(row.weight > 0 and "text" or "textMuted"))
    for _, w in pairs(e) do w:Show() end
    y = y + ROW_H
  end
  for i = n + 1, MAX_ROWS do for _, w in pairs(f.rows[i]) do w:Hide() end end

  if r.note then
    f.note:ClearAllPoints()
    f.note:SetPoint("TOPLEFT", PAD, -(y + 6))
    f.note:SetPoint("RIGHT", -PAD, 0)
    f.note:SetText(r.note)
    f.note:SetTextColor(Theme:Color("textSecondary"))
    f.note:Show()
    y = y + 6 + (Plain(f.note:GetStringHeight()) or 14)
  else
    f.note:Hide()
  end
  return y
end

function T:Render()
  local tip, link = self.tip, self.link
  if not tip or not link then return end
  local f = self.frame or self:Build()
  local name, _, quality, _, _, itemType, subType, stack, equipLoc, icon, sellPrice = itemInfo(link)
  if not name then return end -- not loaded yet: Blizzard's stays
  local qr, qg, qb = qualityRGB(quality)
  f.qline:SetColorTexture(qr, qg, qb)
  f.icon:SetTexture(icon)
  f.name:SetText(name)
  f.name:SetTextColor(qr, qg, qb)
  local meta = {}
  local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
  if slot and slot ~= "" then table.insert(meta, slot) end
  if subType and subType ~= "" and subType ~= slot then table.insert(meta, subType)
  elseif itemType and itemType ~= "" then table.insert(meta, itemType) end
  local lvl = slot and itemLevel(link)
  if lvl and lvl > 1 then table.insert(meta, "ilvl " .. lvl) end
  f.meta:SetText(table.concat(meta, "  ·  "))
  f.meta:SetTextColor(Theme:Color("textSecondary"))
  local headH = math.max(36, (Plain(f.name:GetStringHeight()) or 16) + 4 + 14)
  local y = PAD + headH

  y = self:RenderVerdict(f, link, y)

  -- the item's own lines, from Blizzard's (now invisible) tooltip
  f.divider:ClearAllPoints()
  f.divider:SetPoint("TOPLEFT", PAD, -(y + 8))
  f.divider:SetPoint("TOPRIGHT", -PAD, -(y + 8))
  y = y + 8 + 8
  local tipName = tip:GetName()
  local count = 0
  -- a price only for what a vendor buys: Blizzard shows it with coins then
  -- (enchanting dust, quest items... carry a number but don't sell)
  local sells = (tip.shownMoneyFrames or 0) > 0
  for i = 2, math.min(tip:NumLines(), MAX_LINES) do
    local L = tipName and _G[tipName .. "TextLeft" .. i]
    local R = tipName and _G[tipName .. "TextRight" .. i]
    local text = L and L:IsShown() and L:GetText()
    -- Blizzard's sell price line: the item really sells (we draw the coins)
    if text and not IsSecret(text) and SELL_PRICE and text:gsub("|c%x%x%x%x%x%x%x%x", ""):find("^" .. SELL_PRICE) then
      sells = true
    end
    if text and not skipLine(text, name) then
      count = count + 1
      local l = lineFS(f, count)
      l.left:ClearAllPoints()
      l.left:SetPoint("TOPLEFT", PAD, -y)
      local rtext = R and R:IsShown() and R:GetText()
      if rtext and rtext ~= "" then
        l.right:ClearAllPoints()
        l.right:SetPoint("TOPRIGHT", -PAD, -y)
        l.right:SetText(rtext)
        l.right:SetTextColor(R:GetTextColor())
        l.right:Show()
        l.left:SetPoint("RIGHT", l.right, "LEFT", -8, 0)
      else
        l.right:Hide()
        l.left:SetPoint("RIGHT", -PAD, 0)
      end
      l.left:SetText(compact(text))
      l.left:SetTextColor(L:GetTextColor())
      l.left:Show()
      y = y + math.max(15, (Plain(l.left:GetStringHeight()) or 14)) + 3
    end
  end
  -- who has it (all your characters on this realm), short
  local owned, ownedTotal
  if self:Setting("owned") then owned, ownedTotal = T.OwnedLines(link) end
  if owned then
    y = y + 6
    local function put(left, right, lc, rc)
      count = count + 1
      local l = lineFS(f, count)
      l.left:ClearAllPoints(); l.left:SetPoint("TOPLEFT", PAD, -y)
      l.right:ClearAllPoints(); l.right:SetPoint("TOPRIGHT", -PAD, -y)
      l.left:SetPoint("RIGHT", l.right, "LEFT", -8, 0)
      l.left:SetText(left); l.left:SetTextColor(Theme:Color(lc or "text")); l.left:Show()
      l.right:SetText(right or ""); l.right:SetTextColor(Theme:Color(rc or "text")); l.right:Show()
      y = y + 16
    end
    put(#owned > 1 and "You have (all characters)" or "You have", #owned > 1 and tostring(ownedTotal) or nil, "textMuted", "textSecondary")
    for _, o in ipairs(owned) do put(o[1], o[2]) end
  end
  for i = count + 1, #f.lines do f.lines[i].left:Hide(); f.lines[i].right:Hide() end
  if count == 0 then f.divider:Hide(); y = y - 8 else f.divider:Show() end

  -- sell price, and how to get Blizzard's view
  local foot = {}
  if sells and (sellPrice or 0) > 0 then
    table.insert(foot, (SELL_PRICE or "Sells for") .. "  " .. Kit:Money(sellPrice, 11, true))
  end
  f.foot:ClearAllPoints()
  f.foot:SetPoint("TOPLEFT", PAD, -(y + 6))
  f.foot:SetText(table.concat(foot, ""))
  f.foot:SetTextColor(Theme:Color("textSecondary"))
  f.foot:SetShown(#foot > 0)
  if #foot > 0 then y = y + 6 + 14 end
  f.hint:ClearAllPoints()
  f.hint:SetPoint("TOPLEFT", PAD, -(y + 6))
  local hint, prompt = self:HintText(slot)
  f.hint:SetText(hint or "")
  f.hint:SetTextColor(Theme:Color(prompt and "text" or "textMuted"))
  local id = not prompt and self:Setting("itemId") and link:match("item:(%d+)") or nil -- the prompt takes the row
  f.id:ClearAllPoints()
  f.id:SetPoint("TOPRIGHT", -PAD, -(y + 7))
  f.id:SetText(id and ("ID " .. id) or "")
  f.id:SetTextColor(Theme:Color("textMuted"))
  f.id:SetAlpha(0.7)
  if slot or id or prompt then y = y + 6 + (prompt and 16 or 12) end

  f:SetHeight(y + PAD)
  f:Show()
end

--------------------------------------------------------------------------
-- As a Tips card (Core/TipsBlizzard.lua): Tips decides when it shows.
-- Shift: no match, so Blizzard's own (with its compare) shows in place.
--------------------------------------------------------------------------

T.name, T.priority = "item card", 10

function T:Match(tip)
  if tip ~= GameTooltip or IsShiftKeyDown() or not tip.GetItem then return nil end
  local _, link = tip:GetItem()
  if not link or IsSecret(link) then return nil end
  if not itemInfo(link) then return nil end -- not loaded yet: Blizzard's stays
  return link
end

-- what Blizzard's tooltip holds now: its lines (and the second, so counts
-- and cooldowns catch up now and then)
local function contentOf(tip)
  local name = tip:GetName() or ""
  local n = Plain(tip:NumLines()) or 0
  local parts = { n, math.floor(GetTime()) }
  for i = 1, math.min(n, MAX_LINES) do
    local L, R = _G[name .. "TextLeft" .. i], _G[name .. "TextRight" .. i]
    local a = L and L:IsShown() and L:GetText()
    local b = R and R:IsShown() and R:GetText()
    parts[#parts + 1] = (a and not IsSecret(a)) and a or ""
    parts[#parts + 1] = (b and not IsSecret(b)) and b or ""
  end
  return table.concat(parts, "\1"), n
end

-- Drawn only when what it shows changed. The game refills its tooltip every
-- 0.2 s while you hover (cooldowns, durability), and for gear its last lines
-- come in a moment after: drawn then, the card shrank for one frame and
-- jumped back (a flicker). A refill of the same item with fewer lines waits
-- a frame (OnUpdate) instead.
function T:Draw(link, tip, settled)
  local f = self.frame or self:Build()
  local content, n = contentOf(tip)
  local same = f:IsShown() and self.link == link and self.tip == tip
  if same and not self.dirty and content == self.content then return end
  if same and not self.dirty and not settled and n < (self.lines or 0) then
    self.pending = true
    return
  end
  self.tip, self.link, self.content, self.lines = tip, link, content, n
  self.dirty, self.pending = false, false
  -- where Blizzard's is, before it shows: never a frame at the last spot
  local p, rel, rp, x, y = tip:GetPoint(1)
  if p then f:ClearAllPoints(); f:SetPoint(p, rel, rp, x, y) end
  self:Render()
end

-- settings changed: the next Draw renders even if the tooltip didn't
function T:Invalidate() self.dirty = true end

function T:Enable(module)
  self.module = module
  ns.Tips:AddCard(self)
end

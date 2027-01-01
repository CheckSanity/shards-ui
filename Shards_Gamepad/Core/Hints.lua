local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- What the pad's buttons do, in glyphs and words: the hint bar under the window in
-- focus, legends inside a window, the prompt line of a tooltip.

local Pad = ns.Pad
local Hints = {}
Pad.Hints = Hints

-- The prompt line for an element's tooltip or card: glyph + verb for each
-- pad button it answers ("[A] Choose this reward   [X] Complete quest").
-- owner.padPrompt(owner) gives { { "PAD1", "label" }, ... } or nil.
function Pad:PromptFor(owner)
  if not (owner and type(owner.padPrompt) == "function" and self:Live()) then return nil end
  local ok, list = pcall(owner.padPrompt, owner)
  if not ok or type(list) ~= "table" or #list == 0 then return nil end
  local parts = {}
  for _, e in ipairs(list) do
    -- card and tooltip lines are ~12 px text: the glyph lined up on them
    local icon = ns.Gamepad and ns.Gamepad:GlyphMarkup(e[1], 20, 12) or ""
    parts[#parts + 1] = icon .. " " .. e[2]
  end
  return table.concat(parts, "    ")
end

-- A, X, Y, D-pad, LB, RB, B: the order hints read
local PAD_ORDER = { "PAD1", "PAD3", "PAD4", "PADDLEFT", "PADDRIGHT", "PADDUP", "PADDDOWN", "PADLSTICK",
  "<right-stick-vertical>", "PADLSHOULDER", "PADRSHOULDER", "PAD2" }

-- what the pad buttons do right now on `cur` in `frame` (Shards window)
local function hintsFor(frame, cur)
  local opts = Pad.Windows.Opts(frame)
  if Pad.Fight:Holds(frame) then -- no secure clicks there
    local h = Pad.Fight:Walk(frame):Hints(cur)
    h.PAD2 = h.PAD2 or (GetCursorInfo() and "Cancel" or "Close")
    return h
  end
  local h = { PAD1 = not Pad:Walked(frame) and "Select" or nil, PAD2 = GetCursorInfo() and "Cancel" or "Close" }
  for key, action in pairs(opts.actions or {}) do h[key] = action[1] end
  for key, s in pairs(opts.secure or {}) do
    if cur and s.match(cur) then h[key] = s.label end
  end
  local extra = opts.hints and opts.hints(cur)
  for key, label in pairs(extra or {}) do h[key] = label end
  return h
end

local function glyph(key)
  return ns.Gamepad and ns.Gamepad:GlyphAtlas(key)
end

-- A legend: pad glyphs and their words in a row ("Ⓐ Buy   Ⓑ Close"). The
-- glyph is its own texture and the words their own text, each centred on
-- the row, so they line up exactly (an inline glyph in text sits on the
-- font's baseline instead). Every pad hint row uses it (DESIGN.md).
--   local row = ns.Pad:Legend(parent, iconSize, fontSize)
--   local width, height = row:Set({ { "PAD1", "Buy" }, { "PAD2", "Close" } }, maxWidth)
-- Wider than maxWidth: two rows, each centred, split where they come out most
-- even. A glyph without words (LB before RB, A before X) sits right by the next one: the words are for both.
function Pad:Legend(parent, iconSize, fontSize)
  local Theme = ns.Theme
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(iconSize)
  row.items = {}
  -- by the words, not the glyphs: bigger glyphs don't push the row apart
  local gap, between = math.floor(fontSize * 0.45 + 0.5), math.floor(fontSize * 1.35 + 0.5)
  local lineGap = math.floor(iconSize * 0.35 + 0.5)
  function row:Set(list, maxWidth)
    local function after(i) return list[i][2] == "" and 2 or between end -- the room from entry i to the next
    local widths, total = {}, 0 -- each entry's own width; the row's
    for i, entry in ipairs(list) do
      local it = self.items[i]
      if not it then
        it = { icon = self:CreateTexture(nil, "ARTWORK"), text = Theme:CreateFontString(self, fontSize, "OVERLAY", nil, "medium") }
        it.text:SetTextColor(Theme:Color("text"))
        it.text:SetWordWrap(false)
        self.items[i] = it
      end
      local atlas = glyph(entry[1])
      it.icon:SetSize(iconSize, iconSize)
      if atlas then it.icon:SetAtlas(atlas) else it.icon:SetTexture(nil) end
      it.text:ClearAllPoints()
      it.text:SetPoint("LEFT", it.icon, "RIGHT", gap, 0)
      it.text:SetText(entry[2])
      it.icon:Show(); it.text:Show()
      widths[i] = iconSize + (entry[2] == "" and 0 or gap + (ns.Compat.Plain(it.text:GetStringWidth()) or 40))
      total = total + widths[i] + (i > 1 and after(i - 1) or 0)
    end
    for i = #list + 1, #self.items do self.items[i].icon:Hide(); self.items[i].text:Hide() end
    local w, split = total, #list -- split: the first row's last entry
    if maxWidth and total > maxWidth then
      local first = 0
      for i = 1, #list - 1 do
        first = first + widths[i] + (i > 1 and after(i - 1) or 0)
        local longer = math.max(first, total - first - between)
        if list[i][2] ~= "" and longer < w then w, split = longer, i end
      end
    end
    w = math.max(1, w)
    local two = split < #list
    local function place(from, to, y)
      local rowW = 0
      for i = from, to do rowW = rowW + widths[i] + (i > from and after(i - 1) or 0) end
      local x = math.floor((w - rowW) / 2 + 0.5)
      for i = from, to do
        local icon = self.items[i].icon
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", self, "TOPLEFT", x, y)
        x = x + widths[i] + after(i)
      end
    end
    place(1, split, 0)
    if two then place(split + 1, #list, -(iconSize + lineGap)) end
    local h = two and iconSize * 2 + lineGap or iconSize
    self:SetSize(w, h)
    return w, h
  end
  return row
end

-- the hint bar under the focused Shards window: glyph + verb per pad button
local function buildHintBar()
  local Kit = ns.Kit
  local bar = CreateFrame("Frame", nil, UIParent)
  bar:SetFrameStrata("DIALOG")
  bar:SetHeight(28)
  bar:SetClampedToScreen(true)
  Kit:Panel(bar, "panel")
  bar.legend = Pad:Legend(bar, 24, 12)
  bar.legend:SetPoint("LEFT", 10, 0)
  function bar:Set(list, maxWidth) -- { { key, label }, ... }
    local w, h = self.legend:Set(list, maxWidth and maxWidth - 20)
    self:SetSize(w + 20, h + 10)
  end
  -- a key being held (Walk.lua): how far
  bar.fill = bar:CreateTexture(nil, "OVERLAY")
  bar.fill:SetPoint("BOTTOMLEFT")
  bar.fill:SetHeight(3)
  bar.fill:SetColorTexture(ns.Theme:Color("windowFocus"))
  bar.fill:Hide()
  bar:Hide()
  return bar
end

-- a pad glyph as a texture of our own (LB / RB by a window's tabs)
function Pad:Glyph(parent, key, size)
  local g = parent:CreateTexture(nil, "OVERLAY")
  local atlas = glyph(key)
  if atlas then g:SetAtlas(atlas) end
  g:SetSize(size or 24, size or 24)
  g:SetAlpha(0.9)
  return g
end

-- Blizzard's big right stick glyph on a scroll thumb: not on this one
local bareThumbs
function Pad:NoStickGlyph(thumb)
  local stick = _G.GamepadScrollBarHint
  if not (thumb and stick and stick.SetOwner and stick.Texture) then return end
  if not bareThumbs then
    bareThumbs = {}
    hooksecurefunc(stick, "SetOwner", function(s, owner) s.Texture:SetAlpha(bareThumbs[owner] and 0 or 1) end)
  end
  bareThumbs[thumb] = true
end

local bar, sigShown

-- the bar for the window in focus (nil: none), up to date. Hints.holding: a held key's bar is filling
function Hints:Show(frame, cur)
  self.holding = false
  if not bar then
    if not frame then return end
    bar = buildHintBar()
  end
  local opts = frame and Pad.Windows.Opts(frame)
  if not opts or opts.noHintBar then bar:Hide() return end
  local h = hintsFor(frame, cur)
  local list = {}
  for _, key in ipairs(PAD_ORDER) do if h[key] then list[#list + 1] = { key, h[key] } end end
  local fight = Pad.Fight:Holds(frame)
  local switch, word = Pad.Switch.Action(frame)
  if switch then list[#list + 1] = { Pad.Switch.KEY, word } end
  if (fight and Pad.Fight:Count() or Pad:CountWindows()) > 1 then list[#list + 1] = { "PADRTRIGGER", "Windows" } end
  -- a HUD panel: where the focus button goes from here (Panels.lua)
  local focusHint = fight and Pad.Fight.FocusHint or opts.focusHint
  if focusHint then
    local key, label = focusHint()
    if key then list[#list + 1] = { key, label } end
  end
  local sig = frame:GetName() or tostring(frame)
  for _, e in ipairs(list) do sig = sig .. e[1] .. e[2] end
  -- never wider than its window: two rows then
  local view = Pad:View(frame)
  local _, _, winWidth = Pad.Focus.Rect(view)
  winWidth = winWidth and math.floor(winWidth + 0.5)
  sig = sig .. (winWidth or "")
  if sig ~= sigShown then
    sigShown = sig
    bar:Set(list, winWidth)
  end
  -- a window down to the screen's edge (the full screen map): inside it
  local inside, above = false, opts.above or false
  if opts.hintsInside then
    local _, low = Pad.Focus.Rect(view)
    inside = low ~= nil and low < 40
  end
  if bar.anchor ~= view or bar.inside ~= inside or bar.above ~= above then
    bar.anchor, bar.inside, bar.above = view, inside, above
    bar:SetFrameStrata(inside and "FULLSCREEN_DIALOG" or "DIALOG")
    bar:ClearAllPoints()
    if inside then bar:SetPoint("BOTTOM", view, "BOTTOM", 0, 14)
    elseif above then bar:SetPoint("BOTTOM", view, "TOP", 0, 8)
    else bar:SetPoint("TOP", view, "BOTTOM", 0, -8) end
  end
  local held = opts.progress and opts.progress()
  self.holding = held ~= nil
  bar.fill:SetShown(held ~= nil)
  if held then bar.fill:SetWidth(math.max(1, bar:GetWidth() * held)) end
  bar:Show()
end

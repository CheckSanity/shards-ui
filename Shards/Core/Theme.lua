local addonName, ns = ...

-- Design tokens and drawing helpers. Values follow docs/DESIGN.md:
-- neutral charcoal + white, colour only for data, shadows instead of borders.

local Theme = {}
ns.Theme = Theme

local MEDIA = [[Interface\AddOns\Shards\Media\]]
local FLAT = [[Interface\Buttons\WHITE8X8]]

-- Inter (SIL OFL 1.1, see Media/Fonts/Inter-LICENSE.txt). Two static weights
-- per DESIGN.md: SemiBold (600) for names/values/labels, Medium (500) for
-- secondary text. Inter covers Latin, Cyrillic and Greek; CJK clients keep
-- WoW's font. If the files can't be loaded (e.g. the game wasn't restarted
-- after they were added), fall back to WoW's font instead of blank text.
local INTER_SEMIBOLD = MEDIA .. [[Fonts\Inter-SemiBold.ttf]]
local INTER_MEDIUM = MEDIA .. [[Fonts\Inter-Medium.ttf]]
-- reading fonts (quest, gossip, book text): Inter Regular or Golos Text
-- (OFL, Media/Fonts/GolosText-LICENSE.txt; made for Russian)
local INTER_REGULAR = MEDIA .. [[Fonts\Inter-Regular.ttf]]
local GOLOS_REGULAR = MEDIA .. [[Fonts\GolosText-Regular.ttf]]
-- the other half of the pair, in one weight (OFL; made as large as Inter by scripts/gen-heading-font.js)
local ALEGREYA = MEDIA .. [[Fonts\AlegreyaSans-Shards.ttf]]
local CJK_LOCALES = { zhCN = true, zhTW = true, koKR = true }

-- Our font unless the client needs WoW's (CJK). No check here: while the
-- addon loads, the game can answer "can't load" for a font that works a
-- moment later, and that answer used to switch everything to WoW's font
-- (no Cyrillic in it). The check runs after login and only warns.
local function pickFont(path)
  if CJK_LOCALES[GetLocale()] then return STANDARD_TEXT_FONT end
  return path
end

ns:RegisterEvent("PLAYER_ENTERING_WORLD", Theme, function()
  ns:UnregisterEvent("PLAYER_ENTERING_WORLD", Theme)
  if CJK_LOCALES[GetLocale()] then return end
  local probe = UIParent:CreateFontString(nil, "OVERLAY")
  local ok = probe:SetFont(INTER_SEMIBOLD, 12, "")
  probe:Hide()
  Theme.fontLoaded = ok ~= false
  if ok == false then
    ns:Print("The Inter font could not be loaded; restart the game (not just /reload) after updating Shards UI.")
  end
  -- warm every bundled font: the game loads a font file the first time a
  -- shown string draws with it, and text set in that same moment can come
  -- out blank (first gossip / quest window of the session). Invisible
  -- strings that stay shown keep the files loaded. They must really draw:
  -- off screen or at alpha 0 the game skips them and loads nothing, so a
  -- 1 px clipped corner on screen at near-zero alpha, at every size we use.
  local warm = CreateFrame("Frame", nil, UIParent)
  warm:SetSize(1, 1)
  warm:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
  warm:SetClipsChildren(true)
  warm:SetAlpha(0.01)
  local function load(path, size)
    local fs = warm:CreateFontString(nil, "OVERLAY")
    if fs:SetFont(path, size, "") ~= false then
      fs:SetPoint("BOTTOMLEFT")
      fs:SetText("Aa Яя 0")
    end
  end
  -- (in every set: the first setup shows a sample of it)
  for _, size in ipairs({ 11, 12, 13, 14, 15, 17, 18, 26, 30, 48 }) do load(ALEGREYA, Theme:TextSize(size)) end
  for _, path in ipairs({ INTER_SEMIBOLD, INTER_MEDIUM, INTER_REGULAR, GOLOS_REGULAR }) do
    for _, size in ipairs({ 11, 12, 13, 14, 16, 18 }) do load(path, size) end
  end
end)

Theme.media = {
  flat = FLAT,
  statusbar = FLAT, -- flat fills per design; a subtle texture can come later
  font = pickFont(INTER_SEMIBOLD),
  fontHeading = pickFont(INTER_SEMIBOLD),
  fontMedium = pickFont(INTER_MEDIUM),
  fontRegular = pickFont(INTER_REGULAR),
  fontGolos = pickFont(GOLOS_REGULAR),
  path = MEDIA,
}

-- General "Fonts": two of them (Alegreya Sans for headings and large text, Inter for the rest) or one for everything.
-- The skin has no say in it.
Theme.fontSets = {
  { "pair", "Alegreya Sans + Inter" },
  { "inter", "Inter" },
  { "alegreya", "Alegreya Sans" },
}

function Theme:DefaultFontSet()
  return ns.Database.profileDefaults.theme.fonts
end

function Theme:FontSet()
  local key = ns.db and ns.db.profile.theme.fonts
  for _, set in ipairs(self.fontSets) do
    if set[1] == key then return key end
  end
  return self:DefaultFontSet()
end

function Theme:SaveFontSet(key)
  if ns.db then ns.db.profile.theme.fonts = key end
end

-- the files of a set: for headings, for the rest
function Theme:FontSetFiles(key)
  return pickFont(key == "inter" and INTER_SEMIBOLD or ALEGREYA), pickFont(key == "alegreya" and ALEGREYA or INTER_MEDIUM)
end

-- once, right after the saved settings are there and before any text is made
function Theme:UseFontSet()
  local set, media = self:FontSet(), self.media
  if set == "inter" then return end
  media.fontHeading = pickFont(ALEGREYA)
  if set == "alegreya" then
    media.font, media.fontMedium, media.fontRegular = media.fontHeading, media.fontHeading, media.fontHeading
    self.readingFonts[1][2] = "Alegreya Sans" -- (saved as "inter" either way)
  end
end

-- weight: "semibold" (default), "medium", "regular", "heading" (titles, headings, large
-- names from 15 up and numbers from 17 up), or "reading" (the
-- reading font chosen in settings; nil = keep Blizzard's own font)
function Theme:Font(weight)
  if weight == "heading" then return self.media.fontHeading end
  if weight == "reading" then return self:ReadingFont() end
  if weight == "regular" then return self.media.fontRegular end
  return weight == "medium" and self.media.fontMedium or self.media.font
end

-- text in windows and panels is a step larger than the size asked for, 11 at least; not on a
-- handheld, whose sizes are its own. Text over icons and bars (an outline, or SetFont) keeps its size.
function Theme:TextSize(size)
  if size >= 24 or ns.Input:Layout() == "handheld" then return size end
  return math.max(11, size + 1)
end

Theme.readingFonts = {
  { "inter", "Inter" },
  { "golos", "Golos" },
  { "blizzard", "Blizzard" },
}

function Theme:ReadingFontKey()
  return ns.db and ns.db.profile.theme.readingFont or "inter"
end

function Theme:ReadingFont()
  local key = self:ReadingFontKey()
  if key == "blizzard" then return nil end
  return key == "golos" and self.media.fontGolos or self.media.fontRegular
end

-- the file of one of readingFonts, to show it before it is picked
function Theme:ReadingFontFile(key)
  if key == "blizzard" then return STANDARD_TEXT_FONT end
  return key == "golos" and self.media.fontGolos or self.media.fontRegular
end

-- switch the reading font live (the files are bundled, so no restart)
function Theme:SetReadingFont(key)
  if not ns.db then return end
  ns.db.profile.theme.readingFont = key
  self:Use(self:Current())
end

local function hex(h, a)
  return {
    tonumber(h:sub(1, 2), 16) / 255,
    tonumber(h:sub(3, 4), 16) / 255,
    tonumber(h:sub(5, 6), 16) / 255,
    a or 1,
  }
end

Theme.presets = {
  shards = {
    -- neutrals
    void          = hex("111112"),
    track         = hex("19191A"),
    healthFill    = hex("46464B"), -- neutral health fill; red below 30%
    panel         = hex("1B1B1C"),
    raised        = hex("242426"),
    raisedHover   = hex("2E2E31"),
    selected      = hex("3A3A3D"),
    textMuted     = hex("8A8A8A"),
    textSecondary = hex("A3A3A3"),
    text          = hex("F2F2F2"),
    focus         = hex("FFFFFF"),
    windowFocus   = hex("E6B84A"), -- the window the pad is in: a soft gold glow (Shards_Gamepad/Core/Focus.lua)
    -- reaction
    hostile  = hex("C4473A"),
    neutral  = hex("D9B44A"),
    friendly = hex("4FA65B"),
    tapped   = hex("7A7A7A"),
    -- state
    danger  = hex("E0533D"),
    warning = hex("E8B04A"),
    dispel  = hex("6FAF4E"),
    threat  = hex("E8893D"),
    -- nameplates (D · Quiet): muted fills, soft names
    plateHostile      = hex("8A3F35"), plateHostileName  = hex("E8ADA3"), -- clearly red, not grey (even at "Others' opacity")
    plateNeutral      = hex("6E6345"), plateNeutralName  = hex("D9CBA0"),
    plateFriendly     = hex("4D6A52"), plateFriendlyName = hex("A9CDB0"),
    plateTapped       = hex("4A4A4C"), plateTappedName   = hex("8F8F8F"),
    plateCast         = hex("D9B66A"),
    plateLocked       = hex("7A7A7E"),
    -- combat text: your damage warm sand, crits amber (never white or red)
    ctDamage          = hex("E6D3A6"),
    ctCrit            = hex("F0BE5C"),
    -- chat (board "Chat · design & features")
    chatText   = hex("DADADA"), chatOwn    = hex("ADADAD"), chatTime   = hex("6E6E6E"),
    chatSay    = hex("E6E6E6"), chatSystem = hex("A8A8A8"), chatLoot   = hex("9C9C9C"),
    chatEmote  = hex("E3BF86"), chatLink   = hex("E6D3A6"), chatPanel  = hex("111112", 0.72),
    chatInput  = hex("000000", 0.45), chatTabOn = hex("FFFFFF", 0.1),
    -- cast (bar fills are deep so white text reads; the edge marks progress)
    cast         = hex("E6B450"),
    channel      = hex("8FC98A"),
    locked       = hex("8A8A8A"),
    failed       = hex("E0533D"),
    castFill     = hex("9A7228"),
    castEdge     = hex("FFE3A3"),
    channelFill  = hex("5D8259"),
    channelEdge  = hex("D2F0CF"),
    lockedFill   = hex("5E5E62"),
    lockedEdge   = hex("BDBDBD"),
    failedFill   = hex("A63A2B"),
    successFill  = hex("5D8259"),
    -- breath bar (mirror timers): deep fill, bright leading edge like the cast bar
    breathFill   = hex("2A5E9C"), -- water blue (data colour, like mana)
    breathEdge   = hex("CDE4FF"),
    fatigueFill  = hex("8F5427"),
    fatigueEdge  = hex("FFD2A8"),
    -- heal prediction / mana cost (DESIGN.md "Heals, mana cost & tooltips")
    -- incoming heals: the original greens, see-through so they sit softly on the bar
    healMine     = hex("7BD66F", 0.45),
    healOthers   = hex("3F7F3B", 0.55),
    healText     = hex("9BE58F"),
    overheal     = hex("B9F5B2", 0.6),
    absorb       = hex("FFFFFF", 0.3),
    damageTrail  = hex("FFFFFF", 0.16),  -- the health just lost, draining (group tiles)
    manaCost     = hex("233B63"),
    manaCostEdge = hex("CFE0FF"),
    dispelRowBg  = hex("1F2B1D"),
    costWarnText = hex("FF9A8A"),
    tooltipBody  = hex("D6D6D6"),
    tooltipTime  = hex("BDBDBD"),
    -- debuff type chips: background + text (type colours are game data)
    chipMagicBg   = hex("2B3E66"), chipMagicText   = hex("DCE6FA"),
    chipCurseBg   = hex("4D3366"), chipCurseText   = hex("E6D6FA"),
    chipDiseaseBg = hex("5C4729"), chipDiseaseText = hex("FAE6C7"),
    chipPoisonBg  = hex("385729"), chipPoisonText  = hex("DCFACC"),
    -- power
    MANA   = hex("4A7FD4"),
    RAGE   = hex("C9423A"),
    ENERGY = hex("E3C24A"),
    FOCUS  = hex("D98A3D"),
    -- combo point pips: the lit ones take the colour of the count, green to red
    combo1 = hex("4FA65B"), combo2 = hex("A3B847"), combo3 = hex("E8B04A"),
    combo4 = hex("E8893D"), combo5 = hex("E0533D"),
    comboPoint = hex("E8A13D"), -- when the count is hidden from addons (secret)
    -- roles for the skin kit: every kit piece and
    -- reskinned Blizzard window asks for these names, never a hex
    surface      = hex("111112", 0.98), -- skinned windows: a step darker than panels
    tooltip      = hex("111112", 0.97), -- every tooltip: ours, the cards, Blizzard's restyled one
    primary      = hex("5C3A1E"),  -- warm leather brown (Blizzard-like): the main button, active tab, checks
    primaryHover = hex("6E4826"),
    primaryText  = hex("F2F2F2"),  -- light text: dark text doesn't read on deep brown
    mark         = hex("F0BE5C"),  -- a check mark straight on a dark panel (lists): bright, primary is lost there
    success      = hex("4FA65B"),
    divider      = hex("FFFFFF", 0.07),
    row          = hex("FFFFFF", 0.04), -- rows inside a skinned window (rewards, items)
    rowHover     = hex("242426"),       -- the same under the mouse, or open
    dangerHover  = hex("E0533D"),       -- a close or delete button under the mouse
    slot         = hex("FFFFFF", 0.04), -- an equipment slot in the character window
    rail         = hex("111112"),       -- the tabs down its side
    tabLine      = hex("5C3A1E"),       -- under the open tab
    title        = hex("F2F2F2"),       -- a window's title
    heading      = hex("F2F2F2"),       -- a page's
    caption      = hex("A3A3A3"),       -- the small one over a block
    page         = hex("F2F2F2"),       -- quest and dialogue text
    rowShade     = hex("000000", 0.45), -- hovered list row; its alpha is General "Hover darkness"
    -- settings window
    settingsContent = hex("141415"), -- page area behind the rows
    settingsRow     = hex("1D1D1F"), -- one setting row; rows sit 2 px apart
    settingsRowHover = hex("222224"),
    bannerBg        = hex("2A2416"), -- "apply after a reload" banner
    previewBg       = hex("0F0F10"), -- behind live previews
    -- coins (money is game data: gold / silver / copper)
    coinGold     = hex("E6B84A"),
    coinSilver   = hex("C9C9CF"),
    coinCopper   = hex("B8734A"),
    -- legacy aliases used by config widgets
    background = hex("1B1B1C", 0.97),
    border     = hex("111112"),
    accent     = hex("F2F2F2"),
    muted      = hex("8A8A8A"),
    highlight  = hex("FFFFFF"),
    fontSize   = 12,
  },
}

-- More themes go here later: a table with only the roles that differ from
-- Shards (the rest falls back, see Theme:Color), plus an entry in Theme.list.

-- the themes the picker offers, in order
Theme.list = {
  { key = "shards", label = "Shards", description = "Charcoal and warm brown." },
}

function Theme:Current()
  local name = ns.db and ns.db.profile.theme.preset or "shards" -- a removed theme falls back
  return self.presets[name] and name or "shards"
end

--------------------------------------------------------------------------
-- Live repaint: Theme:Paint(obj, fn) calls fn(obj) now and again whenever
-- the theme changes. Kit pieces and skinned Blizzard windows register here,
-- so switching needs no /reload. Weak keys: a gone object costs nothing.
--------------------------------------------------------------------------
Theme.painters = setmetatable({}, { __mode = "k" })
Theme.listeners = {}

function Theme:Paint(obj, fn)
  self.painters[obj] = fn
  fn(obj)
  return obj
end

-- for modules that redraw themselves: fn(themeKey) after every switch
function Theme:OnChange(fn)
  table.insert(self.listeners, fn)
end

-- everything painted through Theme:Paint, again (a setting that feeds a
-- colour changed, e.g. General "Hover darkness")
function Theme:Repaint()
  for obj, fn in pairs(self.painters) do
    ns:SafeCall("Theme:paint", fn, obj)
  end
end

function Theme:Use(name)
  if not self.presets[name] or not ns.db then return end
  ns.db.profile.theme.preset = name
  self:Repaint()
  for _, fn in ipairs(self.listeners) do
    ns:SafeCall("Theme:listener", fn, name)
  end
end

function Theme:Get()
  local name = ns.db and ns.db.profile.theme.preset or "shards"
  return self.presets[name] or self.presets.shards
end

function Theme:Color(key)
  local look = ns.Look and ns.Look:Current().colors -- a skin's own neutrals (Core/Look.lua)
  local c = look and look[key] or self:Get()[key] or self.presets.shards[key] or self.presets.shards.text
  if key == "rowShade" then
    -- how dark a hovered row gets: General "Hover darkness" (percent)
    local g = ns.db and ns.db.profile and ns.db.profile.general
    local pct = g and tonumber(g.hoverShade)
    if pct then return c[1], c[2], c[3], pct / 100 end
  end
  return c[1], c[2], c[3], c[4] or 1
end

function Theme:PowerColor(powerToken)
  local c = self:Get()[powerToken]
  if c then return c[1], c[2], c[3] end
  local blizz = PowerBarColor and PowerBarColor[powerToken]
  if blizz then return blizz.r, blizz.g, blizz.b end
  return self:Color("MANA")
end

-- "|cffRRGGBB" escape for a token, for colouring part of a string.
function Theme:Escape(key)
  local r, g, b = self:Color(key)
  return ("|cff%02x%02x%02x"):format(r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
end

-- Mix a colour towards white by amount (0..1), for text on dark fills.
function Theme:Lighten(amount, r, g, b)
  return r + (1 - r) * amount, g + (1 - g) * amount, b + (1 - b) * amount
end

-- Scale a colour towards black (factor 0..1).
function Theme:Darken(factor, r, g, b)
  return r * factor, g * factor, b * factor
end

-- Health fill per DESIGN.md direction A: a deep tint of the class / reaction
-- colour, dark enough that white text always reads.
Theme.HEALTH_TINT = 0.55
function Theme:HealthTint(r, g, b)
  return self:Darken(self.HEALTH_TINT, r, g, b)
end

function Theme:ClassColor(classFile)
  local c = classFile and (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[classFile]
  if c then return c.r, c.g, c.b end
  return self:Color("text")
end

--------------------------------------------------------------------------
-- Depth: stepped soft shadow (WoW has no box-shadow)
-- Elevation levels from DESIGN.md: 1 bars, 2 buttons, 3 panels.
--------------------------------------------------------------------------

-- { extent (px the shadow reaches out), strength (alpha at the frame edge),
--   drop (light from above: px more below, less above) }
local SHADOW = {
  [1] = { 3, 0.30, 1 }, -- bars
  [2] = { 4, 0.35, 1 }, -- buttons, cards
  [3] = { 6, 0.40, 1 }, -- panels
}
local SHADOW_TEX = MEDIA .. [[Textures\shadow]]

-- (texture piece, its texcoords) around the frame, outside it only
local SHADOW_PIECES = {
  -- corners: the four quadrants of the texture
  { "TOPLEFT", 0, 0.5, 0, 0.5 }, { "TOPRIGHT", 0.5, 1, 0, 0.5 },
  { "BOTTOMLEFT", 0, 0.5, 0.5, 1 }, { "BOTTOMRIGHT", 0.5, 1, 0.5, 1 },
  -- edges: the centre row / column, stretched
  { "TOP", 0.49, 0.51, 0, 0.5 }, { "BOTTOM", 0.49, 0.51, 0.5, 1 },
  { "LEFT", 0, 0.5, 0.49, 0.51 }, { "RIGHT", 0.5, 1, 0.49, 0.51 },
}

local function placeShadowPiece(t, frame, where, e, up, down)
  t:ClearAllPoints()
  if where == "TOPLEFT" then
    t:SetPoint("TOPLEFT", frame, "TOPLEFT", -e, up); t:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", 0, 0)
  elseif where == "TOPRIGHT" then
    t:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, up); t:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", e, 0)
  elseif where == "BOTTOMLEFT" then
    t:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", -e, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 0, -down)
  elseif where == "BOTTOMRIGHT" then
    t:SetPoint("TOPLEFT", frame, "BOTTOMRIGHT", 0, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", e, -down)
  elseif where == "TOP" then
    t:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 0, 0); t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, up)
  elseif where == "BOTTOM" then
    t:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, -down)
  elseif where == "LEFT" then
    t:SetPoint("TOPRIGHT", frame, "TOPLEFT", 0, 0); t:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -e, 0)
  else -- RIGHT
    t:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, 0); t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", e, 0)
  end
end

-- The colour of one key or the other, by a yes / no the game may keep secret (the numbers
-- are then secret too: only for widgets).
function Theme:ColorIf(yes, key, otherKey)
  if not ns.Compat.IsSecret(yes) then return self:Color(yes and key or otherKey) end
  return C_CurveUtil.EvaluateColorFromBoolean(yes, CreateColor(self:Color(key)), CreateColor(self:Color(otherKey))):GetRGBA()
end

-- Draws a soft shadow around frame (DESIGN.md e1 / e2 / e3): one blurred
-- texture in 8 pieces outside the frame, nothing under it, so see-through
-- frames (glass) are not darkened and nothing snaps to uneven 1 px steps.
-- Returns the holder frame (frame.shadow), which callers may show / hide.
-- A skin may draw the edge of e2 (cards, HUD panels) and e3 (windows) in its place: the holder is then
-- its frame. edge: "panel" for an e3 that is no window (tooltips, menus); false: only ever the shadow.
function Theme:CreateShadow(frame, elevation, edge)
  if edge == nil then edge = elevation == 3 and "window" or elevation == 2 and "panel" end
  local art = edge and ns.Look and ns.Look:Frame(frame, edge, frame, frame)
  if art then
    frame.shadow = art
    if edge == "window" then ns.Look:Ground(frame) end
    return art
  end
  local spec = SHADOW[elevation or 1] or SHADOW[1]
  local e, strength, drop = spec[1], spec[2], spec[3]
  local up, down = e - drop, e + drop -- reaches less above, more below
  local holder = CreateFrame("Frame", nil, frame)
  holder:SetAllPoints(frame)
  holder:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
  for _, p in ipairs(SHADOW_PIECES) do
    local t = holder:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetTexture(SHADOW_TEX)
    t:SetTexCoord(p[2], p[3], p[4], p[5])
    t:SetVertexColor(0, 0, 0, strength)
    -- no pixel snapping: the soft edge would wobble at fractional UI scales
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
    if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
    placeShadowPiece(t, frame, p[1], e, up, down)
  end
  frame.shadow = holder
  return holder
end

--------------------------------------------------------------------------
-- Ring: 1px line + soft glow outside a frame (target, low health, dispel, procs)
--   local ring = Theme:CreateRing(bar); ring:SetColor("focus"); ring:Hide()
--------------------------------------------------------------------------

local RING_STEPS = { { 1, 1.0 }, { 2, 0.35 }, { 3, 0.15 } }

local RingMixin = {}

function RingMixin:SetColor(key, alpha)
  local r, g, b = Theme:Color(key)
  for _, t in ipairs(self.lines) do
    t:SetColorTexture(r, g, b, (alpha or 1) * t.alphaMul)
  end
  if self.secret then self.secret, self.faded = nil, nil; self:SetAlpha(1) end
  self:Show()
end

-- a colour the game may keep secret: no maths on it, the whole ring takes the opacity
function RingMixin:SetSecretColor(r, g, b, a)
  self.secret, self.faded = true, nil
  for _, t in ipairs(self.lines) do t:SetColorTexture(r, g, b, t.alphaMul) end
  self:SetAlpha(a)
  self:Show()
end

-- one known colour, there or not by a secret opacity (cheap: the lines are coloured once)
function RingMixin:SetSecretAlpha(key, a)
  if self.faded ~= key then
    self:SetColor(key)
    self.secret, self.faded = true, key
  end
  self:SetAlpha(a)
  self:Show()
end

function Theme:CreateRing(frame)
  local ring = CreateFrame("Frame", nil, frame)
  Mixin(ring, RingMixin)
  ring:SetAllPoints(frame)
  ring:SetFrameLevel(frame:GetFrameLevel() + 5)
  ring.lines = {}
  for _, step in ipairs(RING_STEPS) do
    local d, alphaMul = step[1], step[2]
    local function line(p1, x1, y1, p2, x2, y2, w, h)
      local t = ring:CreateTexture(nil, "OVERLAY")
      t:SetPoint(p1, ring, p1, x1, y1)
      t:SetPoint(p2, ring, p2, x2, y2)
      if w then t:SetWidth(w) else t:SetHeight(h) end
      t.alphaMul = alphaMul
      table.insert(ring.lines, t)
    end
    line("TOPLEFT", -d, d, "TOPRIGHT", d, d, nil, 1)
    line("BOTTOMLEFT", -d, -d, "BOTTOMRIGHT", d, -d, nil, 1)
    line("TOPLEFT", -d, d, "BOTTOMLEFT", -d, -d, 1, nil)
    line("TOPRIGHT", d, d, "BOTTOMRIGHT", d, -d, 1, nil)
  end
  ring:Hide()
  return ring
end

--------------------------------------------------------------------------
-- Factories
--------------------------------------------------------------------------

local function noop() end

-- Flat background, no border (design rule 2). Keeps the backdrop API so
-- callers can still use SetBackdropColor. Blizzard's template redoes the
-- tiling of its art on every size change, with maths on the width: that fails
-- when the size is secret (a panel over a tooltip with secret text), and a
-- flat colour has nothing to tile, so it is off on these frames.
function Theme:FlatBackdrop(frame)
  if not frame.SetBackdrop then Mixin(frame, BackdropTemplateMixin) end
  frame.SetupTextureCoordinates = noop
  frame:SetBackdrop({ bgFile = FLAT })
end

function Theme:ApplyBackdrop(frame, bgKey)
  self:FlatBackdrop(frame)
  frame:SetBackdropColor(self:Color(bgKey or "background"))
end

-- The one tooltip look (DESIGN.md "Tooltips"): the `tooltip` plate, flat, no
-- border, e3 shadow. Every tooltip uses it: Hint, the Shards tooltip, the
-- unit / object / item cards and Blizzard's restyled GameTooltip.
local function paintTooltip(f)
  f:SetBackdropColor(Theme:Color("tooltip"))
end

function Theme:ApplyTooltip(frame)
  self:FlatBackdrop(frame)
  self:CreateShadow(frame, 3, "panel")
  self:Paint(frame, paintTooltip)
  return frame
end

function Theme:CreatePanel(name, parent)
  local f = CreateFrame("Frame", name, parent or UIParent, "BackdropTemplate")
  self:ApplyBackdrop(f)
  self:CreateShadow(f, 3)
  return f
end

function Theme:CreateFontString(parent, size, layer, outline, weight)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  size = size or self:Get().fontSize
  if not outline then size = self:TextSize(size) end
  fs:SetFont(self:Font(weight), size, outline or "")
  fs:SetTextColor(self:Color("text"))
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.9)
  return fs
end

-- Opaque status bar on the design's track colour, with an e1 shadow.
function Theme:CreateStatusBar(parent, withShadow)
  local bar = CreateFrame("StatusBar", nil, parent)
  bar:SetStatusBarTexture(self.media.statusbar)
  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(self:Color("track"))
  bar.bg = bg
  if withShadow then self:CreateShadow(bar, 1) end
  return bar
end

--------------------------------------------------------------------------
-- Classification icon (elite / rare / boss) for unit frames and nameplates:
-- Blizzard's small gold / silver wing, the skull for bosses; a small
-- coloured diamond when this client has no wing icon. Returns true if shown.
--------------------------------------------------------------------------

local CLASS_ICON = {
  elite = { atlas = "nameplates-icon-elite-gold", color = "warning" },
  rareelite = { atlas = "nameplates-icon-elite-silver", color = "textSecondary" },
  rare = { atlas = "nameplates-icon-elite-silver", color = "textSecondary" },
  worldboss = { file = [[Interface\TargetingFrame\UI-TargetingFrame-Skull]], color = "danger" },
  boss = { file = [[Interface\TargetingFrame\UI-TargetingFrame-Skull]], color = "danger" },
}

local function hasAtlas(name)
  return C_Texture.GetAtlasInfo(name) ~= nil
end

function Theme:SetClassificationIcon(tex, classification, size)
  local spec = CLASS_ICON[classification or ""]
  if not spec then tex:Hide() return false end
  size = size or 12
  if tex.SetRotation then tex:SetRotation(0) end
  tex:SetVertexColor(1, 1, 1, 1)
  tex:SetTexCoord(0, 1, 0, 1)
  if spec.atlas and hasAtlas(spec.atlas) then
    tex:SetAtlas(spec.atlas)
    tex:SetSize(size, size)
  elseif spec.file then
    tex:SetTexture(spec.file)
    tex:SetSize(size, size)
  else
    -- fallback: a small diamond in the classification colour
    tex:SetColorTexture(self:Color(spec.color))
    tex:SetSize(math.floor(size * 0.5), math.floor(size * 0.5))
    if tex.SetRotation then tex:SetRotation(math.pi / 4) end
  end
  tex:Show()
  return true
end

local addonName, ns = ...

--------------------------------------------------------------------------
-- Looks: the skins of the HUD (docs/LOOKS.md). A look is a description, Looks/<Name>.lua: its
-- textures and their measures, nothing else. The frames never ask which look is on: they ask
-- for a part, and a part the look doesn't have is drawn the plain way.
--
--   ns.Look:Register("bronze", { label = "...", ... })     a new skin
--   ns.Look:Bar(statusBar)                                 the fill, its shade and leading edge
--   local art = ns.Look:Frame(host, "unit", first, last)   a frame around one or more bars (or nil)
--   art:Fit(first, last, height)                           again after a size change
--   local ring = art:Ring()                                target, low health... in the frame's shape
--   ns.Look:Button(button, size)                           the rim of a square button; false: none
--   ns.Look:Icon(icon, size)                               the rim of an aura or buff icon
--   ns.Look:Press(button)                                  the rim of a text button in a window
--   (panels and windows: Theme:CreateShadow asks for `panel` or `window`; neutrals: Theme:Color)
--   ns.Look:Ground(window)                                 what lies over a window's flat colour
--   ns.Look:Sheet(host, l, t, r, b)                        a sheet of parchment behind a page; false: none
--   ns.Look:Leader(row, from, to)                          the dots from a name to its number
--   ns.Look:Fade(texture, right)                           a slot's plate runs out away from its icon
--   ns.Look:Readable(r, g, b)                              an item quality as a text colour
--   ns.Look:LitButton(button, on)                          an active button
--   local grey, light = ns.Look:Calm()                     how far an action icon is toned down
--
-- (Core/Skin.lua is something else: how Blizzard's windows are restyled.)
-- The choice (General "Skin") applies after a reload: what is drawn is decided once.
--------------------------------------------------------------------------

local Look = { list = {}, byKey = {} }
ns.Look = Look

local FLAT = [[Interface\Buttons\WHITE8x8]]
local MEDIA = [[Interface\AddOns\Shards\Media\Looks\]]

function Look:Register(key, spec)
  spec.key = key
  self.byKey[key] = spec
  table.insert(self.list, spec)
end

-- nothing of its own: every part is drawn the plain way
Look:Register("simple", { label = "Simple" })

-- the saved choice (a look that was removed falls back)
function Look:Saved()
  local key = ns.db and ns.db.profile.theme.look
  return self.byKey[key] and key or self:Default()
end

function Look:Default() return ns.Database.profileDefaults.theme.look end

-- for the settings and the first setup: { key, label }, the default first
function Look:Options()
  local options = {}
  for _, l in ipairs(self.list) do
    table.insert(options, l.key == self:Default() and 1 or #options + 1, { l.key, l.label })
  end
  return options
end

function Look:Save(key)
  if ns.db and self.byKey[key] then ns.db.profile.theme.look = key end
end

-- which look this session is drawn in
function Look:Current()
  if not self.current then
    if not ns.db then return self.byKey.simple end
    self.current = self.byKey[self:Saved()]
  end
  return self.current
end

local function file(name) return MEDIA .. Look:Current().key .. "\\" .. name end

-- soft edges wobble when they snap to pixels at fractional UI scales
local function art(parent, layer, sub, name)
  local t = parent:CreateTexture(nil, layer, nil, sub)
  t:SetSnapToPixelGrid(false)
  t:SetTexelSnappingBias(0)
  if name then t:SetTexture(file(name)) end
  return t
end

--------------------------------------------------------------------------
-- Chance
--------------------------------------------------------------------------

-- Gives numbers from 1 to count that look thrown but are the same each time, so that your frames don't change
-- from login to login. Never the one of the last two before it, nor of the button above it in a bar of 12.
local function dealer(count, seed)
  local past = {}
  return function()
    local n, v = #past
    repeat
      seed = (seed * 16807) % 2147483647
      v = math.floor(seed / 2147483647 * count) + 1
    until count < 4 or (v ~= past[n] and v ~= past[n - 1] and v ~= past[n - 11])
    past[n + 1] = v
    return v
  end
end

--------------------------------------------------------------------------
-- Bars
--------------------------------------------------------------------------

-- Before anything is anchored to the bar's fill. ownEdge: the bar draws its leading edge itself.
function Look:Bar(bar, ownEdge)
  local spec = self:Current().bar
  if not spec then return end
  bar:SetStatusBarTexture(file(spec.fill))
  if spec.track then bar.bg:SetColorTexture(unpack(spec.track)) end
  if spec.shade then
    local t = bar:CreateTexture(nil, "OVERLAY", nil, -8)
    t:SetAllPoints()
    t:SetTexture(FLAT)
    t:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, spec.shade))
  end
  if spec.edge and not ownEdge then
    -- spans the empty part and clips: a full bar has no edge, and the fill does the measuring
    local clip = CreateFrame("Frame", nil, bar)
    clip:SetPoint("TOPLEFT", bar:GetStatusBarTexture(), "TOPRIGHT")
    clip:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
    clip:SetClipsChildren(true)
    clip:SetFrameLevel(bar:GetFrameLevel() + 2)
    local line = clip:CreateTexture(nil, "OVERLAY")
    line:SetColorTexture(unpack(spec.edge))
    line:SetPoint("TOPLEFT")
    line:SetPoint("BOTTOMLEFT")
    line:SetWidth(1)
  end
end

-- only the fill, there and back: a nameplate is the target's now and any other's a moment later
function Look:Fill(bar, on)
  local spec = self:Current().bar
  if spec then bar:SetStatusBarTexture(on and file(spec.fill) or ns.Theme.media.statusbar) end
end

-- a textured fill is darker than a flat one: the look says how deep the health colour goes
function Look:HealthTint(r, g, b)
  local spec = self:Current().bar
  if spec and spec.healthTint then return ns.Theme:Darken(spec.healthTint, r, g, b) end
  return ns.Theme:HealthTint(r, g, b)
end

--------------------------------------------------------------------------
-- Frames: a picture with an opening for the bars, in one of two builds.
--   cap     two ends that keep their shape and a middle that stretches; everything grows with the
--           height of the bars, so the opening always fits them
--   corner  four corners of a fixed size and sides that stretch: a rim as thin on any size (tiles)
-- A ring (target, low health, threat...) is another picture of the same measures, in greys.
--------------------------------------------------------------------------

-- far: another picture of the same measures for the right end (cap only)
local function build(f, spec, name, mirror, layer, sub, far)
  local p = {}
  local function piece(key, x1, x2, y1, y2)
    local t = art(f, layer or "ARTWORK", sub or 0, key == "right" and far or name)
    if mirror then x1, x2 = 1 - x1, 1 - x2 end
    t:SetTexCoord(x1, x2, y1, y2)
    p[key] = t
  end
  if spec.corner then
    local x, y = spec.corner / spec.canvas[1], spec.corner / spec.canvas[2]
    piece("tl", 0, x, 0, y)
    piece("top", x, 1 - x, 0, y)
    piece("tr", 1 - x, 1, 0, y)
    piece("left", 0, x, y, 1 - y)
    piece("right", 1 - x, 1, y, 1 - y)
    piece("bl", 0, x, 1 - y, 1)
    piece("bottom", x, 1 - x, 1 - y, 1)
    piece("br", 1 - x, 1, 1 - y, 1)
  else
    local x = spec.cap / spec.canvas[1]
    piece("left", 0, x, 0, 1)
    piece("middle", x, 1 - x, 0, 1)
    piece("right", 1 - x, 1, 0, 1)
  end
  return p
end

local function between(t, from, p1, to, p2)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", from, p1)
  t:SetPoint("BOTTOMRIGHT", to, p2)
end

local function place(p, spec, mirror, first, last, height)
  local o = spec.opening
  local k = spec.corner and 1 or height / (o[4] - o[2])
  local left, top = o[1] * k, o[2] * k
  local right, bottom = (spec.canvas[1] - o[3]) * k, (spec.canvas[2] - o[4]) * k
  if mirror then left, right = right, left end
  if spec.corner then
    for _, t in ipairs({ p.tl, p.tr, p.bl, p.br }) do
      t:ClearAllPoints()
      t:SetSize(spec.corner, spec.corner)
    end
    p.tl:SetPoint("TOPLEFT", first, "TOPLEFT", -left, top)
    p.tr:SetPoint("TOPRIGHT", first, "TOPRIGHT", right, top)
    p.bl:SetPoint("BOTTOMLEFT", last, "BOTTOMLEFT", -left, -bottom)
    p.br:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", right, -bottom)
    between(p.top, p.tl, "TOPRIGHT", p.tr, "BOTTOMLEFT")
    between(p.bottom, p.bl, "TOPRIGHT", p.br, "BOTTOMLEFT")
    between(p.left, p.tl, "BOTTOMLEFT", p.bl, "TOPRIGHT")
    between(p.right, p.tr, "BOTTOMLEFT", p.br, "TOPRIGHT")
    return
  end
  p.left:ClearAllPoints()
  p.left:SetPoint("TOPLEFT", first, "TOPLEFT", -left, top)
  p.left:SetPoint("BOTTOMLEFT", last, "BOTTOMLEFT", -left, -bottom)
  p.left:SetWidth(spec.cap * k)
  p.right:ClearAllPoints()
  p.right:SetPoint("TOPRIGHT", first, "TOPRIGHT", right, top)
  p.right:SetPoint("BOTTOMRIGHT", last, "BOTTOMRIGHT", right, -bottom)
  p.right:SetWidth(spec.cap * k)
  between(p.middle, p.left, "TOPRIGHT", p.right, "BOTTOMLEFT")
end

-- the calls of Theme:CreateRing
local LookRing = {}

function LookRing:SetSecretColor(r, g, b, a) -- the game may keep all four secret: no maths
  self.faded = nil
  for _, t in pairs(self.pieces) do t:SetVertexColor(r, g, b) end
  self:SetAlpha(a)
  self:Show()
end

function LookRing:SetColor(key, alpha)
  local r, g, b = ns.Theme:Color(key)
  self:SetSecretColor(r, g, b, alpha or 1)
end

-- one known colour, there or not by a secret opacity (cheap: coloured once)
function LookRing:SetSecretAlpha(key, a)
  if self.faded ~= key then
    self:SetColor(key)
    self.faded = key
  end
  self:SetAlpha(a)
  self:Show()
end

local FrameArt = {}

-- height: of the bars, first to last with the gap between them
function FrameArt:Fit(first, last, height)
  self.first, self.last, self.height = first, last, height
  place(self.pieces, self.spec, self.mirror, first, last, height)
  for _, ring in ipairs(self.rings) do place(ring.pieces, self.spec, self.mirror, first, last, height) end
  if self.wear then
    -- on the metal only: past the dark line round the bars, short of the ornaments on the ends
    local o = self.spec.opening
    local k = height / (o[4] - o[2])
    local thick, off = math.max(1, (self.spec.rim - 1) * k), k
    local top, bottom = self.wear[1], self.wear[2]
    top:ClearAllPoints()
    top:SetPoint("BOTTOMLEFT", first, "TOPLEFT", 11 * k, off)
    top:SetPoint("BOTTOMRIGHT", first, "TOPRIGHT", -11 * k, off)
    top:SetHeight(thick)
    bottom:ClearAllPoints()
    bottom:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 11 * k, -off)
    bottom:SetPoint("TOPRIGHT", last, "BOTTOMRIGHT", -11 * k, -off)
    bottom:SetHeight(thick)
  end
  if self.divider then
    -- the strip between two bars
    for i, t in ipairs(self.divider) do
      t:SetShown(first ~= last)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", first, "BOTTOMLEFT", 0, 1 - i)
      t:SetPoint("TOPRIGHT", first, "BOTTOMRIGHT", 0, 1 - i)
    end
  end
end

-- how far the frame's body reaches past the bars, for what stands right under them
function FrameArt:Outset() return self.spec.rim or 0 end

-- a hidden ring in the frame's own shape, in place of Theme:CreateRing. which: "ring", or "inner"
-- for one inside the edge, that shows beside a ring. nil: the look has none
function FrameArt:Ring(which)
  local name = self.spec[which or "ring"]
  if not name then return nil end
  local ring = CreateFrame("Frame", nil, self)
  Mixin(ring, LookRing)
  ring:SetAllPoints(self)
  ring:SetFrameLevel(self.first:GetFrameLevel() + 2) -- over the fill, under the texts
  ring.pieces = build(ring, self.spec, name, self.mirror)
  place(ring.pieces, self.spec, self.mirror, self.first, self.last, self.height)
  ring:Hide()
  table.insert(self.rings, ring)
  return ring
end

-- Frames of one kind differ: the left end of one of the pictures in `files`, the right end of another, and two of the
-- stretches of the wear, along the top and (fainter: that edge is dark) the bottom.
local STRETCHES, LOWER = 8, 0.35
local dealers = {}

local function throw(kind, count, seed)
  local d = dealers[kind]
  if not d then
    d = { left = dealer(count, seed), right = dealer(count, seed * 3), wear = dealer(STRETCHES * 2, seed * 5) }
    dealers[kind] = d
  end
  return d
end

local function wearOf(f, name, nextOne)
  local list = {}
  for i = 1, 2 do
    local t = art(f, "ARTWORK", 1, name)
    local v = nextOne() - 1
    local a = math.floor(v / 2) / STRETCHES
    local b = a + 1 / STRETCHES
    if v % 2 == 1 then a, b = b, a end -- turned round
    t:SetTexCoord(a, b, i - 1, 2 - i) -- the lower one upside down: its nicks on the outer edge too
    if i == 2 then t:SetAlpha(LOWER) end
    list[i] = t
  end
  return list
end

-- more room between two framed things that stand close together
function Look:Spread() return self:Current().frames and 4 or 0 end

-- kind: a key of the look's `frames`; first, last: the top and the bottom bar; mirror: the
-- other way round (the target faces the player)
function Look:Frame(host, kind, first, last, height, mirror)
  local spec = self:Current().frames
  spec = spec and spec[kind]
  if not spec then return nil end
  local f = CreateFrame("Frame", nil, host)
  Mixin(f, FrameArt)
  f:SetAllPoints(host)
  f:SetFrameLevel(math.max(0, first:GetFrameLevel() - 1))
  f.spec, f.mirror, f.rings = spec, mirror, {}
  local files = spec.files
  local d = files and throw(kind, #files, 1000 + 37 * #kind + spec.canvas[2])
  f.pieces = build(f, spec, d and files[d.left()] or spec.file, mirror, nil, nil, d and files[d.right()])
  if d and spec.wear then f.wear = wearOf(f, spec.wear, d.wear) end
  if spec.divider then
    f.divider = {}
    for i, color in ipairs(spec.divider) do
      local t = f:CreateTexture(nil, "ARTWORK", nil, 1)
      t:SetColorTexture(unpack(color))
      t:SetHeight(1)
      f.divider[i] = t
    end
  end
  f:Fit(first, last, height)
  return f
end

--------------------------------------------------------------------------
-- Windows: their ground, sheets of parchment. All of them textures on the
-- window's own frame, so that nothing changes its place among the frames.
--------------------------------------------------------------------------

function Look:Ground(f)
  local name = self:Current().ground
  if not name or f.lookGround then return end
  f.lookGround = art(f, "BACKGROUND", 1, name)
  f.lookGround:SetAllPoints()
end

local FLUSH = { 0, 0 }

-- behind the texts of host; l, t, r, b: how far it reaches past the host (inside: negative)
function Look:Sheet(host, l, t, r, b)
  local spec = self:Current().sheet
  if not spec then return false end
  local paper = art(host, "BACKGROUND", 2, spec.file)
  paper:SetPoint("TOPLEFT", -l, t)
  paper:SetPoint("BOTTOMRIGHT", r, -b)
  FLUSH[3], FLUSH[4] = spec.canvas[1], spec.canvas[2]
  local edge = { canvas = spec.canvas, corner = spec.corner, opening = FLUSH }
  place(build(host, edge, spec.edge, false, "BACKGROUND", 3), edge, false, paper, paper)
  return true
end

function Look:Leader(row, from, to)
  local spec = self:Current().sheet
  if not spec then return end
  local t = row:CreateTexture(nil, "ARTWORK")
  t:SetTexture(file(spec.dots), "REPEAT", "CLAMP")
  t:SetHorizTile(true)
  t:SetVertexColor(unpack(spec.line))
  t:SetHeight(4)
  t:SetPoint("BOTTOMLEFT", from, "BOTTOMRIGHT", 5, 0)
  t:SetPoint("BOTTOMRIGHT", to, "BOTTOMLEFT", -5, 0)
end

function Look:Fade(t, right)
  if not self:Current().fade then return end
  local on, off = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 0)
  t:SetGradient("HORIZONTAL", right and off or on, right and on or off)
end

function Look:Readable(r, g, b)
  local lift = self:Current().lift
  if lift and 0.3 * r + 0.59 * g + 0.11 * b < 0.45 then return ns.Theme:Lighten(lift, r, g, b) end
  return r, g, b
end

-- the rim round a text button that has a plate; the caller shows and hides it with the plate
function Look:Press(b)
  local f = self:Frame(b, "press", b, b)
  if f then f:SetFrameLevel(b:GetFrameLevel()) end -- outside the button: over what is behind it
  return f
end

-- the rim round an aura or buff icon, after its shadow is made; a tiny icon stays plain
function Look:Icon(icon, size)
  local spec = self:Current().frames
  spec = spec and spec.icon
  if not spec or size < (spec.min or 0) then return nil end
  local f = self:Frame(icon, "icon", icon, icon, size)
  if icon.shadow then icon.shadow:Hide() end -- the rim has its own
  return f
end

--------------------------------------------------------------------------
-- Square buttons: a rim over the edge, the icon inside it. b has icon, bg and shadow; hover,
-- rangeTint, hotkey and count if it uses them. A button with a small symbol in place of an icon
-- has a texture `slot` (and no bg), which fills the rim; the symbol keeps its place.
--------------------------------------------------------------------------

-- Which rim a button gets: thrown (dealer above), and turned left to right or not (never over: the light comes from above)
local nextRim

local function deal(rims)
  nextRim = nextRim or dealer(#rims * 2, 4241)
  local v = nextRim() - 1
  return rims[math.floor(v / 2) + 1], v % 2 == 1
end

function Look:Button(b, size)
  local spec = self:Current().button
  if not spec then return false end
  local k = size / spec.size
  if not b.rim then
    local mirror
    b.rimFiles, mirror = deal(spec.rims) -- { plain, lit }
    b.rim = art(b, "ARTWORK", 3, b.rimFiles[1])
    b.rim:SetPoint("CENTER")
    if mirror then b.rim:SetTexCoord(1, 0, 0, 1) end
    if spec.shade then -- the icon lies in the rim, not on it
      b.rimShade = art(b, "ARTWORK", 2, spec.shade)
      b.rimShade:SetAllPoints(b.slot or b.icon)
    end
    if b.bg then b.bg:ClearAllPoints(); b.bg:SetAllPoints(b.icon) end
    local back = b.slot or b.bg
    back:SetColorTexture(unpack(spec.empty))
    b.emptyBgAlpha = 1
    if b.hover then b.hover:SetAllPoints(b.icon) end
    if b.rangeTint then b.rangeTint:SetAllPoints(b.icon) end
    local pushed = b.GetPushedTexture and b:GetPushedTexture()
    if pushed then pushed:SetAllPoints(b.icon) end
  end
  if b.rimShade then for _, t in ipairs(b.edge or {}) do t:Hide() end end -- in place of the plain inner shadow
  b.rim:SetSize(spec.canvas * k, spec.canvas * k)
  local inset = spec.inset * k
  local inside = b.slot or b.icon
  inside:ClearAllPoints()
  inside:SetPoint("TOPLEFT", inset, -inset)
  inside:SetPoint("BOTTOMRIGHT", -inset, inset)
  if b.hotkey then b.hotkey:SetPoint("TOPRIGHT", -inset - 1, -inset - 1) end
  if b.count then b.count:SetPoint("BOTTOMRIGHT", -inset - 1, inset + 1) end
  if b.shadow then b.shadow:Hide() end -- the rim has its own
  return true
end

-- the see-through plate behind an action bar: not under buttons with a frame of their own
function Look:BarPlate()
  local spec = self:Current().button
  return not spec or spec.plate == true
end

function Look:LitButton(b, on)
  on = on and true or false
  if not b.rim or b.rimLit == on then return end
  b.rimLit = on
  b.rim:SetTexture(file(b.rimFiles[on and 2 or 1]))
end

function Look:Calm()
  local calm = self:Current().button
  calm = calm and calm.calm
  if calm then return calm[1], calm[2] end
  return 0, 0.9 -- a touch darker than raw icons: calmer bars, text reads better
end

local addonName, ns = ...

-- A skin and a set of fonts together, before either is on: a frame, a cast bar, some buttons and a quest window. The
-- metal is a picture of each skin (scripts/looks.js samples), the words and the icons are the game's, laid over and under it.

local Theme = ns.Theme
local LookPreview = {}
ns.LookPreview = LookPreview

local W, H = 624, 156 -- as the picture is drawn
local ICONS = { "Ability_Warrior_Charge", "Spell_Fire_FlameBolt", "Spell_Holy_HolyBolt", "Ability_Stealth", "INV_Potion_54" }

-- the game's font may lack the letters of another language: these are in the client's own
local WORDS = {
  ruRU = { "Бранок", "Огненная стрела", "Староста", "Письмо старосте",
    "Отнесите это письмо старосте деревни. Дорога займёт день, и в лесу неспокойно.", "Награда: дорожный плащ" },
  default = { "Brannoc", "Fireball", "Village Elder", "A Letter Home",
    "Take this letter to the village elder. The road is a day long, and the woods are restless.", "Reward: Traveler's Cloak" },
}

-- { word or text, x, y, size, heading or text, colour, width, right-aligned }
local TEXTS = {
  { 1, 18, 9, 15, "heading", "text" },
  { "60", 86, 12, 11, "text", "textMuted" },
  { "2418", 172, 35, 12, "text", "text", 116, true },
  { 2, 24, 77, 11, "text", "text" },
  { "1.2", 228, 77, 11, "text", "text", 60, true },
  { 3, 330, 13, 13, "heading", "title" },
  { 4, 334, 41, 17, "heading", "heading" },
  { 5, 334, 65, 12, "text", "page", 266 },
  { 6, 364, 120, 12, "text", "page" },
}

local function colorOf(look, key)
  local c = look.colors and look.colors[key] or Theme.presets[Theme:Current()][key]
  return c[1], c[2], c[3], c[4]
end

-- f.tall: its height at this width
function LookPreview:Create(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(W, H)
  f:SetScale(width / W)
  f.tall = H * width / W
  f.art = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.art:SetAllPoints()
  local function icon(name, x, y, size)
    local t = f:CreateTexture(nil, "ARTWORK", nil, 1)
    t:SetSize(size, size)
    t:SetPoint("TOPLEFT", x, -y)
    t:SetTexture("Interface\\Icons\\" .. name)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
  for i, name in ipairs(ICONS) do icon(name, 18 + (i - 1) * 46, 104, 36) end
  icon("INV_Misc_Cape_02", 335, 115, 22)
  local words = WORDS[GetLocale()] or WORDS.default
  f.texts = {}
  for i, t in ipairs(TEXTS) do
    local fs = Theme:CreateFontString(f, t[4], "OVERLAY", nil, "medium")
    fs:SetPoint("TOPLEFT", t[2], -t[3])
    if t[7] then
      fs:SetWidth(t[7])
      fs:SetSpacing(2)
      fs:SetMaxLines(3)
    end
    fs:SetJustifyH(t[8] and "RIGHT" or "LEFT")
    fs:SetText(type(t[1]) == "number" and words[t[1]] or t[1])
    f.texts[i] = fs
  end
  -- the level stands after the name, in any font
  f.texts[2]:ClearAllPoints()
  f.texts[2]:SetPoint("BOTTOMLEFT", f.texts[1], "BOTTOMRIGHT", 6, 1)

  function f:Draw(lookKey, fonts)
    local look = ns.Look.byKey[lookKey]
    local heading, text = Theme:FontSetFiles(fonts)
    self.art:SetTexture("Interface\\AddOns\\Shards\\Media\\Looks\\sample-" .. lookKey .. ".tga")
    for i, t in ipairs(TEXTS) do
      self.texts[i]:SetFont(t[5] == "heading" and heading or text, t[4], "")
      self.texts[i]:SetTextColor(colorOf(look, t[6]))
    end
  end
  return f
end

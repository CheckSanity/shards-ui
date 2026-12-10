local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Sample states for preview mode (/shards preview, Edit Mode). They mirror
-- the design prototype so every visual state can be checked in game.
-- Returns fresh tables each call (aura timers are relative to now).

local function icon(name) return "Interface\\Icons\\" .. name end

function ns.BuildUnitFramePreview()
  local now = GetTime()
  -- d = { tex, name, desc, duration, left, count, dispelName, mine, sourceName, helpful, spellId }
  -- mine: true = cast by you (bright), false = by someone else (dimmed)
  local function aura(d)
    return {
      icon = icon(d[1]), name = d[2], desc = d[3], duration = d[4], expirationTime = now + d[5],
      count = d[6], dispelName = d[7], mine = d[8], sourceName = d[9], helpful = d[10], spellId = d[11],
    }
  end

  -- player power follows your real class, so casters see the mana cost preview
  local _, powerToken = UnitPowerType("player")
  local caster = powerToken == "MANA"
  local myName, mySurname = ns.Compat.UnitNames("player") -- surname: _forever_ only
  local player = {
    name = myName or "Thalren", surname = mySurname, level = 60, isPlayer = true,
    class = select(2, UnitClass("player")) or "WARRIOR",
    health = 11600, healthMax = 20000, inCombat = true,
    comboPoints = 3, -- when the Combo points setting puts them on your frame
    healTotal = 4400, healMine = 0, -- two other healers on you
    debuffs = { aura({ "Spell_Nature_CorrosiveBreath", "Corrosive Poison", "Armor reduced by 60. 9 Nature damage every 3 sec.",
      12, 9, nil, "Poison", false, "Defias Pillager", nil, 13526 }) },
  }
  if caster then
    player.powerToken, player.power, player.powerMax = "MANA", 2800, 4000
    player.castCost = { cost = 480, max = 4000, name = "Greater Heal" }
  else
    player.powerToken, player.power, player.powerMax = powerToken or "RAGE", 64, 100
  end

  return {
    player = player,
    target = {
      name = "Defias Pillager", level = 62, reaction = "hostile", classification = "elite",
      health = 3900, healthMax = 9530, powerToken = "MANA", power = 780, powerMax = 1000,
      healTotal = 2000, healMine = 0, -- an enemy healer is healing your target
      comboPoints = 3, -- drawn for rogues and druids only (layout.combo)
      debuffs = {
        aura({ "Ability_Gouge", "Rend", "Bleeding for 66 damage every 3 sec.", 21, 12, 3, nil, true, nil, nil, 11574 }),
        aura({ "Ability_Warrior_Sunder", "Sunder Armor", "Armor decreased by 450.", 30, 24, 3, nil, true, nil, nil, 11597 }),
        aura({ "Spell_Frost_FrostNova", "Frost Nova", "Frozen in place.", 8, 3, nil, "Magic", false, "Morwen", nil, 10230 }),
        aura({ "Spell_Shadow_ShadowWordPain", "Shadow Word: Pain", "120 Shadow damage every 3 sec.", 18, 9, nil, "Magic", false, "Elaria", nil, 10894 }),
      },
      buffs = {
        aura({ "Spell_Holy_PowerWordShield", "Power Word: Shield", "Absorbs 942 damage.", 30, 18, nil, nil, false, "Defias Conjurer", true, 10901 }),
        aura({ "Spell_Holy_MagicalSentry", "Arcane Intellect", "Increases Intellect by 31.", 0, 0, nil, nil, false, "Defias Conjurer", true, 10157 }),
      },
    },
    targettarget = {
      name = myName or "Thalren", surname = mySurname, level = 60, isPlayer = true,
      class = select(2, UnitClass("player")) or "WARRIOR", health = 18400, healthMax = 20000,
    },
    focus = {
      name = "Defias Conjurer", level = 58, reaction = "hostile", health = 81, healthMax = 100, percentOnly = true,
    },
    pet = {
      name = "Wolf", level = 58, reaction = "friendly", health = 2100, healthMax = 3000,
      powerToken = "FOCUS", power = 60, powerMax = 100,
    },
    -- party samples: Group Frames (GroupFrames.lua, sampleParty)
  }
end

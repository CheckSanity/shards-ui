local addonName, ns = ...

-- Starting over: this profile, this character, or everything Shards ever saved
-- (docs/ONBOARDING.md "Reset and delete"). Each asks first and reloads.
--
-- Everything: what Shards changed in the game goes back first (its originals are in the
-- data about to go), then the saved tables are replaced. ns.db keeps the old ones until
-- the reload, so nothing that saves at logout reaches the new file. Another character's
-- own file can't be reached from here: Database:Init empties it at its next login
-- (global.wipedAt).

local Reset = { name = "Reset", enabled = true, db = {} }
ns.Reset = Reset

local function me() return ns.Database:CharacterLabel(ns.Database.charKey) end

-- reload: yes always ends in one
local function ask(text, acceptText, accept, reload, cancel)
  ns.Popup:Ask({ text = text, reload = reload, acceptText = acceptText, danger = true, careful = true, cancel = cancel, accept = function()
    if InCombatLockdown() then ns:Print("Not in combat.") return end -- game settings and the reload
    accept()
  end })
end

function Reset:Profile()
  local name = ns.Database:GetProfileName()
  ask(("Reset \"%s\"?\nEvery setting and position in it goes back to the default, with a gamepad and without. The UI reloads."):format(name),
    "Reset", function()
      ns.Database:ResetProfile()
      ns.Reload:Now()
    end, true)
end

function Reset:Character()
  ask(("Reset %s?\nThe role, Buff Reminders and Click Casting of this character start from their defaults. Profiles stay. The UI reloads."):format(me()),
    "Reset", function()
      ns.Database:ResetCharacter()
      ns.Reload:Now()
    end, true)
end

local function delete()
  ns.Scale:GiveBack()
  ns.Screen:Stop()
  ns.Database:Wipe()
  ns.Reload:Now()
end

function Reset:Everything()
  ask("Delete everything Shards saved?\nAll profiles, every character's lists, bags and professions seen on other characters, and logs. It can't be undone.\n\n"
    .. "The game's own settings go back to what they were before Shards. Key bindings and chat tabs stay. The UI reloads.",
    "Delete", function()
      local stuck = ns.CVars:RestoreAll()
      if #stuck == 0 then return delete() end
      -- the next question once this one is closed
      C_Timer.After(0, function()
        ask("The game didn't take these settings back:\n" .. table.concat(stuck, "\n") .. "\n\nDelete anyway? Their old values are lost then.",
          "Delete", delete, true, function() ns.Reload:Now() end) -- no: Shards' own values again
      end)
    end)
end

Reset.settings = {
  { section = "Start over", desc = "Each asks first." },
  { type = "button", label = "Reset this profile", pad = "shared", only = "pad", button = "Reset", variant = "danger",
    desc = "Every setting in it back to the default, with a gamepad and without.",
    func = function() Reset:Profile() end },
  { type = "button", label = "Reset this character", pad = "shared", button = "Reset", variant = "danger",
    desc = "Buff Reminders and Click Casting of this character. Profiles stay.",
    func = function() Reset:Character() end },
  { type = "button", label = "Delete everything", pad = "shared", button = "Delete", variant = "danger",
    desc = "All profiles, all characters, everything Shards saved. The game's own settings go back to what they were. It can't be undone.",
    func = function() Reset:Everything() end },
}

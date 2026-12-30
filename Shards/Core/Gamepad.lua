local addonName, ns = ...

-- What Desktop needs to know of a gamepad: a key binding can name its buttons, and the game's
-- option can be turned on in play. Everything else is the pack Shards_Gamepad.

local Gamepad = {}
ns.Gamepad = Gamepad

--------------------------------------------------------------------------
-- Binding text: short labels for pad buttons on action buttons
--------------------------------------------------------------------------

local PAD_LABELS = {
  PAD1 = "A", PAD2 = "B", PAD3 = "X", PAD4 = "Y",
  PADLSHOULDER = "LB", PADRSHOULDER = "RB", PADLTRIGGER = "LT", PADRTRIGGER = "RT",
  PADDUP = "DU", PADDDOWN = "DD", PADDLEFT = "DL", PADDRIGHT = "DR",
  PADLSTICK = "LS", PADRSTICK = "RS", PADBACK = "Back", PADFORWARD = "Start",
  PADSOCIAL = "Share", PADSYSTEM = "Sys",
}

local MOD_LABELS = { SHIFT = "s", CTRL = "c", ALT = "a" }

function Gamepad:FormatBinding(binding)
  if not binding or binding == "" then return "" end
  local parts = { strsplit("-", binding) }
  local key = table.remove(parts)
  local out = ""
  for _, mod in ipairs(parts) do out = out .. (MOD_LABELS[mod] or PAD_LABELS[mod] or mod) end
  return out .. (PAD_LABELS[key] or key)
end

-- Blizzard's console UI ("Gamepad UI" in Options > Gamepad) is live: its own focus
-- navigation, prompts and bars; only in the camelot game type
function Gamepad:IsBlizzardPadUI()
  local style = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle and C_InputInterfaceStyle.GetCurrentStyle()
  return style ~= nil and Enum.InputDeviceInterfaceType ~= nil and style == Enum.InputDeviceInterfaceType.Gamepad
end

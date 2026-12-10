local addonName, ns = ...

-- Missing keys return the key itself, so untranslated strings still show up.
local L = setmetatable({}, { __index = function(_, key) return key end })
ns.L = L

L["ADDON_LOADED_MSG"] = "loaded. Type |cffffd200/shards|r for options."
L["RELOAD_REQUIRED"] = "A UI reload is required to apply this change."
L["IN_COMBAT"] = "Can't do that in combat. It will run when combat ends."
L["IN_COMBAT_EDIT"] = "Can't edit the layout in combat."
L["EDIT_MODE_ON"] = "Edit layout: drag frames, then Save (Enter) or Cancel (Esc)."
L["LAYOUT_SAVED"] = "Layout saved."
L["LAYOUT_CANCELLED"] = "Layout changes cancelled."
L["DEBUG_ON"] = "Debug mode enabled."
L["DEBUG_OFF"] = "Debug mode disabled."
L["NO_ERRORS"] = "No errors logged."
L["UNKNOWN_MODULE"] = "Unknown module: %s"
L["UNKNOWN_COMMAND"] = "Unknown command: %s. Type |cffffd200/shards help|r."
L["NOT_IMPLEMENTED"] = "Not implemented yet."

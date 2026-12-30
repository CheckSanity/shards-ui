local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Strip") then return end

-- The top strip with a gamepad: no menu row. Nothing can point at it, and the game's own
-- wheel (the Menu button) opens every window it had.

local M = ns:GetModule("Strip")

function M:CreateMenu() end

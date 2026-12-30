local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns:GetModule("Bags") then return end

-- Bags and bank with a gamepad (the base: Bags.lua). Blizzard's navigation drives them
-- (docs/PAD_FLOW.md): the item buttons are its secure ones, so A and X must be its clicks.
--
--   A   picks an item up, then puts it on another slot (moves, swaps, stacks)
--   X   uses, equips or opens it; attaches it while a letter is being written
--   Y   its menu: put it on the action bar, split, destroy
--   B   puts back what is held, then closes
-- On a bag slot of the bank: A shows only that bag, or puts the held one in; Y takes the bag out.

local M = ns:GetModule("Bags")
local pickupItem = C_Container.PickupContainerItem

M.SlotText.equip = "Pick a bag up, then place it here."
M.SlotText.bankOwn = "Comes with the bank."

-- items came or went, or the bag slots opened: Blizzard's navigation collects the tiles again
local refresh = M.Window.Refresh
function M.Window:Refresh(...)
  refresh(self, ...)
  local slots = self.slotsOpen == true
  if self.shown and (#self.shown ~= self.padCount or slots ~= self.padSlots) then
    self.padCount, self.padSlots = #self.shown, slots
    ns.Pad:Refresh(self)
  end
end

-- "Put on action bar" hands the item to the Gamepad Bars' placing mode: the bags go
-- faint (closing them would empty the cursor), the bar lights up, and the button
-- combination you press is where it goes
local rows = M.ItemMenuRows
function M:ItemMenuRows(items, tile, item, name)
  local bars = ns:IsModuleActive("GamepadBars") and ns:GetModule("GamepadBars")
  table.insert(items, { text = "Put on action bar", disabled = not bars or InCombatLockdown(),
    func = function()
      local bag, slot, id = item.bag, item.slot, C_Container.GetContainerItemID(item.bag, item.slot)
      bars:StartBinding(function()
        if C_Container.GetContainerItemID(bag, slot) == id then pickupItem(bag, slot) end
      end, name)
    end })
  if bars then
    table.insert(items, { text = "Edit action bar", func = function()
      bars:StartEditing()
    end })
  end
  rows(self, items, tile, item, name)
  -- (Blizzard's window for the number can't take the pad in a fight)
  if ns.Pad:Locked() then
    for _, row in ipairs(items) do row.disabled = row.disabled or row.text == "Split stack" end
  end
end

function M:PadItemMenu()
  local cur = ns.Pad:Current()
  if cur then self:ItemMenu(cur) end
end

-- The gamepad radial's Character opens the backpack too, in the same frame
-- (GamepadRadial.lua ToggleCharacterAndOpenBags). Our character window lists
-- what fits each slot itself: the bags stay as they are.
local replace = M.ReplaceBlizzard
function M:ReplaceBlizzard()
  replace(self)
  if _G.ToggleCharacter then
    hooksecurefunc("ToggleCharacter", function(tab)
      if tab == "PaperDollFrame" and self.actionQueued then self.pendingAction = nil end
    end)
  end
end

-- An item's tooltip sits beside the window, like the character window's, not over the items.
-- Blizzard's button places it here on focus and at every refill, before it has its lines.
if _G.ContainerFrameItemButton_CalculateItemTooltipAnchors then
  hooksecurefunc("ContainerFrameItemButton_CalculateItemTooltipAnchors", function(b, tip)
    if b.live and b.shItem then ns.Pad:AnchorTooltip(tip, b) end
  end)
end

local function hints(cur)
  if GetCursorInfo() then return { PAD1 = "Place" } end
  if cur and cur.shItem then
    -- the game's right click attaches it while a letter is being written
    local letter = _G.SendMailFrame and _G.SendMailFrame:IsVisible()
    return { PAD1 = "Pick up", PAD3 = letter and "Attach" or nil, PAD4 = "More" }
  end
end

-- a bank bag slot in focus
local function bankHints(cur)
  if GetCursorInfo() then return { PAD1 = "Place" } end
  if not (cur and cur.container) then return end
  local filled = ns.Inventory.NumSlots(cur.bag) > 0
  return { PAD1 = filled and "Show only this" or nil, PAD4 = cur.link and not cur.locked and "Take out" or nil }
end

-- The bags opened in a fight (Core/Fight.lua): items can be looked at, moved and
-- destroyed. Using one is a secure click, which can't be given to a key then.
local function tileLeave(b)
  GameTooltip_Hide()
  ns.ItemTile.HideTooltip(b)
end

local function tileEnter(b)
  if not (b.shItem and b.shItem.link) or ns.ItemTile.ShowTooltip(b, b.shItem) then return end
  ns.ItemTile.TipOwner(b)
  pcall(GameTooltip.SetHyperlink, GameTooltip, b.shItem.link)
  GameTooltip:Show()
end

local live = M.Window.LiveTile
function M.Window:LiveTile(...)
  local b = live(self, ...)
  if b and not b.padEnter then b.padEnter, b.padLeave = tileEnter, tileLeave end
  return b
end

local function fightActions(cur)
  if not cur then return {} end
  local item, holding = cur.live and cur.shItem, GetCursorInfo() ~= nil
  if not item then return holding and { PAD1 = { "Place", function() cur:Click("LeftButton") end } } or {} end
  return {
    PAD1 = { holding and "Place" or "Pick up", function() pickupItem(item.bag, item.slot) end },
    PAD4 = not holding and { "More", function() M:PadItemMenu() end } or nil,
  }
end

local create = M.CreateWindow
function M:CreateWindow(kind)
  local f = create(self, kind)
  f.search.hint:SetText(kind == "bags" and "Search" or "Search the bank")
  if kind == "bags" then
    ns.Pad:Attach(f, {
      drive = "blizzard", own = true,
      close = function() self:CloseBags() end,
      hints = hints,
      actions = { PAD4 = { nil, function() self:PadItemMenu() end } },
      -- the item's right click, as a secure click
      secure = { PAD3 = { label = "Use", button = "RightButton",
        match = function(cur) return cur.shItem ~= nil and not GetCursorInfo() end } },
      fight = {
        take = function() return self.openedBy == "user" end, -- not when the game opened them
        first = function() return f.shown[1] end,
        actions = fightActions,
      },
    })
  else
    ns.Pad:Attach(f, {
      drive = "blizzard", own = true,
      close = function(win) win:Hide() end,
      hints = bankHints,
      actions = { PAD4 = { nil, function(win)
        local cur = ns.Pad:Current()
        if cur and cur.container then win:TakeBag(cur) end
      end } },
    })
  end
  return f
end

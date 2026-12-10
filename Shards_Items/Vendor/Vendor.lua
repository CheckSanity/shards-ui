local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)

-- Vendor: sells junk and repairs at merchants. Works with Shards bags and
-- with Blizzard's: it reads the containers itself (ns.Inventory).
--   sell junk   off | ask | auto. Ask: with Shards bags on, their Junk
--               section shows "Sell all · total" (Bags calls Vendor:SellJunk);
--               with Blizzard's bags, a small "Sell junk · total" button sits
--               on top of the merchant window.
--   repair      off | your gold | guild bank first, then your gold
--   never sell  grey items kept by name

local Inventory = ns.Inventory
local Plain, IsSecret = ns.Compat.Plain, ns.Compat.IsSecret

local M = ns:NewModule("Vendor", {
  settings = {
    { section = "Junk", desc = "Grey items, worth something only to a merchant." },
    { key = "sellJunk", pad = "shared", type = "choice", label = "Sell junk",
      desc = "Ask: a \"Sell all\" button with the total, in the bags' Junk section (with Blizzard's bags, on top of the merchant window). Automatically: sold as soon as a merchant opens.",
      default = "auto", options = { { "off", "Off" }, { "ask", "Ask" }, { "auto", "Automatically" } } },
    { key = "keep", pad = "follow", type = "text", label = "Never sell",
      desc = "Grey items to keep, by name, separated by commas. Press Enter to save.",
      default = "", width = 240, placeholder = "Light Feather, Torch",
      enable = function(m) return m.db.sellJunk ~= "off" end },

    { section = "Repair" },
    { key = "repair", pad = "shared", type = "choice", label = "Repair",
      desc = "Repairs everything when a merchant who can repair opens, with one line in chat for the cost. Guild bank first: when your guild allows it and has enough, else your own gold.",
      default = "own", options = { { "off", "Off" }, { "own", "Your gold" }, { "guild", "Guild bank first" } } },
  },
})

--------------------------------------------------------------------------
-- Junk
--------------------------------------------------------------------------

-- the "never sell" names, read again when the text changes
local keepSource, keepNames = nil, {}

function M:IsKept(item)
  local text = self.db.keep or ""
  if text ~= keepSource then
    keepSource, keepNames = text, {}
    for name in text:gmatch("[^,;\n]+") do
      name = name:match("^%s*(.-)%s*$"):lower()
      if name ~= "" then keepNames[name] = true end
    end
  end
  local name = item.name
  if type(name) ~= "string" or IsSecret(name) then return false end
  return keepNames[name:lower()] == true
end

-- grey items in your bags that would be sold, and what they fetch
function M:JunkList()
  local items = Inventory.Scan(Inventory.BAG_IDS)
  local list, total = {}, 0
  for _, item in ipairs(items) do
    -- an item whose name isn't loaded yet can't be checked against "Never sell": skip it this time
    local unknown = item.pending or type(item.name) ~= "string"
    if Inventory.IsJunk(item) and not item.locked and item.family == 0 and not unknown and not self:IsKept(item) then
      table.insert(list, item)
      total = total + (item.sellPrice or 0) * (item.count or 1)
    end
  end
  return list, total
end

-- sells in small batches (the server drops a flood), only while the
-- merchant stays open; one line in chat with the total
function M:SellJunk()
  if self.selling or not self.merchantOpen or InCombatLockdown() then return end
  local list, total = self:JunkList()
  if #list == 0 then return end
  self.selling = true
  self:UpdatePrompt()
  local use = C_Container.UseContainerItem
  local i, sold = 0, 0
  local function finish()
    self.selling = false
    if sold > 0 then
      ns:Print(("Sold %d junk item%s for %s."):format(sold, sold == 1 and "" or "s", Inventory.FormatMoney(total, true)))
    end
    self:UpdatePrompt()
  end
  local function step()
    if not self.merchantOpen or InCombatLockdown() then finish() return end
    for _ = 1, 6 do
      i = i + 1
      local it = list[i]
      if not it then finish() return end
      -- the slot may have changed since the scan: only sell what is still there
      local now = Inventory.ReadSlot(it.bag, it.slot, 0)
      if now and now.link == it.link and not now.locked then
        use(it.bag, it.slot)
        sold = sold + 1
      end
    end
    C_Timer.After(0.2, function() if not pcall(step) then self.selling = false end end)
  end
  if not pcall(step) then self.selling = false end
end

--------------------------------------------------------------------------
-- Repair
--------------------------------------------------------------------------

function M:Repair()
  local mode = self.db.repair
  if not mode or mode == "off" or not RepairAllItems or not GetRepairAllCost then return end
  if CanMerchantRepair and not CanMerchantRepair() then return end
  local cost, can = GetRepairAllCost()
  cost = Plain(cost)
  if not cost or cost <= 0 or not can then return end
  if mode == "guild" and CanGuildBankRepair and CanGuildBankRepair() then
    local limit = GetGuildBankWithdrawMoney and Plain(GetGuildBankWithdrawMoney())
    if limit and (limit < 0 or limit >= cost) then
      RepairAllItems(true)
      ns:Print("Repaired for " .. Inventory.FormatMoney(cost, true) .. " (guild bank).")
      return
    end
  end
  if (Plain(GetMoney()) or 0) < cost then
    ns:Print("Not enough money to repair (" .. Inventory.FormatMoney(cost, true) .. ").")
    return
  end
  RepairAllItems()
  ns:Print("Repaired for " .. Inventory.FormatMoney(cost, true) .. ".")
end

--------------------------------------------------------------------------
-- "Ask" with Blizzard's bags: a button on top of the merchant window
--------------------------------------------------------------------------

local function shardsBags()
  local bags = ns:GetModule("Bags")
  return bags and bags.enabled
end

function M:UpdatePrompt()
  local total = 0
  if self.merchantOpen and self.db.sellJunk == "ask" and not self.selling and not shardsBags() then
    local _, t = self:JunkList()
    total = t
  end
  local mf = _G.MerchantFrame
  if total <= 0 or not mf then
    if self.prompt then self.prompt:Hide() end
    return
  end
  if not self.prompt then
    self.prompt = ns.Kit:Button(mf, "", "secondary", function() self:SellJunk() end)
    self.prompt:SetPoint("BOTTOMRIGHT", mf, "TOPRIGHT", 0, 6)
  end
  self.prompt:SetLabel("Sell junk · " .. Inventory.FormatMoney(total, true))
  self.prompt:Show()
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

function M:OnEvent(event)
  if event == "MERCHANT_SHOW" then
    self.merchantOpen = true
    ns:SafeCall("Vendor:repair", self.Repair, self)
    if self.db.sellJunk == "auto" then C_Timer.After(0.3, function() self:SellJunk() end) end
    self:UpdatePrompt()
  elseif event == "MERCHANT_CLOSED" then
    self.merchantOpen = false
    self:UpdatePrompt()
  elseif event == "BAG_UPDATE_DELAYED" and self.merchantOpen then
    self:UpdatePrompt()
  end
end

function M:OnEnable()
  for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "BAG_UPDATE_DELAYED" }) do
    self:RegisterEvent(e, "OnEvent")
  end
end

-- live: the button follows the junk setting and the keep list
function M:OnSettingChanged()
  self:UpdatePrompt()
  local bags = ns:GetModule("Bags")
  if bags and bags.enabled and bags.QueueRefresh and bags.bags then bags:QueueRefresh(0) end
end

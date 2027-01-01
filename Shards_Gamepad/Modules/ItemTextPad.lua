local ns = Shards -- the core's namespace (this file is part of a load-on-demand pack)
if not ns.Input:IsPad() or not ns.ItemTextSkin then return end

-- Books and letters with a gamepad (the base: ItemText.lua; docs/PAD_FLOW.md 14). Left / right
-- turn the page, up / down scroll it (so does the right stick, Blizzard's), B closes.
-- With a pad Blizzard shows other page buttons: those are the arrows in the title row. The keys
-- press them, so the page is turned by Blizzard's code and the window opens again untainted.

local B = ns.ItemTextSkin

local STEP, SPEED = 48, 480 -- a press scrolls this far; px a second, also while held

local prev, nxt

local function hasPrev() return (ItemTextGetPage() or 1) > 1 end
local function hasNext() return ItemTextHasNextPage() and true or false end

-- no cross with a pad: the pager goes to the edge
function B:Pager(f)
  prev, nxt = _G.GamepadItemTextPrevPageButton, _G.GamepadItemTextNextPageButton
  return prev, nxt, { "RIGHT", f, "TOPRIGHT", -8, -ns.Skin.TITLE_H / 2 }
end

-- an arrow that leads nowhere is faint; one page: none. Never hidden: the keys press them
local function paint(b, on, paged)
  if not b then return end
  local art = b:GetNormalTexture()
  if art then art:SetAlpha(0) end -- Blizzard colours it again with every page
  b:SetAlpha(not paged and 0 or on and 1 or 0.35)
  b:EnableMouse(on)
end

function B:PageShown()
  local back, on = hasPrev(), hasNext()
  paint(prev, back, back or on)
  paint(nxt, on, back or on)
  ns.Pad:Changed()
end

function B:Dressed(f)
  local scroll = _G.ItemTextScrollFrame
  local function range() return scroll:IsShown() and scroll:GetVerticalScrollRange() or 0 end

  -- up / down: glides while the key is held, a press goes one step
  local glide = CreateFrame("Frame", nil, f)
  glide:Hide()
  glide:SetScript("OnHide", glide.Hide) -- not on again with the next book
  glide:SetScript("OnUpdate", function(g, elapsed)
    local move = SPEED * elapsed
    if not IsKeyDown(g.key) then
      move = math.min(move, g.left)
      if move <= 0 then g:Hide() return end
    end
    g.left = g.left - move
    local y = scroll:GetVerticalScroll() + move * g.dir
    scroll:SetVerticalScroll(math.max(0, math.min(range(), y)))
  end)
  local function start(dir)
    return function(key)
      glide.key, glide.dir, glide.left = key, dir, STEP
      glide:Show()
    end
  end
  local up, down = start(-1), start(1)

  local function turn(b, can)
    return { always = true, target = function() return b end, match = can }
  end

  ns.Pad:Attach(f, {
    drive = "blizzard",
    secure = { PADDLEFT = prev and turn(prev, hasPrev), PADDRIGHT = nxt and turn(nxt, hasNext) },
    keys = function()
      if range() < 1 then return {} end
      return { PADDUP = up, PADDDOWN = down }
    end,
    hints = function()
      local long = range() >= 1
      return {
        PAD1 = false, -- nothing to select
        PADDLEFT = hasPrev() and "Previous" or nil,
        PADDRIGHT = hasNext() and "Next" or nil,
        PADDUP = long and "" or nil,
        PADDDOWN = long and "Scroll" or nil,
      }
    end,
  })

  local track = scroll.ScrollBar and scroll.ScrollBar.Track
  ns.Pad:NoStickGlyph(track and track.Thumb)
end

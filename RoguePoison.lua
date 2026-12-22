-- Rogue Poison: when a weapon has no poison, a bar at the top of the screen names the
-- weapon and lists the poisons in your bags. Clicking one coats that weapon. It watches
-- the main and off hand, and, with WeaponSwap, the dagger or sword waiting in the bags.
-- Sharpening stones and weightstones in the bags get buttons too, on the weapons they fit.
-- They are temporary enchants like the poisons, so "poisoned" below means either one.
--
-- Addon code cannot use items, so each poison is a SecureActionButton: type "item" uses
-- the poison, then "target-slot" (16 main hand, 17 off hand), or "target-bag" plus
-- "target-slot" for a weapon in the bags, picks the weapon it goes on. That is the macro
-- "/use Instant Poison" followed by "/use 16". Not yet confirmed in game (0.1.1,
-- 2026-11-20): that the click applies the poison, on a held weapon or one in the bags,
-- and that the tooltip scan below finds the poison on a weapon in the bags.
-- Secure buttons cannot be moved, shown or hidden in combat, so the bar is laid out only
-- out of combat and a state driver hides it while you fight.
--
-- In mini mode (on by default), once every weapon has a poison the panel turns small, with no
-- texts, sits where you dragged it and lists every weapon, so a poison can be swapped any
-- time. When a weapon loses its poison it goes back to the full bar. Each
-- weapon icon there shows the poison's time left.

local GetItemInfoInstant = GetItemInfoInstant or C_Item.GetItemInfoInstant
local GetItemCount = GetItemCount or C_Item.GetItemCount
local GetItemInfo = GetItemInfo or C_Item.GetItemInfo
local Container = C_Container or _G

-- Rogue poisons in the Forever item data (python -m kb search poison --kind item and
-- kb item <id>, 2026-11-18): each is "Classes: Rogue" with "Use: Coats a weapon with
-- poison". The bar shows them in this order.
local POISONS = {
  6947, 6949, 6950, 8926, 8927, 8928, -- Instant Poison I-VI
  2892, 2893, 8984, 8985, 20844,      -- Deadly Poison I-V
  10918, 10920, 10921, 10922,         -- Wound Poison I-IV
  3775, 3776,                         -- Crippling Poison I-II
  5237, 6951, 9186,                   -- Mind-numbing Poison I-III
  226374, 234444,                     -- Occult Poison I-II
  217345, 217346, 217347,             -- Sebacious, Numbing, Atrophic Poison
}

-- Sharpening stones and weightstones, after the poisons: the level each requires (kb tooltip
-- item <id>) and the weapon subclasses it goes on (SpellEquippedItems of its spell, wago.tools,
-- build 1.60.1.71542, 2026-12-22). Left out: Consecrated (undead only) and Blackfathom
-- Sharpening Stone (one dungeon only).
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true } -- axes, polearm, swords, dagger
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true } -- maces, staff, fist weapon
local MELEE = {} -- both, and not a fishing pole
for _, set in ipairs({ SHARP, BLUNT }) do
  for subclass in pairs(set) do MELEE[subclass] = true end
end
local STONES = {
  { id = 2862, level = 1, fits = SHARP },   -- Rough Sharpening Stone
  { id = 287978, level = 1, fits = SHARP }, -- Rough Sharpening Stone, account bound
  { id = 2863, level = 5, fits = SHARP },   -- Coarse
  { id = 2871, level = 15, fits = SHARP },  -- Heavy
  { id = 7964, level = 25, fits = SHARP },  -- Solid
  { id = 12404, level = 35, fits = SHARP }, -- Dense
  { id = 3239, level = 1, fits = BLUNT },   -- Rough Weightstone
  { id = 3240, level = 5, fits = BLUNT },   -- Coarse
  { id = 3241, level = 15, fits = BLUNT },  -- Heavy
  { id = 7965, level = 25, fits = BLUNT },  -- Solid
  { id = 12643, level = 35, fits = BLUNT }, -- Dense
  { id = 18262, level = 50, fits = MELEE }, -- Elemental Sharpening Stone
  { id = 287980, level = 1, fits = MELEE }, -- Elemental Sharpening Stone, account bound
}
local MAX_ROWS = 4 -- main hand, off hand, WeaponSwap's dagger and sword
local ICON, BUTTON, GAP, PAD, ROW_GAP = 36, 32, 4, 10, 8
local GEAR_SIZE = 18
local MIN_BAR_PERCENT, MAX_BAR_PERCENT = 50, 150
local MIN_WARN_MINUTES, MAX_WARN_MINUTES, DEFAULT_WARN_MINUTES = 1, 15, 2
-- Instant Poison, the first one, requires level 20 (kb item 6947).
local POISON_LEVEL = 20
local MINI_SCALE = 0.7

local HANDS = {
  { slot = 16, label = "Main hand" },
  { slot = 17, label = "Off hand" },
}

-- Debug log: /rpoison debug toggles it. Lines go only to RoguePoisonDB.log (cleared at
-- each login or /reload), which the game writes to
-- WTF\...\SavedVariables\RoguePoison.lua on /reload or logout.
local LOG_MAX = 1000
local function log(fmt, ...)
  if not (RoguePoisonDB and RoguePoisonDB.debug) then return end
  local line = format("%s %.2f [%s] " .. fmt, date("%H:%M:%S"), GetTime(),
    InCombatLockdown() and "combat" or "nocombat", ...)
  RoguePoisonDB.log = RoguePoisonDB.log or {}
  tinsert(RoguePoisonDB.log, line)
  while #RoguePoisonDB.log > LOG_MAX do tremove(RoguePoisonDB.log, 1) end
end

local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Rogue Poison|r " .. msg)
end

local function playWarningSound()
  local sound = SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12867
  if PlaySound then pcall(PlaySound, sound, "Master") end
end

-- Which hands have a poison: { [16] = bool, [17] = bool }, or nil when the game does not
-- let the addon read it. Forever hides some values from addons ("secret values", as with
-- UnitPower), so the read and the test are both guarded.
local lastReadError
local function poisoned()
  local ok, hasMain, mainLeft, _, _, hasOff, offLeft = pcall(GetWeaponEnchantInfo)
  local err
  if not ok then
    err = "GetWeaponEnchantInfo failed: " .. tostring(hasMain)
  elseif issecretvalue and (issecretvalue(hasMain) or issecretvalue(hasOff)) then
    err = "GetWeaponEnchantInfo returned secret values"
  else
    local tested, state = pcall(function()
      return { [16] = hasMain and true or false, [17] = hasOff and true or false,
        -- Milliseconds left, only for the small panel's timer: left out when hidden.
        left = {
          [16] = hasMain and not (issecretvalue and issecretvalue(mainLeft)) and mainLeft or nil,
          [17] = hasOff and not (issecretvalue and issecretvalue(offLeft)) and offLeft or nil,
        } }
    end)
    if tested then
      lastReadError = nil
      return state
    end
    err = "testing GetWeaponEnchantInfo failed: " .. tostring(state)
  end
  if err ~= lastReadError then
    lastReadError = err
    log("%s", err)
  end
end

local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local function weaponIn(slot)
  local id = GetInventoryItemID("player", slot)
  if id and select(6, GetItemInfoInstant(id)) == WEAPON_CLASS then return id end
end

local function bagPoisons()
  local found = {}
  for _, id in ipairs(POISONS) do
    local n = GetItemCount(id)
    if n and n > 0 then tinsert(found, { id = id, count = n }) end
  end
  return found
end

local function stonesOn()
  return not RoguePoisonDB or RoguePoisonDB.stones ~= false -- on by default
end

-- What a weapon with neither is called: the addon does not tell a poison from a stone.
local function bareText()
  return stonesOn() and "no poison or stone" or "no poison"
end

-- The stones in the bags that the character's level can use.
local function bagStones()
  local found = {}
  if not stonesOn() then return found end
  local level = UnitLevel("player")
  for _, stone in ipairs(STONES) do
    local n = level >= stone.level and GetItemCount(stone.id)
    if n and n > 0 then tinsert(found, { id = stone.id, count = n, fits = stone.fits }) end
  end
  return found
end

-- The buttons of one weapon: every poison, then the stones that go on its type.
local function coatsFor(weapon, poisons, stones)
  local list = {}
  for _, p in ipairs(poisons) do tinsert(list, p) end
  local subclass = select(7, GetItemInfoInstant(weapon))
  for _, s in ipairs(stones) do
    if s.fits[subclass] then tinsert(list, s) end
  end
  return list
end

-- Weapons in the bags ----------------------------------------------------------------
-- GetWeaponEnchantInfo only covers what you hold. For a weapon in the bags, the poison
-- shows in its tooltip as a green line ending in the time left, e.g.
-- "Instant Poison II (29 min)", so a hidden tooltip is read line by line.

local scanner = CreateFrame("GameTooltip", "RoguePoisonScanner", nil, "GameTooltipTemplate")

-- The time in that line comes from the client's ITEM_ENCHANT_TIME_LEFT_* formats, which differ
-- by language (Forever GlobalStrings on wago.tools, build 1.60.1.71542): "%s (%d min)" in
-- English, "%1$s (%2$d Min.)" in German, "%s (%d мин.)" in Russian, "%s (%d분)" in Korean,
-- "%s（%d分钟）" in Chinese, and hours as "(%d |4hour:hours;)", one form per plural. So the
-- line is matched against the client's own formats, one pattern per plural form.
local TIME_UNITS = { { "MIN", "m" }, { "SEC", "s" }, { "HOURS", "h" }, { "DAYS", "d" } }

local function escape(text)
  return (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

local patterns -- built once: every tooltip line is matched against them, each second
local function timePatterns()
  if patterns then return patterns end
  local list = {}
  for _, u in ipairs(TIME_UNITS) do
    local fmt = _G["ITEM_ENCHANT_TIME_LEFT_" .. u[1]]
    local tail = type(fmt) == "string" and fmt:match("%%[%d%$]*s(.*)$") -- what follows the name
    local before, after
    if tail then before, after = tail:match("^(.-)%%[%d%$]*d(.*)$") end
    if before then
      local grammar = after:match("|4([^;]*);")
      local forms = {}
      if grammar then
        for form in grammar:gmatch("[^:]+") do tinsert(forms, form) end
      else
        forms[1] = ""
      end
      for _, form in ipairs(forms) do
        local suffix = grammar and after:gsub("|4[^;]*;", function() return form end) or after
        tinsert(list, { unit = u[2], pattern = escape(before) .. "(%d+)" .. escape(suffix) })
      end
    end
  end
  patterns = list
  return list
end

-- The number and unit letter of a poison's time left in a tooltip line, or nil.
local function timeLeft(text)
  for _, t in ipairs(timePatterns()) do
    local n = text:match(t.pattern)
    if n then return n, t.unit end
  end
  -- A client without those formats: the English text.
  local n, unit = text:match("%((%d+) (%a)%a*%)")
  if n then return n, strlower(unit) end
end

local function bagItemPoison(bag, slot)
  scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
  scanner:ClearLines()
  scanner:SetBagItem(bag, slot)
  for i = 2, scanner:NumLines() do
    local line = _G["RoguePoisonScannerTextLeft" .. i]
    local text = line and line:GetText()
    if text and timeLeft(text) then
      local r, g = line:GetTextColor()
      if g > 0.9 and r < 0.2 then return text end
    end
  end
end

local function findInBags(id)
  if not id then return end -- an empty bag slot also has a nil item id
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for i = 1, Container.GetContainerNumSlots(bag) do
      if Container.GetContainerItemID(bag, i) == id then return bag, i end
    end
  end
end

-- The dagger and sword saved in WeaponSwap (its per-character WeaponSwapDB), when one of
-- them sits in the bags. With two copies of the sword, the one in the off hand is
-- already watched as the off hand; the copy in the bags is the one found here.
local function swapWeapons()
  local found = {}
  local ws = WeaponSwapDB
  if type(ws) ~= "table" then return found end
  for _, role in ipairs({ "dagger", "sword" }) do
    local id = ws[role]
    local bag, slot = findInBags(id)
    if bag then
      local line = bagItemPoison(bag, slot)
      tinsert(found, {
        label = (role == "dagger" and "Dagger" or "Sword") .. " in bags",
        bag = bag, slot = slot, weapon = id, poisoned = line ~= nil, line = line,
      })
    end
  end
  return found
end

-- Frames ---------------------------------------------------------------------------
-- One tooltip-style panel. Each weapon without poison is a row: its icon with a pulsing
-- red glow, its name in item-quality colour and where it is under it, then the poisons.

local bar = CreateFrame("Frame", "RoguePoisonBar", UIParent)
bar:SetSize(1, 1)
bar:SetPoint("TOP", UIParent, "TOP", 0, -90)
RegisterStateDriver(bar, "visibility", "[combat] hide; show")

local panel = CreateFrame("Frame", nil, bar, BackdropTemplateMixin and "BackdropTemplate" or nil)
panel:SetPoint("TOP")
if panel.SetBackdrop then
  panel:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  panel:SetBackdropColor(0.05, 0.05, 0.05, 0.9)
  panel:SetBackdropBorderColor(0.6, 0.6, 0.6)
end
panel:Hide()

-- Save separate positions for the full bar and small panel. Only move them out of
-- combat: they hold secure buttons.
local isSmall = false
local moving = false
panel:SetMovable(true)
panel:SetClampedToScreen(true)
panel:RegisterForDrag("LeftButton")
local function positionLocked()
  return RoguePoisonDB and RoguePoisonDB[isSmall and "miniLocked" or "locked"]
end
local function dragStart()
  if InCombatLockdown() or positionLocked() then return end
  moving = true
  panel:StartMoving()
end
local function dragStop()
  if not moving or InCombatLockdown() then return end
  moving = false
  panel:StopMovingOrSizing()
  -- Keep the mini panel's existing coordinates. For the full bar, save in UIParent
  -- units so changing the scale keeps the top-left corner in place.
  local scale = isSmall and 1 or panel:GetScale()
  local pos = { x = panel:GetLeft() * scale, y = panel:GetTop() * scale }
  RoguePoisonDB[isSmall and "pos" or "barPos"] = pos
  log("%s moved to %.0f, %.0f", isSmall and "mini" or "bar", pos.x, pos.y)
end
panel:SetScript("OnDragStart", dragStart)
panel:SetScript("OnDragStop", dragStop)

local function placePanel(small)
  isSmall = small
  local db = RoguePoisonDB or {}
  local pos = db[small and "pos" or "barPos"]
  local scale = small and MINI_SCALE or db.barScale or 1
  panel:ClearAllPoints()
  panel:SetScale(scale)
  panel:EnableMouse(not positionLocked()) -- let clicks through the background when locked
  if pos then
    local offsetScale = small and 1 or scale
    panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x / offsetScale, pos.y / offsetScale)
  else
    panel:SetPoint("TOP")
  end
end

-- Icon cropped to drop the built-in edge, inside a 1 px black frame.
local function makeIcon(parent, layer, size)
  local icon = parent:CreateTexture(nil, layer)
  icon:SetSize(size, size)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local edge = parent:CreateTexture(nil, "BACKGROUND")
  edge:SetColorTexture(0, 0, 0, 1)
  edge:SetPoint("TOPLEFT", icon, -1, 1)
  edge:SetPoint("BOTTOMRIGHT", icon, 1, -1)
  return icon
end

local function makeButton(row)
  local b = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
  b:SetSize(BUTTON, BUTTON)
  -- Both, so the click goes off once whatever the "cast on key down" setting is.
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "item")
  b.icon = makeIcon(b, "ARTWORK", BUTTON)
  b.icon:SetPoint("CENTER")
  b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  b.count:SetPoint("BOTTOMRIGHT", -1, 2)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetItemByID(self.itemID)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:HookScript("OnClick", function(self, button, down)
    log("click item %s -> bag %s slot %s (%s, %s)", tostring(self.itemID),
      tostring(self:GetAttribute("target-bag")), tostring(self:GetAttribute("target-slot")),
      tostring(button), down and "down" or "up")
  end)
  b:Hide()
  return b
end

local rows = {}
for i = 1, MAX_ROWS do
  local row = CreateFrame("Frame", nil, panel)
  row:SetHeight(ICON)
  row.weapon = makeIcon(row, "ARTWORK", ICON)
  row.weapon:SetPoint("LEFT")
  -- Textures take no mouse, so a plain frame over the icon shows the weapon's tooltip.
  local hover = CreateFrame("Frame", nil, row)
  hover:SetAllPoints(row.weapon)
  hover:EnableMouse(true)
  -- Drag from a weapon icon in either layout without catching clicks on the full bar.
  hover:RegisterForDrag("LeftButton")
  hover:SetScript("OnDragStart", dragStart)
  hover:SetScript("OnDragStop", dragStop)
  hover:SetScript("OnEnter", function(self)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    if e.bag then
      GameTooltip:SetBagItem(e.bag, e.slot)
    else
      GameTooltip:SetInventoryItem("player", e.slot)
    end
    if isSmall then -- the texts that say where the weapon is are hidden
      GameTooltip:AddLine(e.label .. (e.poisoned and "" or ": " .. bareText()), 1, 0.35, 0.35)
    end
    GameTooltip:Show()
  end)
  hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local glow = row:CreateTexture(nil, "OVERLAY")
  glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  glow:SetBlendMode("ADD")
  glow:SetVertexColor(1, 0.15, 0.15)
  glow:SetSize(ICON * 1.8, ICON * 1.8)
  glow:SetPoint("CENTER", row.weapon)
  local pulse = glow:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local fade = pulse:CreateAnimation("Alpha")
  fade:SetFromAlpha(0.2)
  fade:SetToAlpha(1)
  fade:SetDuration(0.8)
  row:SetScript("OnShow", function() pulse:Play() end)
  row.glow = glow

  -- Small panel only: the poison's time left, over the bottom of the weapon icon.
  row.timer = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
  row.timer:SetPoint("BOTTOM", row.weapon, "BOTTOM", 0, 1)
  row.timer:Hide()

  row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.text:SetPoint("LEFT", row.weapon, "RIGHT", 8, 0)
  row.text:SetJustifyH("LEFT")
  row.text:SetSpacing(3)

  row.buttons = {} -- made by layout(), as many as the bags ever needed
  row:Hide()
  rows[i] = row
end

-- Layout ---------------------------------------------------------------------------

local testMode = false
local lastKey

-- Time left as a short text, "29m" or "45s": from milliseconds for a weapon in hand,
-- from the tooltip line ("Instant Poison II (29 min)") for one in the bags.
local function shortTime(ms)
  if type(ms) ~= "number" or ms <= 0 then return end
  local s = ms / 1000
  if s >= 3600 then return format("%dh", math.ceil(s / 3600)) end
  if s >= 60 then return format("%dm", math.ceil(s / 60)) end
  return format("%ds", math.ceil(s))
end

local function lineTime(line)
  if not line then return end
  local n, unit = timeLeft(line)
  if n then return n .. unit end
end

-- Every weapon to watch: { label, slot, bag (nil when equipped), weapon, poisoned, left }.
local function watched(state)
  local list = {}
  for _, hand in ipairs(HANDS) do
    local weapon = weaponIn(hand.slot)
    if weapon then
      tinsert(list, { label = hand.label, slot = hand.slot, weapon = weapon,
        poisoned = state[hand.slot], left = shortTime(state.left and state.left[hand.slot]) })
    end
  end
  for _, e in ipairs(swapWeapons()) do
    e.left = lineTime(e.line)
    tinsert(list, e)
  end
  return list
end

-- The small panel's timers change every second without a rebuild: only their text.
local function showTimers(show, small)
  for idx, row in ipairs(rows) do
    local left = small and show[idx] and show[idx].left
    if left then
      row.timer:SetText(left)
      row.timer:Show()
    else
      row.timer:Hide()
    end
  end
end

-- Expiring poison warning ----------------------------------------------------------
-- Runs on the 1s ticker even in combat: PlaySound and chat are not secure code.
-- Tracks an estimated expiry timestamp from the last readable GetWeaponEnchantInfo
-- so the warning still fires in combat if Forever ever hides enchant values there.
-- WeaponSwap's weapon waiting in the bags counts too, out of combat only: its time comes from
-- the tooltip, in whole minutes, and in a fight you cannot poison it anyway.

local warned = {}
local expiresAt = {}
local UNIT_MS = { s = 1000, m = 60000, h = 3600000, d = 86400000 }

-- Arms or fires the warning of one weapon. key: where it is (a hand's slot or "bag") and its id,
-- so a weapon swapped out and back in does not warn again.
local function checkTime(key, label, leftMs, thresholdMs, enabled, expiring)
  if leftMs > thresholdMs then
    warned[key] = nil
  elseif enabled and not warned[key] then
    warned[key] = true
    tinsert(expiring, label .. " (" .. (shortTime(leftMs) or "soon") .. ")")
  end
end

local function checkExpiring(state)
  if select(2, UnitClass("player")) ~= "ROGUE" then return end
  local db = RoguePoisonDB
  local enabled = db and db.warnSound == true
  local minutes = db and db.warnMinutes or DEFAULT_WARN_MINUTES
  local thresholdMs = minutes * 60000
  local now = GetTime()
  local expiring = {}

  for _, hand in ipairs(HANDS) do
    local slot = hand.slot
    local weapon = weaponIn(slot)
    local key = slot .. ":" .. tostring(weapon)
    if not weapon then
      expiresAt[slot] = nil
    else
      local leftMs
      if state then
        if not state[slot] then
          warned[key] = nil
          expiresAt[slot] = nil
        else
          local ms = state.left and state.left[slot]
          if type(ms) == "number" and ms > 0 then
            leftMs = ms
            expiresAt[slot] = { weapon = weapon, at = now + ms / 1000 }
          end
        end
      elseif expiresAt[slot] and expiresAt[slot].weapon == weapon then
        local rem = (expiresAt[slot].at - now) * 1000
        if rem > 0 then
          leftMs = rem
        else
          expiresAt[slot] = nil
          warned[key] = nil
        end
      end

      if leftMs then checkTime(key, hand.label, leftMs, thresholdMs, enabled, expiring) end
    end
  end

  if enabled and not InCombatLockdown() then
    for _, e in ipairs(swapWeapons()) do
      local key = "bag:" .. e.weapon
      local n, unit
      if e.line then n, unit = timeLeft(e.line) end
      if n and UNIT_MS[unit] then
        checkTime(key, e.label, tonumber(n) * UNIT_MS[unit], thresholdMs, enabled, expiring)
      else
        warned[key] = nil
      end
    end
  end

  if #expiring > 0 then
    playWarningSound()
    local text = table.concat(expiring, ", ")
    say((stonesOn() and "poison or stone" or "poison") .. " expiring soon: " .. text)
    log("warn expiring: %s (threshold %dm)", text, minutes)
  end
end

local function layout()
  local state = poisoned()
  checkExpiring(state)
  if moving or InCombatLockdown() then return end

  local poisons, stones = bagPoisons(), bagStones()
  local isRogue = select(2, UnitClass("player")) == "ROGUE"
  local mini = RoguePoisonDB and RoguePoisonDB.mini -- events can come before PLAYER_LOGIN
  local list = {}
  if state and isRogue then
    -- Before the first poison, only a weapon that a carried stone fits is worth a row.
    local usesPoison = #poisons > 0 or UnitLevel("player") >= POISON_LEVEL
    if usesPoison or #stones > 0 then
      for _, e in ipairs(watched(state)) do
        e.coats = coatsFor(e.weapon, poisons, stones)
        if usesPoison or #e.coats > 0 then tinsert(list, e) end
      end
    end
  end
  local bare = false
  for _, e in ipairs(list) do bare = bare or not e.poisoned end
  -- Mini mode shows the small panel only while every weapon has a poison.
  local small = (mini and #list > 0 and not bare) and true or false
  local show = {}
  for _, e in ipairs(list) do
    if testMode or small or not e.poisoned then tinsert(show, e) end
  end

  -- Skip the rebuild when nothing changed (the ticker calls this every second). The
  -- small panel lists poisoned weapons, so their poisoned state is part of the key.
  local parts = { small and "small" or "bar" } -- toggling the stones clears lastKey itself
  for _, e in ipairs(show) do
    tinsert(parts, (e.bag and (e.bag .. "/") or "") .. e.slot .. ":" .. e.weapon
      .. (e.poisoned and "p" or ""))
  end
  for _, p in ipairs(poisons) do tinsert(parts, p.id .. "x" .. p.count) end
  for _, s in ipairs(stones) do tinsert(parts, s.id .. "x" .. s.count) end
  local key = table.concat(parts, ",")
  if key == lastKey then
    showTimers(show, small)
    return
  end
  lastKey = key
  log("layout %s%s", key, #show > 0 and "" or " (hidden)")

  for _, row in ipairs(rows) do
    row:Hide()
    row.entry = nil
  end
  if #show == 0 then
    panel:Hide()
    return
  end
  placePanel(small)
  while #show > #rows do tremove(show) end

  -- Texts first: the widest one decides where the poison column starts, so the
  -- buttons of every row line up.
  local textWidth, n = 0, 0
  for idx, e in ipairs(show) do
    local row = rows[idx]
    row.entry = e
    n = math.max(n, #e.coats)
    local link, icon, quality
    if e.bag then
      link = Container.GetContainerItemLink(e.bag, e.slot)
      icon = select(5, GetItemInfoInstant(e.weapon))
      local info = C_Container and C_Container.GetContainerItemInfo(e.bag, e.slot)
      quality = info and info.quality
    else
      link = GetInventoryItemLink("player", e.slot)
      icon = GetInventoryItemTexture("player", e.slot) or select(5, GetItemInfoInstant(e.weapon))
      quality = GetInventoryItemQuality("player", e.slot)
    end
    row.weapon:SetTexture(icon)
    -- Name and status in one font string, two lines, like the first version that showed
    -- the name. With a separate font string for the name it stayed blank on Forever
    -- (screenshots 2026-11-19), so the colours are inline codes.
    local name = link and link:match("%[(.-)%]")
    if not name or name == "" then
      name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e.weapon))
        or GetItemInfo(e.weapon) or ""
    end
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    local hex = color and format("%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
      or "ffffff"
    row.text:SetFormattedText("|cff%s%s|r\n|cffff5959%s: %s%s|r", hex, name, e.label,
      bareText(), #e.coats > 0 and "" or ", none in your bags")
    log("%s link %s name %s", e.label, link and link:gsub("|", "||") or "nil", name)
    if e.bag then
      log("%s %d/%d tooltip poison line: %s", e.label, e.bag, e.slot, tostring(e.line))
    end
    if small then -- every weapon has a poison: no texts, no glow
      row.text:Hide()
      row.glow:Hide()
    else
      row.text:Show()
      row.glow:Show()
      textWidth = math.max(textWidth, row.text:GetStringWidth())
    end
  end

  -- Weapons one under the other: icon, texts (not in the small panel), then the poisons and
  -- stones. The row with the most buttons (n) sets the width.
  local textCol = small and 0 or (8 + textWidth)
  local buttonsX = ICON + textCol + (small and 8 or 16)
  local width = n > 0 and (buttonsX + n * BUTTON + (n - 1) * GAP) or (ICON + textCol)
  for idx, e in ipairs(show) do
    local row = rows[idx]
    for j = 1, math.max(#row.buttons, #e.coats) do
      local b, p = row.buttons[j], e.coats[j]
      if not b then
        b = makeButton(row)
        row.buttons[j] = b
      end
      if p then
        b.itemID = p.id
        b:SetAttribute("item", "item:" .. p.id)
        b:SetAttribute("target-bag", e.bag)
        b:SetAttribute("target-slot", e.slot)
        b.icon:SetTexture(select(5, GetItemInfoInstant(p.id)))
        b.count:SetText(p.count > 1 and p.count or "")
        b:ClearAllPoints()
        b:SetPoint("LEFT", row, "LEFT", buttonsX + (j - 1) * (BUTTON + GAP), 0)
        b:Show()
      else
        b:Hide()
      end
    end
    row:SetWidth(width)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, -PAD - (idx - 1) * (ICON + ROW_GAP))
    row:Show()
  end
  panel:SetSize(width + 2 * PAD + 4 + GEAR_SIZE + GAP, #show * ICON + (#show - 1) * ROW_GAP + 2 * PAD)
  panel:Show()
  showTimers(show, small)
end

-- Bar settings ---------------------------------------------------------------------

local function refreshBar()
  lastKey = nil
  layout()
end

local function validBarScale(percent)
  return percent and percent >= MIN_BAR_PERCENT and percent <= MAX_BAR_PERCENT
end

local function validWarnMinutes(minutes)
  return minutes and minutes >= MIN_WARN_MINUTES and minutes <= MAX_WARN_MINUTES
end

local function setBarScale(percent)
  RoguePoisonDB.barScale = percent / 100
  if moving then
    lastKey = nil
  elseif panel:IsShown() and not isSmall then
    placePanel(false)
  end
end

local function setWarnMinutes(minutes)
  RoguePoisonDB.warnMinutes = minutes
end

local function resetFullBar()
  RoguePoisonDB.barPos = nil
  RoguePoisonDB.barScale = nil
  refreshBar()
end

local settings = CreateFrame("Frame", "RoguePoisonSettings", UIParent, "BasicFrameTemplateWithInset")
settings:SetSize(236, 300)
settings:SetFrameStrata("DIALOG")
settings:SetMovable(true)
settings:SetClampedToScreen(true)
settings:EnableMouse(true)
settings:RegisterForDrag("LeftButton")
settings:SetScript("OnDragStart", settings.StartMoving)
settings:SetScript("OnDragStop", settings.StopMovingOrSizing)
settings:SetScript("OnHide", settings.StopMovingOrSizing)
settings:Hide()
tinsert(UISpecialFrames, "RoguePoisonSettings")
panel:SetScript("OnHide", function() settings:Hide() end)

local title = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", 0, -5)
title:SetText("Rogue Poison")

local function settingsCheck(text, y, onClick)
  local check = CreateFrame("CheckButton", nil, settings, "UICheckButtonTemplate")
  check:SetSize(24, 24)
  check:SetPoint("TOPLEFT", 12, y)
  check:SetScript("OnClick", function(self)
    if not InCombatLockdown() then onClick(self:GetChecked()) end
  end)
  local label = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", check, "RIGHT", 2, 0)
  label:SetText(text)
  return check
end

local function setPositionLock(key, checked)
  RoguePoisonDB[key] = not not checked
  panel:EnableMouse(not positionLocked())
end

local lockCheck = settingsCheck("Lock full bar", -30, function(checked)
  setPositionLock("locked", checked)
end)
local miniLockCheck = settingsCheck("Lock mini", -54, function(checked)
  setPositionLock("miniLocked", checked)
end)
local miniCheck = settingsCheck("Mini mode", -78, function(checked)
  RoguePoisonDB.mini = not not checked
  refreshBar()
end)
local stonesCheck = settingsCheck("Sharpening and weightstones", -102, function(checked)
  RoguePoisonDB.stones = not not checked
  refreshBar()
  -- Before the first poison the stones were all the bar had: it closes, and the gear with it.
  if not panel:IsShown() then
    say("stones off, so the bar has nothing to show; /rpoison stones turns them back on")
  end
end)

local slider = CreateFrame("Slider", nil, settings, "UISliderTemplate")
slider:SetSize(176, 16)
slider:SetPoint("TOP", 0, -156)
slider:SetMinMaxValues(MIN_BAR_PERCENT, MAX_BAR_PERCENT)
slider:SetValueStep(1)
slider:SetObeyStepOnDrag(true)
local scaleText = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
scaleText:SetPoint("BOTTOM", slider, "TOP", -22, 6)
scaleText:SetText("Full bar scale (%)")

local scaleInput = CreateFrame("EditBox", nil, settings, "InputBoxTemplate")
scaleInput:SetSize(42, 18)
scaleInput:SetPoint("LEFT", scaleText, "RIGHT", 8, 0)
scaleInput:SetAutoFocus(false)
scaleInput:SetNumeric(true)
scaleInput:SetMaxLetters(3)
slider:SetScript("OnValueChanged", function(_, value, userInput)
  local percent = math.floor(value + 0.5)
  scaleInput:SetText(tostring(percent))
  if userInput and not InCombatLockdown() then setBarScale(percent) end
end)

local warnCheck = settingsCheck("Expiring sound (exp.)", -184, function(checked)
  RoguePoisonDB.warnSound = not not checked
end)
warnCheck:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText("Expiring sound (experimental)")
  GameTooltip:AddLine("Plays an alert once per weapon when its " .. (stonesOn() and "poison or stone" or "poison")
    .. " drops to the timer, including in combat.", 1, 1, 1, true)
  GameTooltip:Show()
end)
warnCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
local testSoundBtn = CreateFrame("Button", nil, settings, "UIPanelButtonTemplate")
testSoundBtn:SetSize(44, 20)
testSoundBtn:SetPoint("TOPRIGHT", -12, -186)
testSoundBtn:SetText("Test")
testSoundBtn:SetScript("OnClick", playWarningSound)

local warnSlider = CreateFrame("Slider", nil, settings, "UISliderTemplate")
warnSlider:SetSize(176, 16)
warnSlider:SetPoint("TOP", 0, -238)
warnSlider:SetMinMaxValues(MIN_WARN_MINUTES, MAX_WARN_MINUTES)
warnSlider:SetValueStep(1)
warnSlider:SetObeyStepOnDrag(true)
local warnText = settings:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
warnText:SetPoint("BOTTOM", warnSlider, "TOP", -20, 6)
warnText:SetText("Warn at (min)")

local warnInput = CreateFrame("EditBox", nil, settings, "InputBoxTemplate")
warnInput:SetSize(36, 18)
warnInput:SetPoint("LEFT", warnText, "RIGHT", 8, 0)
warnInput:SetAutoFocus(false)
warnInput:SetNumeric(true)
warnInput:SetMaxLetters(2)
warnSlider:SetScript("OnValueChanged", function(_, value, userInput)
  local minutes = math.floor(value + 0.5)
  warnInput:SetText(tostring(minutes))
  if userInput then setWarnMinutes(minutes) end
end)

local function refreshSettings()
  lockCheck:SetChecked(RoguePoisonDB.locked == true)
  miniLockCheck:SetChecked(RoguePoisonDB.miniLocked == true)
  miniCheck:SetChecked(RoguePoisonDB.mini == true)
  stonesCheck:SetChecked(stonesOn())
  local percent = math.floor((RoguePoisonDB.barScale or 1) * 100 + 0.5)
  slider:SetValue(percent)
  scaleInput:SetText(tostring(percent))
  warnCheck:SetChecked(RoguePoisonDB.warnSound == true)
  local minutes = math.floor((RoguePoisonDB.warnMinutes or DEFAULT_WARN_MINUTES) + 0.5)
  warnSlider:SetValue(minutes)
  warnInput:SetText(tostring(minutes))
end

scaleInput:SetScript("OnEnterPressed", function(self)
  local percent = tonumber(self:GetText())
  if validBarScale(percent) and not InCombatLockdown() then setBarScale(percent) end
  self:ClearFocus()
  refreshSettings()
end)
scaleInput:SetScript("OnEscapePressed", function(self)
  self:ClearFocus()
  refreshSettings()
end)
warnInput:SetScript("OnEnterPressed", function(self)
  local minutes = tonumber(self:GetText())
  if validWarnMinutes(minutes) then setWarnMinutes(minutes) end
  self:ClearFocus()
  refreshSettings()
end)
warnInput:SetScript("OnEscapePressed", function(self)
  self:ClearFocus()
  refreshSettings()
end)

local reset = CreateFrame("Button", nil, settings, "UIPanelButtonTemplate")
reset:SetSize(116, 22)
reset:SetPoint("BOTTOM", 0, 12)
reset:SetText("Reset defaults")
reset:SetScript("OnClick", function()
  if InCombatLockdown() then return end
  RoguePoisonDB.locked = false
  RoguePoisonDB.miniLocked = false
  RoguePoisonDB.mini = true
  RoguePoisonDB.stones = true
  RoguePoisonDB.pos = nil
  RoguePoisonDB.warnSound = false
  RoguePoisonDB.warnMinutes = DEFAULT_WARN_MINUTES
  resetFullBar()
  settings:Hide()
end)

local gear = CreateFrame("Button", "RoguePoisonSettingsButton", panel)
gear:SetSize(GEAR_SIZE, GEAR_SIZE)
gear:SetPoint("TOPRIGHT", -7, -7)
gear:SetNormalTexture("Interface\\Icons\\INV_Misc_Gear_01")
gear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
gear:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText("Rogue Poison settings")
  GameTooltip:Show()
end)
gear:SetScript("OnLeave", function() GameTooltip:Hide() end)
gear:SetScript("OnClick", function()
  if InCombatLockdown() then return end
  if settings:IsShown() then
    settings:Hide()
    return
  end
  local scale = panel:GetScale()
  local right, bottom = panel:GetRight() * scale, panel:GetBottom() * scale
  -- Anchor to the screen so resizing the bar cannot move the slider during a drag.
  settings:ClearAllPoints()
  if bottom < settings:GetHeight() + 4 then
    settings:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", right, panel:GetTop() * scale + 4)
  else
    settings:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, bottom - 4)
  end
  refreshSettings()
  settings:Show()
end)

-- Events ---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    RoguePoisonDB = RoguePoisonDB or {}
    if RoguePoisonDB.mini == nil then RoguePoisonDB.mini = true end
    if RoguePoisonDB.warnSound == nil then RoguePoisonDB.warnSound = false end
    if not validWarnMinutes(RoguePoisonDB.warnMinutes) then
      RoguePoisonDB.warnMinutes = DEFAULT_WARN_MINUTES
    end
    -- The old position lock applied to both layouts.
    if RoguePoisonDB.miniLocked == nil then RoguePoisonDB.miniLocked = RoguePoisonDB.locked == true end
    RoguePoisonDB.log = {}
    log("login, interface %s, WeaponSwap %s", tostring(select(4, GetBuildInfo())),
      type(WeaponSwapDB) == "table" and "found" or "not found")
    -- A poison wearing off fires no event every client sends, so check each second too.
    C_Timer.NewTicker(1, layout)
  elseif event == "PLAYER_REGEN_ENABLED" and moving then
    -- Combat can hide the panel before it receives OnDragStop.
    moving = false
    panel:StopMovingOrSizing()
    lastKey = nil
  end
  layout()
end)

SLASH_ROGUEPOISON1 = "/rpoison"
SlashCmdList.ROGUEPOISON = function(msg)
  msg = strlower(strtrim(msg or ""))
  if msg == "debug" then
    RoguePoisonDB.debug = not RoguePoisonDB.debug
    say("debug log " .. (RoguePoisonDB.debug and "on (/reload saves it)" or "off"))
  elseif msg == "mini" then
    if InCombatLockdown() then
      say("leave combat first")
      return
    end
    RoguePoisonDB.mini = not RoguePoisonDB.mini
    refreshBar()
    if settings:IsShown() then refreshSettings() end
    say("mini mode " .. (RoguePoisonDB.mini
      and "on: with every weapon poisoned the bar turns small; drag it by its edge or a weapon icon"
      or "off"))
  elseif msg == "stones" then
    if InCombatLockdown() then
      say("leave combat first")
      return
    end
    RoguePoisonDB.stones = not stonesOn()
    refreshBar()
    if settings:IsShown() then refreshSettings() end
    say("sharpening stones and weightstones " .. (stonesOn() and "on" or "off"))
  elseif msg == "reset" or msg == "scale" or msg:match("^scale%s") then
    if InCombatLockdown() then
      say("leave combat first")
      return
    end
    if msg == "reset" then
      resetFullBar()
      say("full bar position and size reset")
    else
      local percent = tonumber(msg:match("^scale%s+(%d+)$"))
      if not validBarScale(percent) then
        say(format("use /rpoison scale %d to %d (100 is the default)", MIN_BAR_PERCENT, MAX_BAR_PERCENT))
        return
      end
      setBarScale(percent)
      say("full bar scale: " .. percent .. "%")
    end
    if settings:IsShown() then refreshSettings() end
  elseif msg == "sound" then
    playWarningSound()
    say("playing expiring warning sound")
  elseif msg == "warn" or msg:match("^warn%s") then
    local minutes = tonumber(msg:match("^warn%s+(%d+)$"))
    if msg == "warn" then
      RoguePoisonDB.warnSound = not RoguePoisonDB.warnSound
    elseif validWarnMinutes(minutes) then
      RoguePoisonDB.warnSound = true
      setWarnMinutes(minutes)
    else
      say(format("use /rpoison warn to toggle, or /rpoison warn %d to %d (minutes)",
        MIN_WARN_MINUTES, MAX_WARN_MINUTES))
      return
    end
    if settings:IsShown() then refreshSettings() end
    say(format("expiring warning %s (%d min)", RoguePoisonDB.warnSound and "on" or "off",
      RoguePoisonDB.warnMinutes or DEFAULT_WARN_MINUTES))
  elseif msg == "test" then
    testMode = not testMode
    lastKey = nil
    layout()
    say("test mode " .. (testMode and "on: the bar shows even on poisoned weapons" or "off"))
  else
    local state = poisoned()
    if not state then
      say("cannot read your weapon enchants: " .. tostring(lastReadError))
    else
      for _, hand in ipairs(HANDS) do
        if not weaponIn(hand.slot) then say(hand.label .. ": no weapon") end
      end
      for _, e in ipairs(watched(state)) do
        local coated = stonesOn() and "has a poison or stone" or "poisoned"
        say(format("%s: %s", e.label, e.line or (e.poisoned and coated or bareText())))
      end
    end
    say("Click the gear for the separate position locks, mini mode, scale, expiring sound and defaults. Drag the unlocked bar by its background or a weapon icon.")
    say("/rpoison scale 75 resizes the full bar; /rpoison reset restores its position and size.")
    say("/rpoison warn [min] toggles or sets the experimental expiring warning; /rpoison sound tests the sound.")
    say("/rpoison stones: show or hide the sharpening stones and weightstones in your bags.")
    say("/rpoison mini: small movable panel once every weapon is poisoned; /rpoison test shows the bar on poisoned weapons too; /rpoison debug logs to SavedVariables.")
  end
end

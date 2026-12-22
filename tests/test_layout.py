# /// script
# requires-python = ">=3.10"
# dependencies = ["lupa"]
# ///
"""Loads RoguePoison.lua against a stubbed WoW API and checks which weapons the bar shows
and what each poison button targets. Run: uv run tests/test_layout.py [-v]

It checks what the addon does, not what the game does with it: whether a secure button
with target-bag applies the poison still needs a test in game.
"""
import pathlib
import sys

try:
    from lupa import lua51 as L
except ImportError:
    import lupa as L

ADDON = pathlib.Path(__file__).resolve().parent.parent / "RoguePoison.lua"
VERBOSE = "-v" in sys.argv
DAGGER, SWORD, SWORD2, MACE, FIST = 100, 200, 201, 300, 301
INSTANT, DEADLY = 6947, 2892

STUBS = r"""
format, tinsert, tremove, strlower = string.format, table.insert, table.remove, string.lower
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
date = os.date
function GetTime() return state.now or 0 end
function GetBuildInfo() return "1.60.1", "0", "", 16001 end
NUM_BAG_SLOTS = 4
state = { bags = {}, inv = {}, counts = {}, tooltips = {}, combat = false, now = 0,
  class = "ROGUE", level = 30, mh = false, oh = false, mhLeft = 0, ohLeft = 0, enchantError = nil }
chat = {}
sounds = {}
SOUNDKIT = { ALARM_CLOCK_WARNING_3 = 12867 }
function PlaySound(id, channel) tinsert(sounds, { id = id, channel = channel }) end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) tinsert(chat, m) end }
function InCombatLockdown() return state.combat end
function UnitClass() return "Rogue", state.class end
function UnitLevel() return state.level end
function GetWeaponEnchantInfo()
  if state.enchantError then error(state.enchantError) end
  return state.mh, state.mhLeft, 0, 0, state.oh, state.ohLeft
end
-- Item id -> weapon subclass; 1000 + n is a weapon of subclass n.
WEAPONS = { [100] = 15, [200] = 7, [201] = 7, [300] = 4, [301] = 13 }
for n = 0, 20 do WEAPONS[1000 + n] = n end
function GetItemInfoInstant(id) return id, nil, nil, nil, "icon" .. id, WEAPONS[id] and 2 or 0, WEAPONS[id] or 0 end
function GetItemCount(id) return state.counts[id] or 0 end
function GetItemInfo(id) return "item" .. id end
local function link(id) return id and ("|cffffffff|Hitem:" .. id .. "|h[item" .. id .. "]|h|r") end
function GetInventoryItemID(_, slot) return state.inv[slot] end
function GetInventoryItemLink(_, slot) return link(state.inv[slot]) end
function GetInventoryItemTexture(_, slot) return state.inv[slot] and "icon" .. state.inv[slot] end
function GetInventoryItemQuality() return 2 end
C_Container = {
  GetContainerNumSlots = function() return 16 end,
  GetContainerItemID = function(bag, i) return state.bags[bag .. " " .. i] end,
  GetContainerItemLink = function(bag, i) return link(state.bags[bag .. " " .. i]) end,
  GetContainerItemInfo = function() return { quality = 2 } end,
}
ITEM_ENCHANT_TIME_LEFT_MIN = "%s (%d min)"
ITEM_ENCHANT_TIME_LEFT_SEC = "%s (%d sec)"
ITEM_ENCHANT_TIME_LEFT_HOURS = "%s (%d |4hour:hours;)"
ITEM_ENCHANT_TIME_LEFT_DAYS = "%s (%d |4day:days;)"
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.1, g = 1, b = 0.1 } }
C_Timer = { NewTicker = function() end }
function RegisterStateDriver() end
SlashCmdList = {}
UISpecialFrames = {}

-- Frames record layout, visibility, attributes and scripts; other methods are no-ops.
frames = {}
local M = {}
local function noop() end
local meta = { __index = function(_, k) return M[k] or noop end }
local function newFrame(parent, template)
  local f = setmetatable({ attr = {}, scripts = {}, shown = true, parent = parent, template = template }, meta)
  tinsert(frames, f)
  return f
end
function M:Show() self.shown = true end
function M:Hide()
  local wasShown = self.shown
  self.shown = false
  if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function M:IsShown() return self.shown end
function M:SetAttribute(k, v) self.attr[k] = v end
function M:GetAttribute(k) return self.attr[k] end
function M:SetScript(what, fn) self.scripts[what] = fn end
function M:EnableMouse(enabled) self.mouseEnabled = enabled end
function M:RegisterForDrag(button) self.dragButton = button end
function M:SetPoint(...) self.point = { ... } end
function M:SetScale(scale) self.scale = scale end
function M:GetScale() return self.scale end
function M:GetLeft() return self.left end
function M:GetTop() return self.top end
function M:GetRight() return self.right end
function M:GetBottom() return self.bottom end
function M:SetSize(width, height) self.width, self.height = width, height end
function M:GetHeight() return self.height end
function M:SetChecked(value) self.checked = value end
function M:GetChecked() return self.checked end
function M:ClearFocus() self.focused = false end
function M:SetValue(value)
  self.value = value
  if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, value, false) end
end
function M:StartMoving() assert(not state.combat); self.moving = true end
function M:StopMovingOrSizing()
  assert(self == RoguePoisonSettings or not state.combat)
  self.moving = false
end
function M:CreateTexture() return newFrame(self) end
function M:CreateFontString() return newFrame(self) end
function M:CreateAnimationGroup() return newFrame(self) end
function M:CreateAnimation() return newFrame(self) end
function M:GetStringWidth() return 80 end
function M:SetText(t) self.text = t end
function M:SetFormattedText(fmt, ...) self.text = format(fmt, ...) end
function M:GetText() return self.text end
function M:GetTextColor() return self.r, self.g, self.b end
function M:ClearLines() self.lines = 1 end
function M:NumLines() return self.lines or 1 end
-- The scanner tooltip: line 1 is the item name, then the lines in state.tooltips.
function M:SetBagItem(bag, slot)
  local lines = state.tooltips[bag .. " " .. slot] or {}
  self.lines = 1 + #lines
  for i, l in ipairs(lines) do
    local fs = newFrame(self)
    fs.text, fs.r, fs.g, fs.b = l[1], l[2], l[3], l[4]
    _G["RoguePoisonScannerTextLeft" .. (i + 1)] = fs
  end
end
UIParent, WorldFrame = newFrame(), newFrame()
function CreateFrame(kind, name, parent, template)
  local f = newFrame(parent, template)
  f.kind = kind
  if name then _G[name] = f end
  return f
end

-- Shown, and every parent up the chain shown too.
function visible(f)
  while f do
    if not rawget(f, "shown") then return false end
    f = rawget(f, "parent")
  end
  return true
end

-- The panel is the bar's only child frame.
function poisonPanel()
  for _, f in ipairs(frames) do
    if rawget(f, "parent") == RoguePoisonBar then return f end
  end
end
function panelShown() return visible(poisonPanel()) end

function startDrag(f)
  if visible(f) and f.mouseEnabled and f.dragButton == "LeftButton" and f.scripts.OnDragStart then
    f.scripts.OnDragStart(f)
    return rawget(f, "moving") == true
  end
  return false
end

function settingsWidgets()
  local out = {}
  for _, f in ipairs(frames) do
    if rawget(f, "parent") == RoguePoisonSettings then
      if f.kind == "CheckButton" then tinsert(out, f) end
      if f.kind == "Slider" then
        if not out.slider then out.slider = f else out.warnSlider = f end
      end
      if f.kind == "EditBox" then
        if not out.scaleInput then out.scaleInput = f else out.warnInput = f end
      end
      if f.text == "Test" then out.testSound = f end
      if f.text == "Reset defaults" then out.reset = f end
    end
  end
  return out
end

-- Visible poison buttons: "bag/slot:item" (bag "-" for an equipped weapon).
function visibleButtons()
  local out = {}
  for _, f in ipairs(frames) do
    if rawget(f, "template") == "SecureActionButtonTemplate" and visible(f) then
      tinsert(out, (f.attr["target-bag"] or "-") .. "/" .. f.attr["target-slot"] .. ":" .. f.attr.item)
    end
  end
  table.sort(out)
  return table.concat(out, " ")
end
-- Item ids of the visible buttons on one equipment slot, left to right as placed.
function buttonOrder(slot)
  local found = {}
  for _, f in ipairs(frames) do
    if rawget(f, "template") == "SecureActionButtonTemplate" and visible(f)
      and not f.attr["target-bag"] and f.attr["target-slot"] == slot then
      tinsert(found, f)
    end
  end
  table.sort(found, function(a, b) return a.point[4] < b.point[4] end)
  local out = {}
  for i, f in ipairs(found) do out[i] = f.itemID end
  return table.concat(out, " ")
end
-- Timer texts shown over the weapon icons, top row first.
function timerTexts()
  local out = {}
  for _, f in ipairs(frames) do
    local timer = rawget(f, "timer")
    if timer and visible(timer) then tinsert(out, timer.text) end
  end
  return table.concat(out, " ")
end

-- Weapon rows shown with their red glow.
function glowCount()
  local n = 0
  for _, f in ipairs(frames) do
    local glow = rawget(f, "glow")
    if glow and visible(glow) then n = n + 1 end
  end
  return n
end
function visibleTexts()
  local out = {}
  for _, f in ipairs(frames) do
    local text = rawget(f, "text")
    if type(text) == "string" and visible(f) and text:find("no poison") then
      tinsert(out, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / ")))
    end
  end
  return out
end
"""

lua = L.LuaRuntime(unpack_returned_tuples=True)
lua.execute(STUBS)
g = lua.globals()
g.RoguePoisonDB = lua.table_from({"debug": True})
lua.execute(ADDON.read_text(encoding="utf-8"))
handler = next(f.scripts["OnEvent"] for f in g.frames.values() if f.scripts["OnEvent"])
handler(None, "PLAYER_LOGIN")

GREEN, WHITE = (0.1, 1.0, 0.1), (1.0, 1.0, 1.0)


def setup(inv=None, bags=None, counts=None, tooltips=None, mh=False, oh=False, ws=None,
          cls="ROGUE", level=30, combat=False, enchant_error=None, mh_left=0, oh_left=0, now=None):
    st = g.state
    st.inv = lua.table_from(inv or {})
    st.bags = lua.table_from(bags or {})
    st.counts = lua.table_from(counts or {})
    st.tooltips = lua.table_from({k: lua.table_from([lua.table_from(l) for l in v])
                                  for k, v in (tooltips or {}).items()})
    st.mh, st.oh, st["class"], st.level, st.combat = mh, oh, cls, level, combat
    st.enchantError = enchant_error
    st.mhLeft, st.ohLeft = mh_left, oh_left
    if now is not None:
        st.now = now
    g.WeaponSwapDB = lua.table_from(ws) if ws else None
    handler(None, "BAG_UPDATE_DELAYED")


def bar():
    return g.panelShown(), g.visibleButtons(), list(g.visibleTexts().values())


def check(title, expect_shown, expect_buttons="", expect_texts=None):
    shown, buttons, texts = bar()
    if VERBOSE:
        print("=" * 8, title, "\n  shown:", shown, "\n  buttons:", buttons, "\n  texts:", texts)
    assert shown == expect_shown, (title, shown)
    assert buttons == expect_buttons, (title, buttons)
    if expect_texts is not None:
        assert texts == expect_texts, (title, texts)


POISONS = {INSTANT: 5, DEADLY: 1}
WS = {"dagger": DAGGER, "sword": SWORD}

setup(inv={16: SWORD}, counts=POISONS, mh=True)
check("mini enabled by default for an existing character with no preference", True,
      "-/16:item:2892 -/16:item:6947", [])
g.SlashCmdList.ROGUEPOISON("mini")
handler(None, "PLAYER_LOGIN")
check("explicitly disabling mini is preserved on login", False)

setup(inv={16: SWORD, 17: SWORD2}, bags={"0 7": DAGGER}, counts=POISONS, oh=True, ws=WS)
check("main hand bare, off hand poisoned, WeaponSwap dagger bare in the bags", True,
      "-/16:item:2892 -/16:item:6947 0/7:item:2892 0/7:item:6947",
      ["item200 / Main hand: no poison or stone", "item100 / Dagger in bags: no poison or stone"])

setup(inv={16: SWORD, 17: SWORD2}, bags={"0 7": DAGGER}, counts=POISONS, mh=True, oh=True, ws=WS,
      tooltips={"0 7": [("Binds when picked up", *WHITE), ("Instant Poison II (29 min)", *GREEN)]})
check("everything poisoned, bag dagger by its green tooltip line", False)

setup(inv={16: SWORD, 17: SWORD2}, bags={"0 7": DAGGER}, counts=POISONS, mh=True, oh=True, ws=WS,
      tooltips={"0 7": [("Durability 40 / 40 (100 min)", *WHITE)]})
check("a white line with a time in brackets is not a poison", True,
      "0/7:item:2892 0/7:item:6947", ["item100 / Dagger in bags: no poison or stone"])

setup(inv={16: SWORD, 17: DAGGER}, counts=POISONS, ws=WS)
check("WeaponSwap hand-swap setup: sword and dagger equipped, nothing in the bags", True,
      "-/16:item:2892 -/16:item:6947 -/17:item:2892 -/17:item:6947")

setup(inv={16: SWORD}, counts=POISONS, cls="WARRIOR")
check("not a rogue", False)

setup(inv={16: SWORD}, level=10)
check("level 10 and no poisons", False)

setup(inv={16: SWORD}, level=20)
check("level 20 and no poisons: the bar says so, no buttons", True, "",
      ["item200 / Main hand: no poison or stone, none in your bags"])

setup(inv={16: SWORD}, counts=POISONS)
check("before combat", True, "-/16:item:2892 -/16:item:6947")
setup(inv={16: SWORD}, counts=POISONS, mh=True, combat=True)
check("in combat the layout is frozen (secure buttons)", True, "-/16:item:2892 -/16:item:6947")
setup(inv={16: SWORD}, counts=POISONS, mh=True)
check("after combat it catches up", False)

setup(inv={16: SWORD}, counts=POISONS, enchant_error="attempt to compare a secret number value")
check("GetWeaponEnchantInfo errors: no bar", False)
g.chat = lua.table()
g.SlashCmdList.ROGUEPOISON("")
assert "cannot read your weapon enchants" in g.chat[1], g.chat[1]

# Mini mode: every weapon poisoned -> small panel listing them all; one bare -> full bar.
g.chat = lua.table()
g.SlashCmdList.ROGUEPOISON("mini")
assert g.RoguePoisonDB.mini is True and "mini mode on" in g.chat[1], g.chat[1]
setup(inv={16: SWORD, 17: SWORD2}, bags={"0 7": DAGGER}, counts=POISONS, mh=True, oh=True, ws=WS,
      tooltips={"0 7": [("Instant Poison II (29 min)", *GREEN)]})
check("mini: everything poisoned, still listed to swap", True,
      "-/16:item:2892 -/16:item:6947 -/17:item:2892 -/17:item:6947 0/7:item:2892 0/7:item:6947", [])
assert g.glowCount() == 0, g.glowCount()
assert g.timerTexts() == "29m", g.timerTexts()  # no expiration in hand (0 ms), bag line "29 min"

# The bag line in other client languages: the client's own formats (Forever GlobalStrings,
# build 1.60.1.71542). The old "(%d+ %a+)" pattern missed German, Russian, Korean and Chinese.
ENGLISH = {k: g["ITEM_ENCHANT_TIME_LEFT_" + k] for k in ("MIN", "SEC", "HOURS", "DAYS")}
LOCALIZED = [
    ({"MIN": "%1$s (%2$d Min.)", "SEC": "%1$s (%2$d Sek.)", "HOURS": "%s (%d |4Stunde:Stunden;)", "DAYS": "%s (%d |4Tag:Tage;)"},
     [("Sofort wirkendes Gift II (29 Min.)", "29m"), ("Sofort wirkendes Gift II (2 Stunden)", "2h"), ("Gift (1 Stunde)", "1h")]),
    ({"MIN": "%s (%d мин.)", "SEC": "%s (%d сек.)", "HOURS": "%s (%d |4час:часа:часов;)", "DAYS": "%s (%d |4день:дня:дней;)"},
     [("Быстродействующий яд II (29 мин.)", "29m"), ("Яд (45 сек.)", "45s"), ("Яд (5 часов)", "5h")]),
    ({"MIN": "%s (%d분)", "SEC": "%s (%d초)", "HOURS": "%s (%d시간)", "DAYS": "%s (%d일)"},
     [("순간 효과 독 II (29분)", "29m")]),
    ({"MIN": "%s（%d分钟）", "SEC": "%s（%d秒）", "HOURS": "%s（%d小时）", "DAYS": "%s（%d天）"},
     [("速效毒药 II（29分钟）", "29m"), ("速效毒药 II（1小时）", "1h")]),
    (ENGLISH, [("Instant Poison II (1 hour)", "1h"), ("Instant Poison II (2 hours)", "2h"), ("Instant Poison (45 sec)", "45s")]),
]
def load():
    """Runs RoguePoison.lua as a fresh login: a client has one language per session."""
    global handler
    g.frames, g.RoguePoisonDB = lua.table(), lua.table_from({"debug": True, "mini": True})
    lua.execute(ADDON.read_text(encoding="utf-8"))
    handler = next(f.scripts["OnEvent"] for f in g.frames.values() if f.scripts["OnEvent"])
    handler(None, "PLAYER_LOGIN")


for formats, lines in LOCALIZED:
    for key, value in formats.items():
        g["ITEM_ENCHANT_TIME_LEFT_" + key] = value
    load()
    for text, expected in lines:
        setup(inv={16: SWORD, 17: SWORD2}, bags={"0 7": DAGGER}, counts=POISONS, mh=True, oh=True, ws=WS,
              tooltips={"0 7": [(text, *GREEN)]})
        check(f"mini: bag dagger poisoned, {text}", True,
              "-/16:item:2892 -/16:item:6947 -/17:item:2892 -/17:item:6947 0/7:item:2892 0/7:item:6947", [])
        assert g.timerTexts() == expected, (text, g.timerTexts())
for key, value in ENGLISH.items():
    g["ITEM_ENCHANT_TIME_LEFT_" + key] = value
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=1741000, oh_left=45000)
check("mini: timers in hand from GetWeaponEnchantInfo", True,
      "-/16:item:2892 -/16:item:6947 -/17:item:2892 -/17:item:6947", [])
assert g.timerTexts() == "30m 45s", g.timerTexts()
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=1681000, oh_left=44000)
assert g.timerTexts() == "29m 44s", "timers tick without a rebuild: " + g.timerTexts()
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, oh=True)
check("mini: main hand bare, back to the full bar with only that weapon", True,
      "-/16:item:2892 -/16:item:6947", ["item200 / Main hand: no poison or stone"])
assert g.timerTexts() == "", "no timers on the full bar: " + g.timerTexts()
assert g.glowCount() == 1, g.glowCount()
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True)
check("mini: poisoned again, small panel again", True,
      "-/16:item:2892 -/16:item:6947 -/17:item:2892 -/17:item:6947", [])
assert g.glowCount() == 0, g.glowCount()
setup(inv={16: SWORD}, counts=POISONS, mh=True, cls="WARRIOR")
check("mini: not a rogue", False)
g.SlashCmdList.ROGUEPOISON("mini")
setup(inv={16: SWORD}, counts=POISONS, mh=True)
check("mini off: poisoned weapon, no bar again", False)
setup(inv={16: SWORD}, counts=POISONS)
check("mini off: texts and glow back", True, "-/16:item:2892 -/16:item:6947",
      ["item200 / Main hand: no poison or stone"])
assert g.glowCount() == 1, g.glowCount()

# The full bar can move and scale independently of a previously saved mini position.
panel = g.poisonPanel()
icon = next(frame for frame in g.frames.values()
            if frame.scripts["OnDragStart"] and frame.scripts["OnEnter"])
command = g.SlashCmdList.ROGUEPOISON
g.RoguePoisonDB.pos = lua.table_from({"x": 40, "y": 80})
assert panel.point[1] == "TOP" and panel.scale == 1
command("scale 75")
assert panel.scale == 0.75 and g.RoguePoisonDB.barScale == 0.75
assert g.startDrag(panel), "the full bar background must start a drag"
panel.left, panel.top = 200, 400
panel.scripts.OnDragStop(panel)
assert panel.moving is False
assert (g.RoguePoisonDB.barPos.x, g.RoguePoisonDB.barPos.y) == (150, 300)
command("scale 100")
assert panel.point[1] == "TOPLEFT" and (panel.point[4], panel.point[5]) == (150, 300)
command("scale 49")
assert panel.scale == 1

command("mini")
setup(inv={16: SWORD}, counts=POISONS, mh=True)
assert panel.scale == 0.7 and (panel.point[4], panel.point[5]) == (40, 80)
setup(inv={16: SWORD}, counts=POISONS)
assert panel.scale == 1 and (panel.point[4], panel.point[5]) == (150, 300)
icon.scripts.OnDragStart()
g.state.combat = True
icon.scripts.OnDragStop()
command("reset")
assert panel.moving is True and g.RoguePoisonDB.barPos.x == 150
g.state.combat = False
handler(None, "PLAYER_REGEN_ENABLED")
assert panel.moving is False and panel.point[4] == 150
command("reset")
assert panel.point[1] == "TOP" and panel.scale == 1
assert g.RoguePoisonDB.barPos is None and g.RoguePoisonDB.barScale is None
assert (g.RoguePoisonDB.pos.x, g.RoguePoisonDB.pos.y) == (40, 80)

# Gear settings are applied to the live bar and reset all appearance preferences.
settings = g.RoguePoisonSettings
gear = g.RoguePoisonSettingsButton
widgets = g.settingsWidgets()
lock, mini_lock, mini = widgets[1], widgets[2], widgets[3]
slider, scale_input, reset = widgets.slider, widgets.scaleInput, widgets.reset
panel.right, panel.bottom = 600, 324
gear.scripts.OnClick()
assert settings.shown and settings.point[1] == "TOPRIGHT"
assert g.startDrag(settings), "the settings window must start a drag"
settings.scripts.OnDragStop(settings)
assert settings.moving is False
assert lock.checked is False and mini_lock.checked is False and mini.checked is True
assert slider.value == 100 and scale_input.text == "100"
lock.checked = True
lock.scripts.OnClick(lock)
icon.scripts.OnDragStart()
assert panel.moving is False and g.RoguePoisonDB.locked is True
assert not g.startDrag(panel)
lock.checked = False
lock.scripts.OnClick(lock)
icon.scripts.OnDragStart()
assert panel.moving is True
icon.scripts.OnDragStop()

mini_lock.checked = True
mini_lock.scripts.OnClick(mini_lock)
assert g.startDrag(panel), "locking mini must leave the full bar movable"
panel.scripts.OnDragStop(panel)
setup(inv={16: SWORD}, counts=POISONS, mh=True)
assert panel.scale == 0.7 and not g.startDrag(panel)
icon.scripts.OnDragStart()
assert panel.moving is False

lock.checked = True
lock.scripts.OnClick(lock)
mini_lock.checked = False
mini_lock.scripts.OnClick(mini_lock)
assert g.startDrag(panel), "unlocking mini must work while the full bar is locked"
panel.scripts.OnDragStop(panel)
setup(inv={16: SWORD}, counts=POISONS)
assert not g.startDrag(panel)
lock.checked = False
lock.scripts.OnClick(lock)

slider.scripts.OnValueChanged(slider, 80, True)
assert panel.scale == 0.8 and g.RoguePoisonDB.barScale == 0.8
assert scale_input.text == "80"
assert settings.point[1] == "TOPRIGHT" and settings.point[4] == 600
command("scale 90")
assert slider.value == 90 and panel.scale == 0.9 and scale_input.text == "90"
scale_input.text = "75"
scale_input.scripts.OnEnterPressed(scale_input)
assert slider.value == 75 and panel.scale == 0.75
scale_input.text = "151"
scale_input.scripts.OnEnterPressed(scale_input)
assert slider.value == 75 and panel.scale == 0.75 and scale_input.text == "75"
scale_input.text = "60"
scale_input.scripts.OnEscapePressed(scale_input)
assert slider.value == 75 and panel.scale == 0.75 and scale_input.text == "75"
mini.checked = False
mini.scripts.OnClick(mini)
setup(inv={16: SWORD}, counts=POISONS, mh=True)
assert g.RoguePoisonDB.mini is False and not panel.shown and not settings.shown

setup(inv={16: SWORD}, counts=POISONS)
g.state.combat = True
gear.scripts.OnClick()
assert not settings.shown
g.state.combat = False
panel.bottom = 80
gear.scripts.OnClick()
assert settings.shown and settings.point[1] == "BOTTOMRIGHT"
lock.checked = True
lock.scripts.OnClick(lock)
mini_lock.checked = True
mini_lock.scripts.OnClick(mini_lock)
mini.checked = False
mini.scripts.OnClick(mini)
reset.scripts.OnClick()
assert not settings.shown and panel.point[1] == "TOP" and panel.scale == 1
assert all(g.RoguePoisonDB[key] is None for key in ("pos", "barPos", "barScale"))
assert g.RoguePoisonDB.locked is False and g.RoguePoisonDB.miniLocked is False
setup(inv={16: SWORD}, counts=POISONS, mh=True)
assert panel.shown and panel.scale == 0.7
g.RoguePoisonDB = lua.table_from({"locked": True, "debug": True})
handler(None, "PLAYER_LOGIN")
assert g.RoguePoisonDB.locked is True and g.RoguePoisonDB.miniLocked is True
assert g.RoguePoisonDB.debug is True
assert g.RoguePoisonDB.warnSound is False and g.RoguePoisonDB.warnMinutes == 2

# Expiring poison sound warning (experimental, off by default): fires once per weapon at or below threshold, including in combat.
g.sounds = lua.table()
g.chat = lua.table()
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=60000, oh_left=300000, now=50)
assert len(g.sounds) == 0, "off by default stays silent"
command("warn")
assert g.RoguePoisonDB.warnSound is True
g.chat = lua.table()
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=300000, oh_left=300000, now=100)
assert len(g.sounds) == 0, "no warning above threshold"

# Drops below 2 min in combat: warns once even though combat freezes the bar layout.
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=119000, oh_left=300000, combat=True, now=281)
assert len(g.sounds) == 1 and g.sounds[1].id == 12867 and g.sounds[1].channel == "Master"
assert "Main hand" in g.chat[1], g.chat[1]
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=118000, oh_left=300000, combat=True, now=282)
assert len(g.sounds) == 1, "does not spam on the next tick"

# Fallback in combat when GetWeaponEnchantInfo errors/hides values: uses cached expiry timestamp.
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True,
      enchant_error="secret value", combat=True, now=465)
assert len(g.sounds) == 2 and "Off hand" in g.chat[2], (len(g.sounds), g.chat[2])

# Re-poisoning above threshold re-arms the warning; both hands expiring together play once.
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=1800000, oh_left=1800000, now=500)
assert len(g.sounds) == 2
setup(inv={16: SWORD, 17: SWORD2}, counts=POISONS, mh=True, oh=True, mh_left=90000, oh_left=85000, now=2210)
assert len(g.sounds) == 3 and "Main hand" in g.chat[3] and "Off hand" in g.chat[3]

# WeaponSwap's dagger waiting in the bags warns too, once, out of combat only.
def bag_dagger(left, now, combat=False):
    setup(inv={16: SWORD}, bags={"0 7": DAGGER}, counts=POISONS, mh=True, mh_left=1800000, ws=WS, now=now,
          tooltips={"0 7": [(left, *GREEN)]} if left else {}, combat=combat)
    return len(g.sounds)


assert bag_dagger("Instant Poison II (3 min)", 2300) == 3
assert bag_dagger("Instant Poison II (2 min)", 2360, combat=True) == 3, "not in a fight"
assert bag_dagger("Instant Poison II (2 min)", 2361) == 4
assert "Dagger in bags (2m)" in g.chat[len(g.chat)], g.chat[len(g.chat)]
assert bag_dagger("Instant Poison II (45 sec)", 2420) == 4, "once per poison"
assert bag_dagger(None, 2470) == 4, "worn off: the bar shows it, no sound"
assert bag_dagger("Instant Poison II (1 min)", 2480) == 5, "a new poison re-arms it"
g.sounds = lua.table_from([1, 2, 3])
# A weapon swapped out and back in the main hand has warned already.
for held, left in ((DAGGER, 60000), (SWORD, 1800000), (DAGGER, 59000)):
    setup(inv={16: held}, counts=POISONS, mh=True, mh_left=left, now=2500)
assert len(g.sounds) == 4, len(g.sounds)
g.sounds = lua.table_from([1, 2, 3])

# Settings controls and slash commands for the expiring warning.
warn_check = widgets[5]
warn_slider, warn_input, test_sound = widgets.warnSlider, widgets.warnInput, widgets.testSound
gear.scripts.OnClick()
assert warn_check.checked is True and warn_slider.value == 2 and warn_input.text == "2"
test_sound.scripts.OnClick()
assert len(g.sounds) == 4
command("sound")
assert len(g.sounds) == 5
command("warn 5")
assert g.RoguePoisonDB.warnSound is True and g.RoguePoisonDB.warnMinutes == 5
assert warn_slider.value == 5 and warn_input.text == "5"
warn_input.text = "4"
warn_input.scripts.OnEnterPressed(warn_input)
assert g.RoguePoisonDB.warnMinutes == 4 and warn_slider.value == 4
warn_check.checked = False
warn_check.scripts.OnClick(warn_check)
assert g.RoguePoisonDB.warnSound is False
setup(inv={16: SWORD}, counts=POISONS, mh=True, mh_left=1800000, now=2300)
setup(inv={16: SWORD}, counts=POISONS, mh=True, mh_left=60000, now=4040)
assert len(g.sounds) == 5, "disabled warning stays silent"
reset.scripts.OnClick()
assert g.RoguePoisonDB.warnSound is False and g.RoguePoisonDB.warnMinutes == 2

# Sharpening stones and weightstones: after the poisons, only on the weapon types they fit.
load()
ROUGH, HEAVY, ELEMENTAL, WEIGHT = 2862, 2871, 18262, 3239
STONES = {ROUGH: 3, WEIGHT: 2}
command = g.SlashCmdList.ROGUEPOISON
setup(inv={16: SWORD, 17: MACE}, counts={INSTANT: 5, **STONES})
check("a sharpening stone on the sword, a weightstone on the mace", True,
      "-/16:item:2862 -/16:item:6947 -/17:item:3239 -/17:item:6947",
      ["item200 / Main hand: no poison or stone", "item300 / Off hand: no poison or stone"])
setup(inv={16: DAGGER, 17: FIST}, counts=STONES)
check("a dagger is sharp, a fist weapon is blunt", True, "-/16:item:2862 -/17:item:3239")
setup(inv={16: SWORD}, bags={"0 7": DAGGER}, counts={ROUGH: 1}, mh=True, ws=WS)
check("WeaponSwap's dagger in the bags takes a stone", True, "0/7:item:2862")
setup(inv={16: SWORD, 17: MACE}, counts={ELEMENTAL: 1}, level=50)
check("Elemental Sharpening Stone goes on any melee weapon", True, "-/16:item:18262 -/17:item:18262")
setup(inv={16: SWORD, 17: MACE}, counts={ROUGH: 1})
check("level 30, no poison, one stone: the mace row says there is nothing for it", True, "-/16:item:2862",
      ["item200 / Main hand: no poison or stone", "item300 / Off hand: no poison or stone, none in your bags"])
setup(inv={16: SWORD, 17: MACE}, counts={ROUGH: 1}, level=10)
check("level 10: only the weapon the stone fits", True, "-/16:item:2862",
      ["item200 / Main hand: no poison or stone"])
setup(inv={16: SWORD}, counts={HEAVY: 1}, level=10)
check("level 10: a stone that needs level 15 does not bring the bar up", False)
setup(inv={16: SWORD}, counts={ROUGH: 1}, level=10, mh=True, mh_left=1741000)
check("level 10, stone applied: the small panel with its timer", True, "-/16:item:2862", [])
assert g.timerTexts() == "30m", g.timerTexts()
setup(inv={16: SWORD}, counts=STONES, level=10, cls="WARRIOR")
check("stones do not show for another class", False)

# Every stone: the level it needs and the weapon subclasses in the client's mask for its spell
# (SpellEquippedItems, build 1.60.1.71542: 33219 sharp, 9264 blunt, 42483 any melee).
for stone, level, mask in (
        (2862, 1, 33219), (287978, 1, 33219), (2863, 5, 33219), (2871, 15, 33219), (7964, 25, 33219),
        (12404, 35, 33219), (3239, 1, 9264), (3240, 5, 9264), (3241, 15, 9264), (7965, 25, 9264),
        (12643, 35, 9264), (18262, 50, 42483), (287980, 1, 42483)):
    for subclass in range(21):
        setup(inv={16: 1000 + subclass}, counts={stone: 1}, level=level)
        expected = str(stone) if mask >> subclass & 1 else ""
        assert g.buttonOrder(16) == expected, (stone, subclass, g.buttonOrder(16))
    if level > 1:
        setup(inv={16: SWORD, 17: MACE}, counts={stone: 1}, level=level - 1)
        assert g.visibleButtons() == "", (stone, "below its level", g.visibleButtons())

# Poisons first, then the stones, with no limit on how many fit.
many = [6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844, 10918,
        2862, 2863, 2871, 7964, 12404, 18262]
setup(inv={16: MACE, 17: SWORD}, counts={i: 1 for i in many}, level=60)
assert g.buttonOrder(17) == " ".join(map(str, many)), g.buttonOrder(17)
assert g.buttonOrder(16) == " ".join(map(str, many[:12] + [18262])), g.buttonOrder(16)
setup(inv={16: SWORD, 17: MACE}, counts={i: 1 for i in many}, level=60)
wide = g.poisonPanel().width
setup(inv={16: MACE, 17: SWORD}, counts={i: 1 for i in many}, level=60)
assert g.poisonPanel().width == wide, "the row with the most buttons sets the width"

setup(inv={16: SWORD}, counts={INSTANT: 5, **STONES})
g.state.combat = True
command("stones")
assert g.RoguePoisonDB.stones is not False, "no change in combat"
g.state.combat = False
command("stones")
assert g.RoguePoisonDB.stones is False
check("stones off: poisons only, and the text says so", True, "-/16:item:6947", ["item200 / Main hand: no poison"])
setup(inv={16: SWORD}, counts=STONES, level=10)
check("stones off at level 10: no bar", False)
setup(inv={16: SWORD}, counts={INSTANT: 5, **STONES})
handler(None, "PLAYER_LOGIN")
assert g.RoguePoisonDB.stones is False, "the choice survives a login"
widgets, panel = g.settingsWidgets(), g.poisonPanel()
panel.right, panel.bottom, panel.top = 600, 324, 400
g.RoguePoisonSettingsButton.scripts.OnClick()
stones_check = widgets[4]
assert stones_check.checked is False
stones_check.checked = True
stones_check.scripts.OnClick(stones_check)
check("stones back on from the gear menu", True, "-/16:item:2862 -/16:item:6947")
command("stones")
assert stones_check.checked is False, "the slash command updates the open window"
command("stones")
setup(inv={16: SWORD}, counts=STONES, level=10)
g.chat = lua.table()
stones_check.checked = False
stones_check.scripts.OnClick(stones_check)
assert not panel.shown and "/rpoison stones" in g.chat[1], "the gear went away: say how to undo it"
setup(inv={16: SWORD}, counts={INSTANT: 5, **STONES})
widgets.reset.scripts.OnClick()
assert g.RoguePoisonDB.stones is True
check("Reset defaults turns the stones on", True, "-/16:item:2862 -/16:item:6947")

print("ALL OK")

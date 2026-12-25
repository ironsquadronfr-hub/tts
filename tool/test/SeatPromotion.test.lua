-- Tests for mod/src/includes/SeatPromotion.ttslua, run with standalone Lua:
--
--   npm run test:lua

-- Fake TTS ---------------------------------------------------------------

local players, waiting, said = {}, {}, {}

Player = {getPlayers = function() return players end}
Wait = {time = function(f) waiting[#waiting + 1] = f end}
function printToAll(text) said[#said + 1] = text end

local function runWaits()
  local now = waiting
  waiting = {}
  for _, f in ipairs(now) do f() end
end

-- promote() is a toggle, as in TTS.
local function join(name, color, host)
  local p = {steam_id = "id-" .. name, steam_name = name, color = color, host = host or false,
    promoted = false, toggles = 0}
  p.promote = function()
    p.promoted = not p.promoted
    p.toggles = p.toggles + 1
  end
  players[#players + 1] = p
  return p
end

local function sit(p, color)
  p.color = color
  onPlayerChangeColor(color)
  runWaits()
end

local function load()
  dofile("mod/src/includes/SeatPromotion.ttslua")
end

local function newTable()
  players, waiting, said = {}, {}, {}
  load()
  seatPromotionRestore(nil)
  runWaits()
  return join("Host", "White", true)
end

local function test(name, f)
  f()
  print("PASS " .. name)
end

-- Tests ------------------------------------------------------------------

test("on by default: Red and Blue are promoted, once, and it is said", function()
  newTable()
  assert(seatPromotionOn())
  local red, blue = join("R", "Grey"), join("B", "Grey")
  sit(red, "Red")
  sit(blue, "Blue")
  assert(red.promoted and blue.promoted)
  assert(red.toggles == 1 and blue.toggles == 1, "a second look must not toggle back")
  assert(#said == 2)
end)

test("other seats get nothing, the host is never touched", function()
  local host = newTable()
  local p = join("P", "Grey")
  sit(p, "Green")
  sit(host, "Red")
  assert(not p.promoted and host.toggles == 0)
end)

test("the rights go with the seat", function()
  newTable()
  local p = join("P", "Grey")
  sit(p, "Red")
  sit(p, "Blue")
  assert(p.promoted and p.toggles == 1, "from one seat to the other: kept")
  sit(p, "Grey")
  assert(not p.promoted)
end)

test("off: takes back what the mod gave, not what the host gave", function()
  newTable()
  local byMod, byHost = join("M", "Grey"), join("H", "Grey")
  byHost.promoted = true
  sit(byMod, "Red")
  sit(byHost, "Blue")
  toggleSeatPromotion()
  runWaits()
  assert(not seatPromotionOn() and not byMod.promoted and byHost.promoted and byHost.toggles == 0)
  local late = join("L", "Grey")
  sit(late, "Red")
  assert(not late.promoted)
end)

test("a player the host demoted stays demoted in the seat", function()
  newTable()
  local p = join("P", "Grey")
  sit(p, "Red")
  p.promoted = false
  sit(join("Q", "Grey"), "Blue")
  assert(not p.promoted)
  sit(p, "Grey")
  assert(not p.promoted, "leaving must not toggle the rights back on")
end)

test("a load or an undo keeps the switch and who was promoted", function()
  newTable()
  local p = join("P", "Grey")
  sit(p, "Red")
  local saved = seatPromotionSave()
  assert(saved.off == false and saved.seats.Red)
  load()
  seatPromotionRestore(saved)
  runWaits()
  assert(p.promoted and p.toggles == 1)
  toggleSeatPromotion()
  runWaits()
  assert(not p.promoted)
  saved = seatPromotionSave()
  load()
  seatPromotionRestore(saved)
  runWaits()
  assert(not seatPromotionOn() and not p.promoted)
end)

test("back after a disconnection: promoted again", function()
  newTable()
  local p = join("P", "Grey")
  sit(p, "Red")
  onPlayerDisconnect(p)
  p.promoted = false
  sit(p, "Red")
  assert(p.promoted)
end)

print("All tests passed")

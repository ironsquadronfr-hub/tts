-- Tests for the switches of mod/src/includes/ExtendedOverlays.ttslua, run with
-- standalone Lua:
--
--   npm run test:lua
--
-- The module had one switch for four changes; the computer screen gives each
-- its own (TOOLS > Table options), plus "several ranges at once" for the range
-- hotkey. These tests drive the switches, the saves of before and the hotkey
-- with fake TTS objects.

-- Fake TTS ---------------------------------------------------------------

local objects = {}
local said = {}

Wait = {
  frames = function(fn) fn() end,
  time = function() end,
}

function getObjectFromGUID(guid) return objects[guid] end
function getAllObjects() return {} end
function broadcastToAll(text) said[#said + 1] = text end
function refreshOverlayToggleUI() return true end
function miniLeaderGUID() return nil end
function getRangeRulerLinks() return {small = "original-small"} end
function getCohesionLinks() return {small = "cohesion-small"} end

local spawned = {}
function spawnFollowingProjector(_, bundle, fig)
  local obj = {bundle = bundle, fig = fig}
  function obj.getGUID() return "p" .. #spawned + 1 end
  function obj.isDestroyed() return obj.gone == true end
  function obj.destruct() obj.gone = true end
  spawned[#spawned + 1] = obj
  return obj
end

local function fig(guid)
  local o = {guid = guid}
  function o.getGUID() return guid end
  function o.getVar(name) if name == "baseSize" then return "small" end end
  function o.getTable() return nil end
  function o.getName() return "Fig" end
  function o.getPosition() return {x = 0, y = 0, z = 0} end
  objects[guid] = o
  return o
end

dofile("mod/src/includes/ExtendedOverlays.ttslua")

-- Tests -------------------------------------------------------------------

local failures = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    print("PASS " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. "\n  " .. tostring(err))
  end
end

local function countRanges()
  local n = 0
  for _, entry in pairs(activeOverlays) do
    if entry.type == "range" and not (entry.obj and entry.obj.gone) then n = n + 1 end
  end
  return n
end

test("a save of before the switches: extended means every switch on", function()
  setOverlayOptionsFromSave(nil, "extended")
  for _, name in ipairs(OVERLAY_OPTIONS) do
    assert(gGetOverlayOptions()[name] == true, name .. " should be on")
  end
  assert(gGetMode() == "extended")
  setOverlayOptionsFromSave(nil, "original")
  for _, name in ipairs(OVERLAY_OPTIONS) do
    assert(gGetOverlayOptions()[name] == false, name .. " should be off")
  end
  assert(gGetMode() == "original")
end)

test("a save with the switches keeps each one as it was", function()
  setOverlayOptionsFromSave({rangeHalf = true, multiRange = false}, "extended")
  local o = gGetOverlayOptions()
  assert(o.rangeHalf == true and o.multiRange == false and o.tokenHalf == false)
  assert(gGetMode() == "extended", "one switch on is enough for the extended renderer")
end)

test("one switch turns on and off alone, and says so", function()
  setOverlayOptionsFromSave({}, "original")
  toggleOverlayOption("bigCohesion")
  assert(gGetOverlayOptions().bigCohesion == true and gGetMode() == "extended")
  assert(said[#said]:find("big bases") and said[#said]:find("ON"))
  toggleOverlayOption("bigCohesion")
  assert(gGetOverlayOptions().bigCohesion == false and gGetMode() == "original")
  toggleOverlayOption("nothing")
  assert(gGetMode() == "original", "an unknown switch changes nothing")
end)

test("the range 1/2 band only with its switch", function()
  setOverlayOptionsFromSave({tokenHalf = true}, "extended")
  local a = fig("a")
  gSpawnRange({figGUID = "a", forceFigMode = true})
  assert(spawned[#spawned].bundle == "original-small", "the mod's own ruler: " .. tostring(spawned[#spawned].bundle))
  gClearRange({figGUID = "a"})
  toggleOverlayOption("rangeHalf")
  gSpawnRange({figGUID = "a", forceFigMode = true})
  assert(spawned[#spawned].bundle:find("projector_27mm_isq"), "the ruler with the band")
  gClearRange({figGUID = a.getGUID()})
end)

test("the range hotkey keeps one range, or several with its switch", function()
  setOverlayOptionsFromSave({rangeHalf = true}, "extended")
  fig("b")
  fig("c")
  gSpawnRange({figGUID = "b", forceFigMode = true})
  gSpawnRange({figGUID = "c", forceFigMode = true})
  assert(countRanges() == 1, "one at a time: " .. countRanges())
  toggleOverlayOption("multiRange")
  gSpawnRange({figGUID = "b", forceFigMode = true})
  gSpawnRange({figGUID = "c", forceFigMode = true})
  assert(countRanges() == 2, "several: " .. countRanges())
end)

test("a token's own R button is not the hotkey: it never clears the others", function()
  setOverlayOptionsFromSave({rangeHalf = true}, "extended")
  removeOverlaysOfType("range")
  fig("d")
  fig("e")
  gSpawnRange({figGUID = "d", forceFigMode = true})
  gSpawnRange({figGUID = "e"})
  assert(countRanges() == 2, "the button's range is added: " .. countRanges())
end)

if failures > 0 then
  print(failures .. " failed")
  os.exit(1)
end
print("all passed")

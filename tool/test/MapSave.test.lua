-- Tests for withoutSavedPlace, isMapAmbience and isTableTrim (mod/src/includes/computer/MapEngine.ttslua),
-- run with standalone Lua: npm run test:lua
--
-- Save map writes a piece's place on top of its script. The old computer never
-- took the places of earlier saves out, and the last one run wins: a piece
-- moved then saved went back where it was. The Workshop's map packs carry
-- pieces with four or five places stacked up.

local src = io.open("mod/src/includes/computer/MapEngine.ttslua"):read("a")
local fn = assert(src:match("(function withoutSavedPlace.-\nend)\n"), "withoutSavedPlace not found")
assert(load(fn))()
local amb = assert(src:match("(function isMapAmbience.-\nend)\n"), "isMapAmbience not found")
assert(load(amb))()
local trim = assert(src:match("(TABLE_TRIM_NAME = .-function isTableTrim.-\nend)\n"), "isTableTrim not found")
assert(load(trim))()
local piece = assert(src:match("(local function scriptVector.-\nfunction mapPieceData.-\nend)\n"), "mapPieceData not found")
assert(load(piece))()

local failures = 0
local function test(name, f)
  local ok, err = pcall(f)
  print((ok and "PASS " or "FAIL ") .. name .. (ok and "" or "\n  " .. tostring(err)))
  if not ok then failures = failures + 1 end
end

test("every saved place goes, the piece's own code stays", function()
  local stacked = table.concat({
    "position = {x = -1.4, y = 1.4, z = 11.7}",
    "rotation = {x = 0.0003, y = 15.0, z = 1.40876045406912E-06}",
    "",
    "scripted = true",
    "position = {x = -3.4, y = 1.4, z = 11.7}",
    "rotation = {x = 0, y = 15, z = 0}",
    "scripted = true",
    "function onLoad() self.interactable = false end",
  }, "\n")
  assert(withoutSavedPlace(stacked) == "function onLoad() self.interactable = false end")
end)

test("a piece with only its place has nothing left", function()
  assert(withoutSavedPlace("position = {x = 1, y = 2, z = 3}\nrotation = {x = 0, y = 0, z = 0}\n") == "")
  assert(withoutSavedPlace(nil) == "")
end)

test("a line that only looks like a place is kept", function()
  local code = "local position = {x = 1}\nfunction f() position = {x = 2} end"
  assert(withoutSavedPlace(code) == code)
end)

local function named(n) return {getName = function() return n end} end

test("a map's ambience: dust, fog, mist, or [Ambience] in the name", function()
  assert(isMapAmbience(named("Dust Storm")))
  assert(isMapAmbience(named("Aldhani Eye [Ambience]")))
  assert(isMapAmbience(named("eye projector [ambience]")))
  assert(not isMapAmbience(named("Ambience")))
  assert(not isMapAmbience(named("Forest [Area Terrain]")))
  assert(not isMapAmbience(named(nil)))
end)

test("the table's leather is not part of the map", function()
  assert(isTableTrim(named("Table Trim [Leather]")))
  assert(not isTableTrim(named("Table Trim")))
  assert(not isTableTrim(named("TABLE")))
  assert(not isTableTrim(nil))
end)

-- A map load spawns each piece from the cartridge's data, where its script
-- says, with the script it keeps (see mapPieceData).
local function placed(script, extra)
  local p = {LuaScript = script, Transform = {posX = 100, posY = 100, posZ = 100, rotX = 0, rotY = 0, rotZ = 0}}
  for k, v in pairs(extra or {}) do p[k] = v end
  return mapPieceData(p)
end

test("a piece goes where its script says, the last place winning as Lua", function()
  local p = placed("position = {x = 1, y = 1, z = 1}\nrotation = {x = 0, y = 0, z = 0}\n"
    .. "position = {x = 7.5, y = 8, z = -9}\nrotation = {x = 0, y = 45, z = 1.47594300869969E-05}")
  local t = p.Transform
  assert(t.posX == 7.5 and t.posY == 8 and t.posZ == -9, "position")
  assert(t.rotY == 45 and t.rotZ == 1.47594300869969E-05, "rotation")
  assert(p.LuaScript == "", "an unscripted piece keeps no script")
end)

test("a piece marked scripted keeps its script; the battlefield gets its own", function()
  local own = "position = {4, 5.5, -6}\nrotation = {0, 180, 0}\nscripted = true\nfunction onLoad() end"
  local p = placed(own)
  assert(p.LuaScript == own and p.Transform.posY == 5.5 and p.Transform.rotY == 180)
  local b = placed("position = {x = 0, y = 1, z = 0}\nrotation = {x = 0, y = 0, z = 0}", {Nickname = "BATTLEFIELD"})
  assert(b.LuaScript == "function onload() self.interactable = false end" and b.Locked == true)
end)

test("a piece without a script keeps the map file's place; a notecard is locked", function()
  local n = placed("", {Name = "Notecard", Locked = false})
  assert(n.Transform.posX == 100 and n.Locked == true)
end)

if failures > 0 then os.exit(1) end
print("all passed")

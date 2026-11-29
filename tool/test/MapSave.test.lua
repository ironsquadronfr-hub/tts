-- Tests for withoutSavedPlace (mod/src/includes/computer/MapEngine.ttslua),
-- run with standalone Lua: npm run test:lua
--
-- Save map writes a piece's place on top of its script. The old computer never
-- took the places of earlier saves out, and the last one run wins: a piece
-- moved then saved went back where it was. The Workshop's map packs carry
-- pieces with four or five places stacked up.

local src = io.open("mod/src/includes/computer/MapEngine.ttslua"):read("*a")
local fn = assert(src:match("(function withoutSavedPlace.-\nend)\n"), "withoutSavedPlace not found")
-- Lua 5.1 (the CI's lua) loads a string with loadstring, later ones with load
assert((rawget(_G, "loadstring") or load)(fn))()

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

if failures > 0 then os.exit(1) end
print("all passed")

-- Tests for mod/src/includes/ToolHeight.ttslua (the height of the movement
-- templates and of the flight ruler), run with standalone Lua:
--
--   npm run test:lua

function require() end
function miniLeaderGUID(o) return o.leader end
dofile("mod/src/includes/ToolHeight.ttslua")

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

local function near(actual, expected, label)
  if math.abs(actual - expected) > 1e-6 then
    error((label or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

local function piece(p)
  p.type = p.type or "Generic"
  p.getName = function() return p.nick or "" end
  p.getVar = function(k) return k == "isAMini" and p.isAMini or nil end
  p.hasTag = function(t) return p.tag == t end
  return p
end

-- A table of round pieces {x, z, r, top}: the swept box meets a piece when
-- its axis passes within r.
local world = {}
Physics = {cast = function(c)
  local hits = {}
  local q = math.rad(c.orientation[2])
  local half = c.size[3] / 2
  for _, o in ipairs(world) do
    local dx, dz = o.x - c.origin[1], o.z - c.origin[3]
    local along = math.max(-half, math.min(half, dx * math.sin(q) + dz * math.cos(q)))
    local ex, ez = dx - along * math.sin(q), dz - along * math.cos(q)
    if ex * ex + ez * ez <= o.r * o.r then
      hits[#hits + 1] = {hit_object = o, distance = math.max(0, c.origin[2] - c.size[2] / 2 - o.top), point = {y = -8.56}}
    end
  end
  return hits
end}

-- a tool laid along -z from a base at the origin: joint at z = -3
local function straight() return {x = 0, z = -3, aYaw = 180, bYaw = 0, len = 2.46, y = 1} end

test("over open ground the tool stays at the height of the base", function()
  world = {piece({x = 0, z = -3, r = 20, top = 0.9})}
  near(movementTemplateY(straight()), 1)
end)

test("a piece on the joint, or under either half, lifts the whole tool", function()
  for _, z in ipairs({-3, -1.5, -5}) do
    world = {piece({x = 0, z = z, r = 0.2, top = 3.5})}
    near(movementTemplateY(straight()), 3.55, "piece at z " .. z)
  end
end)

test("a piece beside the tool does not", function()
  world = {piece({x = 2, z = -5, r = 0.5, top = 3.5})}
  near(movementTemplateY(straight()), 1, "straight")
  local turned = straight()
  turned.bYaw = -45
  near(movementTemplateY(turned), 3.55, "second half turned onto it")
end)

test("the highest piece decides, lower ones never bring the tool down", function()
  world = {piece({x = 0, z = -2, r = 0.2, top = 2}), piece({x = 0, z = -5, r = 0.2, top = 4}), piece({x = 0, z = -4, r = 0.2, top = 0})}
  near(movementTemplateY(straight()), 4.05)
end)

test("minis, tokens and the tools themselves are not terrain", function()
  world = {
    piece({x = 0, z = -3, r = 1, top = 3, isAMini = true}),
    piece({x = 0, z = -3, r = 1, top = 3, leader = "abc123"}),
    piece({x = 0, z = -3, r = 1, top = 3, nick = "Aim Token"}),
    piece({x = 0, z = -3, r = 1, top = 3, nick = "Movement Template (B)"}),
    piece({x = 0, z = -3, r = 1, top = 3, type = "Card"}),
    piece({x = 0, z = -3, r = 1, top = 3, tag = "FlyingStandProng"}),
  }
  near(movementTemplateY(straight()), 1)
  world[#world + 1] = piece({x = 0, z = -3, r = 1, top = 2, nick = "Barricade [No Cover]"})
  near(movementTemplateY(straight()), 2.05, "[No Cover] pieces hide the tool all the same")
end)

test("a straight tool lies along its yaw", function()
  world = {piece({x = 10, z = 0, r = 0.5, top = 2.5})}
  near(toolGround(1, 0, 90, 12, 0.4, 1), 2.5, "along +x")
  assert(toolGround(1, 0, -90, 12, 0.4, 1) == nil, "the other way")
end)

if failures > 0 then
  os.exit(1)
end

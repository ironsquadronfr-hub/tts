-- Tests for mod/src/includes/Followers.ttslua, run with standalone Lua:
--
--   npm run test:lua
--
-- The range rulers and extended overlays used to follow their figure with an
-- onFixedUpdate script of their own. The brain now moves them: these tests
-- drive its loop frame by frame with fake TTS objects.

-- Fake TTS ---------------------------------------------------------------

local objects, started = {}, 0

-- Enough of JSON.decode for the memos the mod writes. loadstring: the CI's
-- `lua` can be 5.1, whose load() takes no string.
local loadText = rawget(_G, "loadstring") or load
JSON = {
  decode = function(s)
    local text = s:gsub('"([%w_]+)":', "%1=")
    return loadText("return " .. text)()
  end,
}

function getObjectFromGUID(guid)
  return objects[guid]
end

function startLuaCoroutine(_, _)
  started = started + 1
end

local timers = {}
Wait = {time = function(fn, delay) table.insert(timers, {fn = fn, delay = delay}) end}

self = {}

local function fakeObject(guid, x, y, z, yaw, memo)
  local o = {memo = memo, moves = 0, destroyed = false}
  o.pos, o.yaw = {x = x, y = y, z = z}, yaw
  function o.getGUID() return guid end
  function o.getPosition() return {x = o.pos.x, y = o.pos.y, z = o.pos.z} end
  function o.getRotation() return {x = 0, y = o.yaw, z = 0} end
  function o.setPosition(p)
    o.moves = o.moves + 1
    o.pos = {x = p[1], y = p[2], z = p[3]}
  end
  function o.setRotation(r) o.yaw = r[2] end
  function o.destruct() o.destroyed = true end
  function o.isDestroyed() return o.destroyed end
  function o.setInvisibleTo(colors) o.hiddenFrom = #colors end
  objects[guid] = o
  return o
end

-- One coroutine per test, resumed once per frame as TTS would.
local function loop()
  return coroutine.create(followersLoop)
end
local function frame(co)
  local ok, err = coroutine.resume(co)
  assert(ok, err)
  return coroutine.status(co)
end

local failures = 0
local function test(name, fn)
  -- A fresh module each time: its follower list and loop flag are local.
  objects, started, timers = {}, 0, {}
  dofile("mod/src/includes/Followers.ttslua")
  local ok, err = pcall(fn)
  if ok then
    print("PASS " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. "\n  " .. tostring(err))
  end
end

-- Tests ------------------------------------------------------------------

test("a follower sits 20in above its target, turned like it", function()
  local fig = fakeObject("fig", 3, 1, -4, 37)
  local ruler = fakeObject("rul", 0, 0, 0, 0, '{"follows":"fig","kill":true}')
  followersAdd(ruler)
  local co = loop()
  frame(co)
  assert(ruler.pos.x == 3 and ruler.pos.y == 21 and ruler.pos.z == -4, "position")
  assert(ruler.yaw == 37, "yaw")
  fig.pos.x, fig.yaw = 10, 90
  frame(co)
  assert(ruler.pos.x == 10 and ruler.yaw == 90, "after the figure moved")
end)

test("a follower whose target stands still is not moved again", function()
  fakeObject("fig", 1, 1, 1, 0)
  local ruler = fakeObject("rul", 0, 0, 0, 0, '{"follows":"fig"}')
  followersAdd(ruler)
  local co = loop()
  for _ = 1, 10 do frame(co) end
  assert(ruler.moves == 1, "moved " .. ruler.moves .. " times")
end)

test("an object without the memo is ignored and starts nothing", function()
  followersAdd(fakeObject("die", 0, 0, 0, 0, ""))
  followersAdd(fakeObject("card", 0, 0, 0, 0, '{"other":1}'))
  assert(started == 0, "loop started")
end)

test("the same follower added twice is followed once", function()
  fakeObject("fig", 1, 1, 1, 0)
  local ruler = fakeObject("rul", 0, 0, 0, 0, '{"follows":"fig"}')
  followersAdd(ruler)
  followersAdd(ruler)
  assert(started == 1, "loop started " .. started .. " times")
end)

test("a gone target destroys a kill follower and ends the loop", function()
  local ruler = fakeObject("rul", 0, 0, 0, 0, '{"follows":"gone","kill":true}')
  followersAdd(ruler)
  local co = loop()
  frame(co)
  -- The loop yields once more, then finds its list empty.
  assert(frame(co) == "dead", "loop still running")
  assert(ruler.destroyed, "ruler kept")
end)

test("a gone target leaves an overlay to its owner", function()
  local overlay = fakeObject("ovl", 0, 0, 0, 0, '{"follows":"gone"}')
  followersAdd(overlay)
  local co = loop()
  frame(co)
  -- The loop yields once more, then finds its list empty.
  assert(frame(co) == "dead", "loop still running")
  assert(not overlay.destroyed, "overlay destroyed by the follower")
end)

test("the loop restarts once it has ended", function()
  fakeObject("fig", 1, 1, 1, 0)
  followersAdd(fakeObject("a", 0, 0, 0, 0, '{"follows":"gone"}'))
  local co = loop()
  frame(co)
  assert(frame(co) == "dead")
  followersAdd(fakeObject("b", 0, 0, 0, 0, '{"follows":"fig"}'))
  assert(started == 2, "loop not restarted")
end)

test("a smoke volume keeps its height and follows in x and z only", function()
  local tok = fakeObject("tok", 2, 1.5, 3, 40)
  local vol = fakeObject("vol", 2, 0.9, 3, 0, '{"follows":"tok","y":0.9,"reveal":0.4}')
  vol.hiddenFrom = 12
  followersAdd(vol)
  local co = loop()
  frame(co)
  assert(vol.pos.x == 2 and vol.pos.y == 0.9 and vol.pos.z == 3, "position")
  assert(vol.yaw == 0, "turned with the token")
  tok.pos.x, tok.pos.y, tok.yaw = 5, 4, 90
  frame(co)
  assert(vol.pos.x == 5 and vol.pos.y == 0.9 and vol.yaw == 0, "after the token moved")
  local moves = vol.moves
  tok.pos.y = 6
  frame(co)
  assert(vol.moves == moves, "moved for a change of height only")
  assert(#timers == 1 and timers[1].delay == 0.4, "reveal timer")
  timers[1].fn()
  assert(vol.hiddenFrom == 0, "not revealed")
end)

test("followersSetY moves a smoke volume to its new height", function()
  fakeObject("tok", 2, 1.5, 3, 0)
  local vol = fakeObject("vol", 2, 0.9, 3, 0, '{"follows":"tok","y":0.9}')
  followersAdd(vol)
  local co = loop()
  frame(co)
  followersSetY({guid = "vol", y = 3.6})
  frame(co)
  assert(vol.pos.y == 3.6 and vol.pos.x == 2, "height " .. vol.pos.y)
  followersSetY({guid = "unknown", y = 1})
end)

test("a parked projector stays put until its box is off", function()
  fakeObject("fig", 3, 1, -4, 0)
  local ruler = fakeObject("rul", 3, 221, -4, 0, '{"follows":"fig","kill":true,"parked":true}')
  followersAdd(ruler)
  local co = loop()
  for _ = 1, 5 do frame(co) end
  assert(ruler.moves == 0, "moved while parked")
  followersUnpark("rul")
  frame(co)
  assert(ruler.pos.y == 21 and ruler.moves == 1, "not placed once unparked")
end)

if failures > 0 then
  print(failures .. " test(s) failed")
  os.exit(1)
end
print("All tests passed")

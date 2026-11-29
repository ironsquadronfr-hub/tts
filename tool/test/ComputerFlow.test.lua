-- Tests for mod/src/includes/ComputerFlow.ttslua, run with standalone Lua:
--
--   npm run test:lua
--
-- The flow has no TTS dependencies. Beyond unit tests, this walks EVERY state
-- reachable from a fresh table, for several seatings, and checks that no
-- player can ever be stuck:
--   * no hard lock: in every state, someone present can press a key that
--     changes something, or the mod is waiting for an event that will come
--     (every wait ends, at worst on a timeout);
--   * no soft lock: from every state, a started game can still be reached,
--     and from every started game, a fresh one;
--   * BACK always leads to the current step; a confirmation can always be
--     answered; a state saved anywhere restores to a state that is neither
--     stuck nor waiting for an event that will never come.

dofile("mod/src/includes/ComputerFlow.ttslua")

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

local function eq(actual, expected, label)
  if actual ~= expected then
    error((label or "value") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

-- Seatings to walk: who sits where, who hosts, who only watches.
local SEATINGS = {
  {name = "both seated", seated = {Blue = true, Red = true}, host = "Blue", present = {"Blue", "Red"}},
  {name = "blue only", seated = {Blue = true, Red = false}, host = "Blue", present = {"Blue"}},
  {name = "red only", seated = {Blue = false, Red = true}, host = "Red", present = {"Red"}},
  {name = "nobody seated, host watching", seated = {Blue = false, Red = false}, host = "Grey", present = {"Grey"}},
  {name = "both seated, host and a spectator watching", seated = {Blue = true, Red = true}, host = "Grey",
   present = {"Blue", "Red", "Grey", "White"}},
}

-- A state's identity for the walk. The VP and round counters are left out:
-- they never change which keys exist (they are tested on their own below).
local function key(s)
  local parts = {}
  for _, k in ipairs({"tab", "confirm", "map", "mission", "kind", "slots", "turn", "blueSeat", "setup", "game"}) do
    parts[#parts + 1] = k .. "=" .. tostring(s[k])
  end
  return table.concat(parts, ";")
end

-- The moves someone present can make from s: {label, next state}. A
-- pessimistic walk only lets waits end on a failure.
local function moves(s, seating, pessimistic)
  local out = {}
  for _, k in ipairs(ComputerFlow.keys(s)) do
    local pressable = false
    for _, color in ipairs(seating.present) do
      if k.view or ComputerFlow.mayPress(seating, color, k.seat) then
        pressable = true
      end
    end
    if pressable then
      out[#out + 1] = {label = k.id, state = ComputerFlow.press(s, k.id)}
    end
  end
  for _, e in ipairs(ComputerFlow.events(s)) do
    if not pessimistic or COMPUTER_FAILURES[e] then
      out[#out + 1] = {label = "event " .. e, state = ComputerFlow.report(s, e), event = true}
    end
  end
  return out
end

-- Every state reachable from a fresh table, with its moves.
local function walk(seating, pessimistic)
  local start = ComputerFlow.new()
  local nodes, order = {[key(start)] = {state = start}}, {key(start)}
  local i = 1
  while i <= #order do
    local node = nodes[order[i]]
    node.moves = moves(node.state, seating, pessimistic)
    for _, m in ipairs(node.moves) do
      local k = key(m.state)
      m.key = k
      if not nodes[k] then
        nodes[k] = {state = m.state}
        order[#order + 1] = k
      end
    end
    i = i + 1
  end
  return nodes, order
end

-- The states from which some state matching goal can be reached.
local function canReach(nodes, goal)
  local reach = {}
  for k, node in pairs(nodes) do
    if goal(node.state) then
      reach[k] = true
    end
  end
  local changed = true
  while changed do
    changed = false
    for k, node in pairs(nodes) do
      if not reach[k] then
        for _, m in ipairs(node.moves) do
          if reach[m.key] then
            reach[k] = true
            changed = true
            break
          end
        end
      end
    end
  end
  return reach
end

local function describe(s)
  return key(s)
end

-- Walks ------------------------------------------------------------------

for _, seating in ipairs(SEATINGS) do
  local nodes, order = walk(seating)

  test("[" .. seating.name .. "] the walk covers the whole flow (" .. #order .. " states)", function()
    local seen = {}
    for _, k in ipairs(order) do
      local s = nodes[k].state
      seen["mission:" .. s.mission] = true
      seen["kind:" .. tostring(s.kind)] = true
      seen["game:" .. s.game] = true
      seen["setup:" .. s.setup] = true
      seen["map:" .. s.map] = true
    end
    for _, want in ipairs({"mission:decksError", "mission:modify", "mission:cards", "mission:side", "mission:done",
                           "kind:standard", "kind:recon", "kind:manual", "game:started", "setup:partial",
                           "setup:done", "map:failed", "map:own"}) do
      assert(seen[want], "never reached " .. want)
    end
  end)

  test("[" .. seating.name .. "] no hard lock: every state has a move that changes it", function()
    for _, k in ipairs(order) do
      local changes = false
      for _, m in ipairs(nodes[k].moves) do
        if m.key ~= k then
          changes = true
        end
      end
      assert(changes, "stuck in " .. k)
    end
  end)

  test("[" .. seating.name .. "] no soft lock: a game can always be reached", function()
    local reach = canReach(nodes, function(s) return s.game == "started" end)
    for _, k in ipairs(order) do
      assert(reach[k], "the game can't be reached from " .. k)
    end
  end)

  test("[" .. seating.name .. "] no soft lock: a started game can always be restarted", function()
    local reach = canReach(nodes, function(s) return s.game == "none" and s.mission == "none" end)
    for _, k in ipairs(order) do
      assert(reach[k], "no way back to a fresh game from " .. k)
    end
  end)

  test("[" .. seating.name .. "] no soft lock when everything fails: no map loads, no deck reads, no placement works", function()
    local bad, badOrder = walk(seating, true)
    local reach = canReach(bad, function(s) return s.game == "started" end)
    for _, k in ipairs(badOrder) do
      assert(reach[k], "the game can't be reached from " .. k .. " when everything fails")
    end
  end)

  test("[" .. seating.name .. "] every wait ends on its own (no player needed), even two at once", function()
    for _, k in ipairs(order) do
      local s = nodes[k].state
      local events = ComputerFlow.events(s)
      for name, wait in pairs(COMPUTER_WAITS) do
        if wait.busy(s) then
          local hasTimeout, leaves = false, false
          for _, e in ipairs(events) do
            hasTimeout = hasTimeout or e == wait.timeout
            if not wait.busy(ComputerFlow.report(s, e)) then
              leaves = true
            end
          end
          assert(hasTimeout, "the " .. name .. " wait has no timeout in " .. k)
          assert(leaves, "the " .. name .. " wait has no way out in " .. k)
        end
      end
    end
  end)

  test("[" .. seating.name .. "] BACK leads to the current step, for anyone", function()
    for _, k in ipairs(order) do
      local s = nodes[k].state
      if not s.confirm and s.tab ~= ComputerFlow.currentTab(s) then
        local back
        for _, key_ in ipairs(ComputerFlow.keys(s)) do
          if key_.id == "back" then
            back = key_
          end
        end
        assert(back and back.view, "no BACK for everyone in " .. k)
        eq(ComputerFlow.press(s, "back").tab, ComputerFlow.currentTab(s), "BACK from " .. k)
      end
    end
  end)

  test("[" .. seating.name .. "] a confirmation can always be answered both ways", function()
    for _, k in ipairs(order) do
      local s = nodes[k].state
      if s.confirm then
        local labels = {}
        for _, m in ipairs(nodes[k].moves) do
          labels[m.label] = true
        end
        assert(labels.confirm and labels.cancel, "unanswerable confirmation in " .. k)
        eq(ComputerFlow.press(s, "cancel").confirm, nil, "cancel")
      end
    end
  end)

  test("[" .. seating.name .. "] a state saved anywhere restores to a live state", function()
    local reach = canReach(nodes, function(s) return s.game == "started" end)
    for _, k in ipairs(order) do
      local restored = ComputerFlow.restore(nodes[k].state)
      assert(restored.map ~= "loading" and restored.mission ~= "reading" and restored.setup ~= "placing",
        "restored into a wait that will never end: " .. k)
      assert(not restored.confirm, "restored into a confirmation: " .. k)
      local rk = key(restored)
      -- The restored state may be one the walk never saw (a failed wait):
      -- check it can reach the game by walking from it.
      if not reach[rk] then
        local sub = {[rk] = {state = restored}}
        local q, j, found = {rk}, 1, false
        while j <= #q and not found do
          for _, m in ipairs(moves(sub[q[j]].state, seating)) do
            if m.state.game == "started" then
              found = true
            end
            local mk = key(m.state)
            if not sub[mk] then
              sub[mk] = {state = m.state}
              q[#q + 1] = mk
            end
          end
          j = j + 1
        end
        assert(found, "a restored state can't reach the game: " .. describe(restored))
      end
    end
  end)
end

-- Units ------------------------------------------------------------------

local function run(s, ids)
  for _, id in ipairs(ids) do
    s = ComputerFlow.press(s, id)
  end
  return s
end

test("a standard mission goes decks, blue, reveal, 4 modify turns, side", function()
  local s = ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapLoaded")
  s = run(s, {"next", "readDecks"})
  eq(s.tab, "mission", "tab")
  s = ComputerFlow.report(s, "decks:standard")
  eq(s.mission, "blue", "after decks")
  s = run(s, {"blueIs:Red", "revealObjective"})
  eq(s.mission, "modify", "after reveal")
  eq(ComputerFlow.actingSeat(s), "Red", "blue player acts first")
  s = run(s, {"pass", "replace", "pass"})
  eq(ComputerFlow.actingSeat(s), "Blue", "turns alternate")
  s = run(s, {"pass"})
  eq(s.mission, "side", "after 4 turns")
  s = run(s, {"keepSide"})
  eq(s.mission, "done", "built")
  eq(s.tab, "setup", "goes on to setup")
end)

test("a recon mission skips the reveal and the modify turns", function()
  local s = ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapLoaded")
  s = ComputerFlow.report(run(s, {"next", "readDecks"}), "decks:recon")
  s = run(s, {"blueIs:Blue"})
  eq(s.mission, "side", "straight to the side")
end)

test("by hand: 4 cards dropped or picked, a rejected card changes nothing", function()
  local s = ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapLoaded")
  s = run(s, {"next", "buildByHand"})
  eq(s.mission, "cards", "cards step")
  s = ComputerFlow.report(s, "cardDropped")
  local before = s
  s = ComputerFlow.report(s, "cardRejected")
  eq(s.slots, before.slots, "rejected card")
  s = ComputerFlow.report(ComputerFlow.report(s, "cardDropped"), "cardDropped")
  s = run(s, {"pickCard"})
  eq(s.mission, "blue", "4 cards set")
end)

test("unreadable decks offer to read again or build by hand", function()
  local s = ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapLoaded")
  s = ComputerFlow.report(run(s, {"next", "readDecks"}), "decks:error")
  local ids = {}
  for _, k in ipairs(ComputerFlow.keys(s)) do
    ids[k.id] = true
  end
  assert(ids.readDecks and ids.buildByHand, "no way out of a deck error")
end)

test("a failed map download can be tried again", function()
  local s = ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapTimeout")
  eq(s.map, "failed", "timeout ends the wait")
  s = ComputerFlow.press(s, "loadMap")
  eq(s.map, "loading", "try again")
end)

test("a failed placement never blocks the start", function()
  local s = ComputerFlow.new()
  s.map, s.mission, s.tab = "loaded", "done", "setup"
  s = ComputerFlow.report(ComputerFlow.press(s, "placeAll"), "placeFailed")
  eq(s.setup, "partial", "partial")
  s = ComputerFlow.press(s, "startGame")
  eq(s.game, "started", "started anyway")
end)

test("throwing work away asks first, and cancel keeps everything", function()
  local s = ComputerFlow.new()
  s.map, s.mission, s.game, s.tab = "loaded", "done", "started", "game"
  local asked = ComputerFlow.press(s, "newGame")
  eq(asked.confirm, "newGame", "asks")
  eq(ComputerFlow.press(asked, "cancel").game, "started", "cancel keeps the game")
  eq(ComputerFlow.press(asked, "confirm").game, "none", "confirm restarts")
end)

test("VPs stay within 0 and 24, rounds within 1 and 5", function()
  local s = ComputerFlow.new()
  s.game, s.tab = "started", "game"
  s = ComputerFlow.press(s, "vp:Blue:-")
  eq(s.vp.Blue, 0, "not below 0")
  for _ = 1, 30 do
    s = ComputerFlow.press(s, "vp:Red:+")
  end
  eq(s.vp.Red, 24, "not above 24")
  s = ComputerFlow.press(s, "round:-")
  eq(s.round, 1, "not below round 1")
  for _ = 1, 9 do
    s = ComputerFlow.press(s, "round:+")
  end
  eq(s.round, 5, "not above round 5")
end)

test("a seat's key: its player only; an empty seat lets any seated player; nobody seated lets the host", function()
  local both = {seated = {Blue = true, Red = true}, host = "Blue"}
  assert(ComputerFlow.mayPress(both, "Red", "Red"), "Red on Red's key")
  assert(not ComputerFlow.mayPress(both, "Blue", "Red"), "Blue on Red's key")
  local blueOnly = {seated = {Blue = true, Red = false}, host = "Blue"}
  assert(ComputerFlow.mayPress(blueOnly, "Blue", "Red"), "Blue on an empty Red seat's key")
  local nobody = {seated = {Blue = false, Red = false}, host = "Grey"}
  assert(ComputerFlow.mayPress(nobody, "Grey", "Red"), "the host when nobody sits")
  assert(not ComputerFlow.mayPress(nobody, "White", "Red"), "a guest spectator")
  assert(not ComputerFlow.mayPress(both, "Grey", nil), "a spectator while players sit")
end)

test("a state is plain data and survives a save", function()
  local s = ComputerFlow.new()
  s.map, s.mission, s.kind, s.blueSeat, s.game, s.tab = "loaded", "done", "standard", "Red", "started", "game"
  s.vp.Blue, s.round = 14, 4
  local function plain(v, path)
    local t = type(v)
    assert(t == "string" or t == "number" or t == "boolean" or t == "nil" or t == "table", path .. " is a " .. t)
    if t == "table" then
      for k, x in pairs(v) do
        assert(type(k) == "string" or type(k) == "number", path .. " has a " .. type(k) .. " key")
        plain(x, path .. "." .. tostring(k))
      end
    end
  end
  plain(s, "state")
  local r = ComputerFlow.restore(ComputerFlow.copy(s))
  eq(key(r), key(s), "same state")
  eq(r.vp.Blue, 14, "VPs")
  eq(r.round, 4, "round")
end)

test("an old or broken save restores to a fresh, live table", function()
  local r = ComputerFlow.restore(nil)
  eq(r.tab, "map", "nothing saved")
  r = ComputerFlow.restore({tab = "game", vp = {Blue = "x", Red = 99}})
  eq(r.vp.Blue, 0, "bad VP")
  eq(r.vp.Red, 24, "VP clamped")
end)

if failures > 0 then
  print(failures .. " test(s) failed")
  os.exit(1)
end
print("all passed")

-- Tests for the computer screen's drawing (mod/src/includes/computer/), run
-- with standalone Lua: npm run test:lua
--
-- Draws every screen in every state the flow can reach, and checks the XML:
-- well formed (every element closed, attributes quoted), every clickable key
-- is a live key of the flow (or a key of the screen itself), every live key
-- of the flow has something to click, nothing drawn outside 1920 x 1080.

local loaded = {}
function require(name)
  local path = name:gsub("^!/", "mod/src/includes/") .. ".ttslua"
  if not loaded[path] then
    loaded[path] = true
    dofile(path)
  end
end
require("!/ComputerFlow")
require("!/computer/ViewsTools")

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

local function liveOf(flow)
  local live = {}
  for _, k in ipairs(ComputerFlow.keys(flow)) do
    live[k.id] = true
  end
  return live
end

-- A well formed document: a stack of open elements.
local function checkXml(xml)
  local stack = {}
  for close, tag, attrs, selfClose in xml:gmatch("<(/?)(%a+)(.-)(/?)>") do
    if close == "/" then
      local top = table.remove(stack)
      assert(top == tag, "closing </" .. tag .. "> but <" .. tostring(top) .. "> is open")
    else
      local stripped = attrs:gsub('%a+="[^"]*"', "")
      assert(not stripped:find("%S"), "attribute not quoted in <" .. tag .. attrs .. ">")
      if selfClose ~= "/" then
        stack[#stack + 1] = tag
      end
    end
  end
  assert(#stack == 0, "unclosed <" .. tostring(stack[#stack]) .. ">")
end

local function hits(xml)
  local ids = {}
  for id in xml:gmatch('<Button id="([^"]*)"') do
    ids[#ids + 1] = id
  end
  return ids
end

local function checkBounds(xml)
  for sx, sy, sw, sh in xml:gmatch('offsetXY="(%-?%d+) (%-?%d+)" width="(%d+)" height="(%d+)"') do
    local x, y, w, h = tonumber(sx), -tonumber(sy), tonumber(sw), tonumber(sh)
    assert(x >= 0 and y >= 0 and x + w <= 1920 and y + h <= 1080,
      string.format("element outside the screen: %d %d %d %d", x, y, w, h))
  end
end

-- Keys the screen draws that are not keys of the flow: sources, pages, a
-- map of the list (it presses loadMap / loadCartridge), map making.
local SCREEN_KEYS = {src = true, page = true, pickMap = true, masks = true, poiGuide = true, poiSnap = true,
  zoom = true, zoomGame = true, zoomClose = true, pick = true, pickSlot = true, pickPage = true,
  pickClose = true, zones = true, poiSpots = true, marker = true, rules = true, rulesDoc = true, rulesSend = true,
  rulesClose = true, language = true, ambience = true, tableEdges = true, promoteSeats = true, overlays = true, act = true, vp = true, vpSet = true, round = true,
  mark = true, placeItem = true, cardArt = true, returnTokens = true, removeSuppression = true,
  decksSpawn = true, decksClose = true, clocks = true, clocksClose = true, clockSet = true, clocksShow = true,
  clocksPause = true}

local function mapModel(state)
  return {
    source = "competitive",
    list = {{name = "Bespin Gardens"}, {name = "Jedha City Center"}, {name = "Scarif Landing"},
      {name = "A"}, {name = "B"}, {name = "C"}},
    listState = "ok",
    page = 1,
    loaded = state.map == "loaded" and "Scarif Landing" or nil,
    loading = state.map == "loading" and "Jedha City Center" or nil,
    progress = state.map == "loading" and {stage = "loading", i = 12, n = 40, pct = 30} or nil,
    preview = state.map == "loaded" and {title = "Scarif Landing", size = "6' x 3'", count = 2,
      pieces = {{x = 0, z = 0, r = 20}, {x = 30, z = -15, r = 30}}} or nil,
    masks = false, poiGuide = true, poiSnap = true,
  }
end

local CARD = "img1"
local function cards5()
  return {
    {key = "advBlue", label = "BLUE ADVANTAGE", seat = "Blue", name = "Advanced Intel", image = CARD},
    {key = "objective", label = "OBJECTIVE", name = "Close the Pocket", image = CARD},
    {key = "map", label = "OBJECTIVE MAP", name = "Close the Pocket", image = CARD, landscape = true},
    {key = "secondary", label = "SECONDARY", name = "Sweep and Clear", image = CARD},
    {key = "advRed", label = "RED ADVANTAGE", seat = "Red", name = "Fortified Position", image = CARD},
  }
end

local function missionModel(state)
  local cards = {}
  if state.mission ~= "none" and state.mission ~= "reading" and state.mission ~= "decksError" then
    cards.objective = {name = "Close the Pocket", image = CARD, replaced = {"Payload", "Outflank", "Cauldron", "Breakthrough"},
      replacedImages = {CARD, CARD, CARD, CARD}}
    cards.secondary = {name = "Sweep and Clear", image = CARD}
    cards.advBlue = {name = "Advanced Intel", hidden = state.kind == "recon"}
    cards.advRed = {name = 'Fortified "Position" & <co>', image = CARD}
  end
  return {
    kind = state.kind, cards = cards,
    decks = state.kind == "standard" and {Blue = {objective = {"A", "B", "C"}, secondary = {"D"}, advantage = {"E"}},
      Red = {objective = {"F"}, secondary = {"G"}, advantage = {"H"}}} or nil,
    errors = {{seat = "Red", text = "no battle deck in your deck zone."}, {seat = "Blue", text = "ignored.", warn = true}},
    history = {"Blue replaced Secondary", "Red passed"},
    rejected = state.mission == "cards" and "Not taken: Ion Cannon is not a battle card." or nil,
    deckType = "Standard",
    actions = {{id = "replaceObjective", label = "Replace Objective"}, {id = "takeBlue", label = "Become Blue"},
      {id = "pass", label = "Pass"}},
    picker = state.mission == "cards" and {slot = "objective", items = {"A", "B"}, page = 1} or nil,
    summary = {objective = "Close the Pocket", secondary = "Sweep and Clear", advBlue = "X", advRed = "Y"},
    overlays = {on = cards.objective ~= nil, zones = true, poiSpots = false},
  }
end

local function render(state)
  local model = {flow = state, live = liveOf(state), map = mapModel(state), mission = missionModel(state),
    setup = {items = {{id = "zones", label = "Deployment zones", sub = "Close the Pocket", state = "done"},
      {id = "objective", label = "Objective: Close the Pocket", sub = "3 POI", state = "todo"},
      {id = "secondary", label = "Secondary: Sweep and Clear", sub = "nothing", state = "none"},
      {id = "advBluePlayer", label = "Blue Advantage", sub = "failed", state = "failed", error = true}},
      zones = true, poiSpots = false, cards = cards5()},
    game = {cards = cards5(), chart = {cols = {Blue = {323, 503}, Red = {505, 680}},
      rows = {{516, 583, 1}, {583, 700, 1}, {700, 823, 1}, {823, 955, 2}}},
      marks = {Blue = {["1"] = true}, Red = {}}, markers = {Blue = "rebel", Red = "generic"},
      markerLabels = {generic = "Generic", rebel = "Rebel"}, undo = "Blue +1", zones = true, poiSpots = false,
      hasMission = true, blueSeat = state.blueSeat or "Blue"},
    tools = {language = "en", ambienceOff = false, promoteSeats = state.round ~= 2, tableEdges = state.round == 2 and "worn" or nil, overlays = true,
      rules = state.tab == "tools" and state.round == 2 and {doc = 1, docs = {"Core", "Errata"}, lecterns = {"empty", "x", "y"}} or nil},
    zoom = (state.tab == "game" and state.round == 3) and {image = CARD, landscape = true} or nil,
  }
  return ComputerViews.render(model), model
end

-- Every state reachable from a fresh table (as ComputerFlow.test.lua walks).
local function reachable()
  local seen, list, queue = {}, {}, {ComputerFlow.new()}
  local function key(s)
    local parts = {}
    for _, f in ipairs({"tab", "confirm", "map", "mission", "kind", "slots", "turn", "blueSeat", "setup", "game", "round"}) do
      parts[#parts + 1] = tostring(s[f])
    end
    parts[#parts + 1] = s.vp.Blue .. "," .. s.vp.Red
    return table.concat(parts, "|")
  end
  local head = 1
  while queue[head] do
    local s = queue[head]
    head = head + 1
    local k = key(s)
    if not seen[k] then
      seen[k] = true
      list[#list + 1] = s
      for _, kk in ipairs(ComputerFlow.keys(s)) do
        -- the score does not change what is drawn where: one step of it is enough
        if not (kk.id:match("^vp:") or kk.id:match("^round:")) or (s.vp.Blue + s.vp.Red + s.round < 3) then
          queue[#queue + 1] = ComputerFlow.press(s, kk.id)
        end
      end
      for _, e in ipairs(ComputerFlow.events(s)) do
        queue[#queue + 1] = ComputerFlow.report(s, e)
      end
    end
  end
  return list
end

local STATES = reachable()

test("every reachable state draws well formed XML inside the screen", function()
  assert(#STATES > 50, "only " .. #STATES .. " states")
  for _, s in ipairs(STATES) do
    local xml = render(s)
    checkXml(xml)
    checkBounds(xml)
  end
end)

test("every clickable key is live (or the screen's own)", function()
  for _, s in ipairs(STATES) do
    local xml, model = render(s)
    for _, id in ipairs(hits(xml)) do
      local name = id:match("^([^:]+)")
      if not SCREEN_KEYS[name] then
        assert(model.live[id], "key " .. id .. " drawn but not live on tab " .. s.tab .. " (" .. s.map .. ")")
      end
    end
  end
end)

test("MAP: every live map key has something to click", function()
  for _, s in ipairs(STATES) do
    if s.tab == "map" and not s.confirm then
      local xml, model = render(s)
      local drawn = {}
      for _, id in ipairs(hits(xml)) do drawn[id] = true end
      for id in pairs(model.live) do
        local mapped = id
        if id == "loadMap" then mapped = "pickMap:1" end
        -- NEXT and BACK both lead to the current step: BACK is drawn when both are live
        if id == "next" and model.live.back then mapped = "back" end
        if id:match("^tab:") or id == "back" or id == "next" or id == "loadMap" or id == "loadCartridge"
            or id == "flipMap" or id == "clearMap" or id == "saveMap" or id == "ownTerrain" then
          assert(drawn[mapped], "live key " .. id .. " has nothing to click (map " .. s.map .. ")")
        end
      end
    end
  end
end)

test("a confirmation covers the screen and offers both answers", function()
  local s = ComputerFlow.press(ComputerFlow.report(ComputerFlow.press(ComputerFlow.new(), "loadMap"), "mapLoaded"), "tab:map")
  s = ComputerFlow.press(s, "clearMap")
  local xml = render(s)
  local ids = {}
  for _, id in ipairs(hits(xml)) do ids[id] = true end
  assert(ids.confirm and ids.cancel, "confirm and cancel")
  assert(xml:find("Clear the map?", 1, true), "the question")
end)

test("MISSION: five cards stack in a slot, each title underneath a key to see it", function()
  local found = false
  for _, s in ipairs(STATES) do
    if s.tab == "mission" and not s.confirm and s.mission == "modify" then
      local ids = {}
      for _, id in ipairs(hits(render(s))) do ids[id] = true end
      for i = 1, 4 do assert(ids["zoom:objective:" .. i], "the stack's key " .. i) end
      assert(ids["zoom:objective"], "the card in play")
      found = true
    end
  end
  assert(found, "a modify state was drawn")
end)

test("MISSION: the zones and POI switches are live once an Objective is on the screen, not before", function()
  local before, after = false, false
  for _, s in ipairs(STATES) do
    if s.tab == "mission" and not s.confirm then
      local ids = {}
      for _, id in ipairs(hits(render(s))) do ids[id] = true end
      if s.mission == "none" then
        assert(not ids.zones and not ids.poiSpots, "no Objective yet: the switches are dim")
        before = true
      elseif s.mission == "modify" then
        assert(ids.zones and ids.poiSpots, "an Objective on the screen: both switches")
        after = true
      end
    end
  end
  assert(before and after, "both cases were drawn")
end)

test("every card shown is inside a rounded mask", function()
  local found = false
  for _, s in ipairs(STATES) do
    if (s.tab == "mission" and s.mission == "modify") or (s.tab == "game" and s.round == 3) then
      local xml = render(s)
      local images = select(2, xml:gsub('image="' .. CARD:gsub("%p", "%%%0") .. '"', ""))
      local masked = select(2, xml:gsub('<Mask [^>]-image="card_mask_%a+"[^>]->%s*<Image image="' .. CARD:gsub("%p", "%%%0") .. '"', ""))
      assert(images > 0 and masked == images, masked .. " masked for " .. images .. " cards")
      found = true
    end
  end
  assert(found, "cards were drawn")
end)

test("text is escaped", function()
  local s = ComputerFlow.new()
  local model = {flow = s, live = liveOf(s), map = mapModel(s)}
  model.map.list = {{name = 'Tatooine: "Scum & Villainy" <2>'}}
  local xml = ComputerViews.render(model)
  checkXml(xml)
  assert(xml:find("&quot;Scum &amp; Villainy&quot; &lt;2&gt;", 1, true))
end)

if failures > 0 then
  print(failures .. " failed")
  os.exit(1)
end
print("all passed")

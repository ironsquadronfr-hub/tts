-- Star Wars: Legion loader shell.
--
-- This is the whole Global script of the Workshop mod. It never changes with
-- the mod: it downloads a release of the mod and installs it on the table.
--
--   brain.lua     the mod's logic, run by a locked object with a fixed GUID
--   ui.xml        the global UI, its handlers already pointing at the brain
--   objects.jsonl the mod's objects, one JSON object per line
--   manifest.json the version, the file names and the UI's image assets
--
-- Every event the mod listens to reaches an object script too (measured in
-- TTS), so the brain hears them itself. Except two, which only reach Global:
-- onObjectCollisionEnter, Stay and Exit of an object registered with
-- registerCollisions() (measured 14/11/2026), and onObjectNumberTyped
-- (measured 16/11/2026). The shell hands them over, see relayEvent below.
--
-- A fresh table (a Workshop load, or a save packed with !loader pack) first
-- asks the host which version to run, Stable or Beta, then installs that
-- channel's latest release. The Workshop item carries a release of its own,
-- packed inside the shell's saved state rather than installed on the table:
-- nothing of the mod runs before the host has chosen. It is installed when
-- it is still the channel's latest, and it is what an offline table plays.
-- A game in progress keeps the version it started with.

SHELL_VERSION = 4

-- Releases, on the same host as every other file of the mod
-- (raw.githubusercontent.com): TTS 2.0 asks the player for network access
-- once per host, so one host means one question. Each release is a folder
-- named after its version on the releases branch of the mod's repository,
-- and a small file per channel names the channel's current release:
--   <RELEASES_BASE>beta.json             {"version": "beta-2026-12-16-3"}
--   <RELEASES_BASE>beta-2026-12-16-3/    manifest.json, brain.lua, ...
-- A release folder never changes once published, so it is cached safely.
-- The host caches every file five minutes, the channel file included (a
-- query string does not get past it, measured 16/12/2026): a new release
-- reaches the players within five minutes of its publication.
RELEASES_BASE = 'https://raw.githubusercontent.com/ironsquadronfr-hub/tts/releases/'
RELEASES = {stable = 'stable.json', beta = 'beta.json'}

-- The chooser's pictures, in the asset store: they belong to the shell, so
-- they never move.
CHOOSER_ART = 'https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/'

BRAIN_GUID = 'b7a1e0'
BRAIN_POSITION = {55.2, -3.5, -1.42} -- hidden inside the computer screen

state = {channel = 'stable', version = nil, fresh = true, ui = nil, uiAssets = nil, objects = {}}

-- The release packed in this save, if any: {channel, manifest, brain, ui,
-- objects}. Saved as plain text after the state, cut by markers: TTS freezes
-- decoding JSON of that size (measured), and finding a marker is instant.
package = nil
local PACKAGE_MARK = '\n<<<loader package>>>\n'
local PARTS = {'channel', 'manifest', 'brain', 'ui', 'objects'}

-- Events that may only reach Global, handed over to the brain's
-- relayEvent({name, args}) when the brain lists their name in relayedEvents
-- (a string such as ',onObjectNumberTyped,'): an event the brain already
-- hears itself is never listed, so it never arrives twice. The list covers
-- the two measured cases and the events never measured, so that the next
-- gap found only needs a new brain, not a new shell. What the brain returns
-- goes back to TTS (true on onObjectNumberTyped cancels the digit).
-- onPlayerChangeColor is relayed by the shell's own handler further down.
-- onUpdate and the container filters are left out: per frame, or able to
-- change what TTS does.
local RELAYED = {
  'onObjectCollisionEnter', 'onObjectCollisionStay', 'onObjectCollisionExit',
  'onObjectNumberTyped', 'onObjectFlick', 'onObjectPeek',
  'onObjectSearchStart', 'onObjectSearchEnd', 'onObjectStateChange',
  'onObjectPageChange', 'onObjectTriggerEffect', 'onObjectLoopingEffect',
  'onPlayerPing', 'onPlayerChangeTeam',
  'onScriptingButtonDown', 'onScriptingButtonUp', 'onBlindfold',
}

-- Releases built before relayedEvents ask for collisions only, with
-- relayCollisions = true and relayCollision({event, object, info}).
local OLD_COLLISIONS = {
  onObjectCollisionEnter = 'Enter',
  onObjectCollisionStay = 'Stay',
  onObjectCollisionExit = 'Exit',
}

local function relayEvent(name, ...)
  local brain = getObjectFromGUID(BRAIN_GUID)
  if brain == nil then return end
  local wanted = brain.getVar('relayedEvents')
  if type(wanted) == 'string' then
    if wanted:find(',' .. name .. ',', 1, true) then
      return brain.call('relayEvent', {name = name, args = {n = select('#', ...), ...}})
    end
  elseif OLD_COLLISIONS[name] and brain.getVar('relayCollisions') == true then
    local object, info = ...
    brain.call('relayCollision', {event = OLD_COLLISIONS[name], object = object, info = info})
  end
end

for _, name in ipairs(RELAYED) do
  _G[name] = function(...) return relayEvent(name, ...) end
end

local function say(text)
  print('[loader] ' .. text)
end

local function readPackage(text)
  local parts, position = {}, 1
  for i, name in ipairs(PARTS) do
    local mark = '<<<' .. name .. '>>>\n'
    local start = text:find(mark, position, true)
    if not start then return nil end
    local after = start + #mark
    local nextMark = PARTS[i + 1] and text:find('\n<<<' .. PARTS[i + 1] .. '>>>\n', after, true)
    parts[name] = text:sub(after, (nextMark or (#text + 1)) - 1)
    position = nextMark or #text
  end
  local ok, manifest = pcall(JSON.decode, parts.manifest)
  if not ok or type(manifest) ~= 'table' then return nil end
  parts.manifest = manifest
  return parts
end

-- ANTIVIRUS. Removes the self-spreading script that some Workshop map packs
-- carry. It appends itself to every object's script between two markers,
-- copies itself onto anything that spawns and, a second after starting,
-- onto every object on the table, and pulls updates from a glitch.me server.
--
-- It lives here, in the shell, and not in the mod: removing it means giving
-- an object a new script, and TTS 2.0 stops any script that copies an object
-- whose script could do that (the name of the call is enough, comments
-- included). The shell is the Workshop save's Global: never copied, never
-- stopped. The mod's scripts carry no such call (measured 16/12/2026: one
-- "Allow (Unsafe)" and one reload per session while it lived in the brain).
--
-- What TTS does with a running copy (measured in game):
-- - giving the object its text back runs it in the object's existing
--   environment: the copy's functions stay defined, and any copy written
--   this way starts.
-- - A pending Wait.time outlives a reload and even the object's destruction.
-- So a copy is never reloaded: its handlers are removed with setVar, then
-- its text. Its timer still fires once and throws a red Lua error, as every
-- copy is made from the object's own text, which no longer holds anything to
-- copy. Nothing being reloaded, no reference held by an import or a map
-- loader goes dead.

-- Built at runtime so that this file never matches a search for the script,
-- nor a cleaner that cuts everything between the two markers.
local VIRUS_SIGNATURE = ("Spawning object"):reverse()
local VIRUS_START = "--[[" .. "Object base code]]"
local VIRUS_END = "--[[" .. "Spawning object]]"

local function stripVirus(script)
  -- A copy can sit after another one: strip until none is left.
  for _ = 1, 50 do
    local first = script:find(VIRUS_START, 1, true)
    if not first then
      break
    end
    local before = script:sub(1, first - 1):gsub("%s+$", "")
    local last = script:find(VIRUS_END, first, true)
    if not last then
      -- Some packs carry copies cut short, end marker included: such a copy
      -- runs to the end of the script.
      script = before
      break
    end
    local after = script:sub(last + #VIRUS_END):gsub("^%s+", "\n")
    script = before .. after
  end
  -- A variant this does not recognize would be found again by every sweep:
  -- the whole script goes.
  if not script:find("%S") or script:find(VIRUS_SIGNATURE, 1, true) then
    return ""
  end
  return script
end

local function hasVirus(script)
  return type(script) == "string" and script:find(VIRUS_SIGNATURE, 1, true) ~= nil
end

-- Strips every copy from an object's data, contents and states included.
local function stripData(data)
  local count = 0
  if hasVirus(data.LuaScript) then
    data.LuaScript = stripVirus(data.LuaScript)
    count = count + 1
  end
  for _, key in ipairs({ "ContainedObjects", "ChildObjects" }) do
    for _, child in ipairs(data[key] or {}) do
      count = count + stripData(child)
    end
  end
  for _, state in pairs(data.States or {}) do
    count = count + stripData(state)
  end
  return count
end

-- The copy only defines onObjectSpawn and onPlayerAction when the script had
-- none: a legitimate one comes back when the clean text runs.
--
-- TTS 2.0 may have quarantined the copy already (its own guard stops a script
-- that writes into others): it then refuses setVar and may refuse a new text
-- (measured 16/12/2026). The object is then made again from its data, with
-- the clean text in it.
local function defuse(obj, script)
  pcall(obj.setVar, "onObjectSpawn", nil)
  pcall(obj.setVar, "onPlayerAction", nil)
  local clean = stripVirus(script)
  local ok = pcall(obj.setLuaScript, clean)
  if ok and not hasVirus(obj.getLuaScript()) then
    return
  end
  local data = obj.getData()
  data.LuaScript = clean
  obj.destruct()
  spawnObjectData({ data = data })
end

-- Returns the number of copies removed from the object itself.
local function defuseObject(obj)
  if obj == nil or obj.isDestroyed() then
    return 0
  end
  local script = obj.getLuaScript()
  if not hasVirus(script) then
    return 0
  end
  defuse(obj, script)
  return 1
end

-- A bag, a deck or a map whose contents carry the script is replaced by a
-- clean copy, so nothing comes out of it infected. Only done on arrival,
-- never on load, as the copy gets a new GUID.
local function replaceInfectedContainer(obj)
  if obj == nil or obj.isDestroyed() or obj.getQuantity() <= 0 then
    return 0
  end
  local data = obj.getData()
  local count = stripData(data)
  if count > 0 then
    obj.destruct()
    spawnObjectData({ data = data })
  end
  return count
end

-- Every copy on the table, wherever it came from: a save, arrivals TTS has
-- not reported yet, or a timer that fired before its object was defused.
local function sweepTable()
  local count = 0
  for _, obj in ipairs(getObjects()) do
    -- One object that cannot be cleaned must not stop the rest, nor the
    -- shell's load.
    local ok, n = pcall(defuseObject, obj)
    count = count + (ok and n or 0)
  end
  return count
end

-- A bag emptied or an additive load spawns its objects over several frames,
-- and TTS may freeze meanwhile: the first message goes out on the first copy,
-- before the freeze, and says what is going on. The wave ends after two quiet
-- seconds and a sweep of the table that finds nothing: copies start their
-- one-second timer as they arrive, and the sweep catches what those wrote.
local wave = nil

local function closeWaveWhenQuiet()
  if Time.time - wave.last < 2 then
    Wait.time(closeWaveWhenQuiet, 0.5)
    return
  end
  local found = sweepTable()
  if found > 0 then
    wave.count = wave.count + found
    wave.last = Time.time
    Wait.time(closeWaveWhenQuiet, 0.5)
    return
  end
  broadcastToAll(
    "Antivirus: done, the script was removed from " .. wave.count .. " object(s).",
    { 0.4, 1, 0.4 }
  )
  wave = nil
end

local function addToWave(count)
  if count == 0 then
    return
  end
  if not wave then
    wave = { count = 0 }
    broadcastToAll(
      "Antivirus: some objects carry a self-spreading malicious script."
        .. " Removing it now, the game may freeze for a moment. Red Lua errors"
        .. " from these objects are harmless.",
      { 1, 0.6, 0.2 }
    )
    Wait.time(closeWaveWhenQuiet, 0.5)
  end
  wave.count = wave.count + count
  wave.last = Time.time
end

-- On load (save, autosave, undo), all copies are defused in the same frame,
-- before their one-second timer. getObjects() like the copies themselves:
-- zones carry scripts too.
local function disinfectTable()
  addToWave(sweepTable())
end

-- The objects of a release the shell installs itself are not looked at: they
-- come from our own build (their GUIDs, for a few seconds after the install).
local trustedSpawns = {}

function onObjectSpawn(obj)
  if obj == nil or trustedSpawns[obj.getGUID()] then return end
  -- Defused first: its text is what the copy's timer copies from.
  local ok, count = pcall(defuseObject, obj)
  if not ok then count = 0 end
  -- TTS reports a batch of arrivals over a few seconds, while their copies
  -- already run: on the first one, the rest of the batch is defused at once,
  -- before their timers rewrite the table.
  if count > 0 and not wave then
    count = count + sweepTable()
  end
  local okC, inBag = pcall(replaceInfectedContainer, obj)
  addToWave(count + (okC and inBag or 0))
end

function onLoad(saved)
  if saved and saved ~= '' then
    local cut = saved:find(PACKAGE_MARK, 1, true)
    local ok, decoded = pcall(JSON.decode, cut and saved:sub(1, cut - 1) or saved)
    if ok and type(decoded) == 'table' then
      state = decoded
    end
    if cut then
      package = readPackage(saved:sub(cut + #PACKAGE_MARK))
    end
  end
  state.objects = state.objects or {}
  -- Saves, autosaves and undos reload objects onObjectSpawn never sees.
  disinfectTable()
  if state.fresh then
    showChooser()
  else
    -- TTS does not save a UI set by a script: put it back on every load.
    if state.ui then
      setUi(state.uiAssets, state.ui, nil, true)
    end
    say('game on ' .. tostring(state.version) .. ' (' .. state.channel .. ')')
  end
end

function onSave()
  local text = JSON.encode(state)
  if package then
    text = text .. PACKAGE_MARK
      .. '<<<channel>>>\n' .. package.channel
      .. '\n<<<manifest>>>\n' .. JSON.encode(package.manifest)
      .. '\n<<<brain>>>\n' .. package.brain
      .. '\n<<<ui>>>\n' .. package.ui
      .. '\n<<<objects>>>\n' .. package.objects
  end
  return text
end

-- Sets the global UI. Images declared a second time in a session only show
-- once the XML is set again (measured), hence the blank step. A game in
-- progress skips it (immediate): its UI is back 0.3 s sooner.
function setUi(assets, xml, done, immediate)
  UI.setCustomAssets(assets or {})
  if immediate then
    UI.setXml(xml)
    if done then
      Wait.condition(done, function() return not UI.loading end, 10, done)
    end
    return
  end
  UI.setXml('')
  Wait.time(function()
    UI.setXml(xml)
    if done then
      Wait.condition(done, function() return not UI.loading end, 10, done)
    end
  end, 0.3)
end

----------------------------------------------------------------------------
-- The chooser: a TTS 2.0 window (Visual UI) in each player's own theme, the
-- Stable card on the left, the Beta card on the right, alike: neither is
-- pushed over the other. A window, not a full
-- screen: the mods' screen UI is drawn over TTS's own, and the toolbars and
-- the network shield (TTS 2.0 asks there before a mod downloads anything)
-- must stay in sight and clickable. Only the host's click counts;
-- the guests' buttons are greyed out and their footer says why.

-- How to allow it, as TTS 2.0 shows it: the shield at the bottom left of the
-- screen opens the chat's Permissions tab, where the request waits.
local STEP_1 = '{en}Nothing happens? Click{fr}Rien ne se passe ? Cliquez sur'
local STEP_1_END = '{en}at the bottom left of your screen,{fr}en bas à gauche de votre écran,'
local STEP_2 = '{en}then allow this mod in the{fr}puis autorisez ce mod dans l\'onglet'
local STEP_2_END = '{en}tab.{fr}.'
local NETWORK_WAIT = '{en}TTS asks for your permission before a mod downloads anything. This mod downloads its latest'
  .. ' version from GitHub, where the team publishes it (raw.githubusercontent.com). You will only be asked once.'
  .. '{fr}TTS demande votre accord avant qu\'un mod télécharge quoi que ce soit. Ce mod télécharge sa dernière'
  .. ' version sur GitHub, où l\'équipe la publie (raw.githubusercontent.com). La question ne sera posée qu\'une fois.'
local WAITING = '{en}The host is choosing the mod version.{fr}L\'hôte choisit la version du mod.'

-- A card is lit under the host's mouse, the picture brought up from DIM and
-- its button marked, and a click anywhere on it chooses: as the two halves
-- of the old full-screen chooser did. Everyone sees the host's hover.
local DIM = 0.7

local function chooserCard(nodes, id, art, tagline, label, appearance)
  nodes[id] = {component = 'tts.stack', props = {gap = 10}, style = {width = 330, align = 'center'},
    events = {['pointer-enter'] = {callback = 'loaderEnter'}, ['pointer-exit'] = {callback = 'loaderExit'},
      ['pointer-down'] = {callback = 'loaderCardDown'}, ['pointer-up'] = {callback = 'loaderCardUp'}},
    children = {id .. 'Art', id .. 'Tag', id .. 'Btn'}}
  nodes[id .. 'Art'] = {component = 'tts.image', props = {image = CHOOSER_ART .. art, scale = 'crop'},
    style = {width = 330, height = 300, radius = 8, opacity = DIM, transition = 0.15}}
  nodes[id .. 'Tag'] = {component = 'tts.text', props = {text = tagline},
    style = {color = '$theme.secondaryText', fontSize = 15, textAlign = 'center'}}
  nodes[id .. 'Btn'] = {component = 'tts.button', props = {label = label, appearance = appearance},
    style = {width = 330, height = 40, fontSize = 17}, events = {activate = {callback = 'loaderChoose'}}}
end

local function chooserText(text)
  return {component = 'tts.text', props = {text = text}, style = {color = '$theme.secondaryText', fontSize = 14}}
end

local function chooserDocument()
  local nodes = {
    root = {component = 'tts.window', style = {padding = 0}, children = {'content', 'footer'},
      props = {title = '{en}Star Wars: Legion · choose the mod version{fr}Star Wars: Legion · choix de la version du mod'}},
    content = {component = 'tts.slot', props = {name = 'content', gap = 0}, style = {padding = 16}, children = {'cards'}},
    cards = {component = 'tts.stack', props = {direction = 'row', gap = 20}, children = {'stable', 'beta'}},
    footer = {component = 'tts.slot', props = {name = 'footer', gap = 0}, style = {padding = 12}, children = {'help'}},
    help = {component = 'tts.stack', props = {gap = 2}, style = {padding = 0, align = 'center'},
      children = {'hint', 'step1', 'step2'}},
    -- Why TTS asks (after a few seconds without an answer), or, for the
    -- guests, who is choosing.
    hint = {component = 'tts.text', props = {text = NETWORK_WAIT, visible = false},
      style = {color = '$theme.secondaryText', fontSize = 14, textAlign = 'center', whiteSpace = 'wrap', width = 680}},
    step1 = {component = 'tts.stack', props = {direction = 'row', gap = 6}, style = {padding = 0, align = 'center'},
      children = {'step1a', 'shield', 'step1b'}},
    step1a = chooserText(STEP_1),
    -- TTS's own shield is two-toned (blue outline, green tick): the nearest
    -- icon of the catalogue, in blue (an icon's colour is styled on its part).
    shield = {component = 'tts.button', props = {label = 'Network access', icon = 'shield-check-outline',
      iconOnly = true, appearance = 'quiet'}, style = {width = 24, height = 22, padding = 0},
      parts = {icon = {style = {color = '$theme.playerBlue'}}}},
    step1b = chooserText(STEP_1_END),
    step2 = {component = 'tts.stack', props = {direction = 'row', gap = 6}, style = {padding = 0, align = 'center'},
      children = {'step2a', 'permissions', 'step2b'}},
    step2a = chooserText(STEP_2),
    -- A copy of the chat's Permissions tab, with its count.
    permissions = {component = 'tts.stack', props = {direction = 'row', gap = 6},
      style = {paddingTop = 3, paddingBottom = 3, paddingLeft = 8, paddingRight = 4, radius = 6, borderWidth = 1.5,
        borderColor = '$theme.accent', background = '$theme.controlBackground', align = 'center'},
      children = {'permissionsLabel', 'permissionsCount'}},
    permissionsLabel = {component = 'tts.text', props = {text = 'Permissions'}, style = {fontSize = 14}},
    permissionsCount = {component = 'tts.text', props = {text = '1'},
      style = {fontSize = 12, paddingLeft = 5, paddingRight = 5, radius = 4, background = '$theme.accent'}},
    step2b = chooserText(STEP_2_END),
  }
  chooserCard(nodes, 'stable', 'loader_choice_stable_v1.jpg',
    '{en}Recommended · tested by the community{fr}Recommandée · testée par la communauté',
    '{en}Load Stable{fr}Charger la Stable', 'standard')
  chooserCard(nodes, 'beta', 'loader_choice_beta_v1.jpg',
    '{en}New features · help us test them{fr}Nouveautés · aidez-nous à les tester',
    '{en}Load Beta{fr}Charger la Bêta', 'standard')
  return {format = 'tts-ui', version = 1, id = 'loaderChooser', root = 'root', nodes = nodes}
end

chooserOpen = false
NETWORK_WAIT_SECONDS = 4

function showChooser()
  chooserOpen = true
  setUi({}, '')
  VisualUI.setDocument(chooserDocument(), {space = 'screen-fit', width = 760, height = 560})
  updateWaitingLine()
  -- While the host looks at the chooser, the server is asked about the
  -- channel already ticked, and its release downloaded if needed: by the
  -- click, it is usually all in.
  local entry = prepare(state.channel)
  -- No answer after a few seconds: TTS 2.0 is most likely holding the
  -- request until the player allows network access, through a small button
  -- easy to miss. Say why it asks, and where; back to the short line as
  -- soon as it answers.
  Wait.time(function()
    if chooserOpen and not entry.done then
      VisualUI.setProperty('hint', 'visible', true)
      table.insert(entry.waiters, function()
        if chooserOpen then VisualUI.setProperty('hint', 'visible', false) end
      end)
    end
  end, NETWORK_WAIT_SECONDS)
end

function hideChooser()
  VisualUI.setDocument('')
end

-- The guests: buttons greyed out, and the footer says who is choosing.
function updateWaitingLine()
  if not chooserOpen then return end
  for _, player in ipairs(Player.getPlayers()) do
    if not player.host then
      local seat = {player_color = player.color}
      VisualUI.setProperty('stableBtn', 'enabled', false, seat)
      VisualUI.setProperty('betaBtn', 'enabled', false, seat)
      VisualUI.setProperty('hint', 'text', WAITING, seat)
      VisualUI.setProperty('hint', 'visible', true, seat)
      VisualUI.setProperty('step1', 'visible', false, seat)
      VisualUI.setProperty('step2', 'visible', false, seat)
    end
  end
end

function onPlayerConnect() Wait.frames(updateWaitingLine, 1) end
function onPlayerChangeColor(color)
  Wait.frames(updateWaitingLine, 1)
  relayEvent('onPlayerChangeColor', color)
end

-- The card an event comes from: the card itself or one of its parts.
local function chooserCardOf(event)
  local id = tostring(event.id)
  return id:sub(1, 4) == 'beta' and 'beta' or 'stable'
end

local function lightCard(card, lit)
  VisualUI.setStyle(card .. 'Art', 'opacity', lit and 1 or DIM)
  VisualUI.setProperty(card .. 'Btn', 'selected', lit)
end

function loaderEnter(player, event)
  if player.host and chooserOpen then lightCard(chooserCardOf(event), true) end
end

local pressedCard = nil

function loaderExit(player, event)
  if player.host and chooserOpen then lightCard(chooserCardOf(event), false) end
  pressedCard = nil
end

-- A primary click anywhere on a card: pressed AND released on it. A release
-- alone is no click (measured: a press elsewhere, released over a card,
-- chose it). Its button's own click counts too, and the second one finds
-- the chooser closed.
function loaderCardDown(_, event)
  pressedCard = event.value == 0 and chooserCardOf(event) or nil
end

function loaderCardUp(player, event)
  local card = pressedCard
  pressedCard = nil
  if event.value == 0 and card == chooserCardOf(event) then loaderChoose(player, event) end
end

function loaderChoose(player, event)
  if not player.host or not chooserOpen then return end
  chooserOpen = false
  state.channel = chooserCardOf(event)
  VisualUI.setProperty('stableBtn', 'enabled', false)
  VisualUI.setProperty('betaBtn', 'enabled', false)
  say(player.steam_name .. ' chose ' .. state.channel)
  check()
end

----------------------------------------------------------------------------
-- Getting the version on the table.

-- Installs the release packed in this save.
function installPackage(reason)
  say(reason)
  install(package.manifest, package.brain, package.ui, package.objects)
end

-- Falls back on the packed release when the server cannot help.
local function fallBack(reason)
  if package then
    return installPackage(reason .. ', installing the packed ' .. package.manifest.version)
  end
  say(reason .. ', and no release is packed in this table')
end

-- What the release server answered, per channel, once per load:
-- {done, waiters, failure | packed | files, manifest}.
local prepared = {}

local function settle(entry)
  entry.done = true
  for _, waiter in ipairs(entry.waiters) do waiter(entry) end
  entry.waiters = {}
end

-- Reads which release the channel is on, then that release's manifest:
-- onReady(base, manifest), base being the release's folder.
local function resolveRelease(channel, onReady, onFail)
  local pointer = RELEASES_BASE .. RELEASES[channel]
  WebRequest.get(pointer, function(request)
    if request.is_error then
      return onFail('release server unreachable (' .. tostring(request.error) .. ')')
    end
    local ok, current = pcall(JSON.decode, request.text)
    if not ok or type(current) ~= 'table' or type(current.version) ~= 'string' then
      return onFail('unreadable ' .. RELEASES[channel])
    end
    local base = RELEASES_BASE .. current.version .. '/'
    WebRequest.get(base .. 'manifest.json', function(answer)
      local okM, manifest = pcall(JSON.decode, answer.is_error and '' or answer.text)
      if not okM or type(manifest) ~= 'table' or not manifest.version then
        return onFail('unreadable manifest of ' .. current.version)
      end
      onReady(base, manifest)
    end)
  end)
end

-- Asks the channel for its latest manifest and, unless the packed release
-- is that one, downloads it. Started early by the chooser, finished or
-- joined by check().
function prepare(channel)
  if prepared[channel] then return prepared[channel] end
  local entry = {done = false, waiters = {}}
  prepared[channel] = entry
  resolveRelease(channel, function(base, manifest)
    entry.manifest = manifest
    if package and package.channel == channel and package.manifest.version == manifest.version then
      entry.packed = true
      return settle(entry)
    end
    fetchRelease(base, manifest, function(brain, ui, objects)
      entry.files = {brain, ui, objects}
      settle(entry)
    end, function(reason)
      entry.failure = reason
      settle(entry)
    end)
  end, function(reason)
    entry.failure = reason
    settle(entry)
  end)
  return entry
end

-- Installs the chosen channel's latest release: the packed copy when it is
-- that one, the downloaded files otherwise.
function check()
  local channel = state.channel
  local entry = prepare(channel)
  local function go(e)
    if e.failure then return fallBack(e.failure) end
    if e.packed then
      return installPackage('up to date: ' .. e.manifest.version .. ' (' .. channel .. '), installing the packed copy')
    end
    install(e.manifest, e.files[1], e.files[2], e.files[3])
  end
  if entry.done then go(entry) else table.insert(entry.waiters, go) end
end

-- Fetches every file first and hands them over only when all of them
-- arrived: a half-downloaded release changes nothing.
function fetchRelease(base, manifest, done, failed)
  local names = {manifest.brain, manifest.ui, manifest.objects}
  local texts = {}
  local started = os.clock()
  local function fetch(i)
    if i > #names then
      say(string.format('downloaded %s in %.2f s', manifest.version, os.clock() - started))
      return done(texts[1], texts[2], texts[3])
    end
    WebRequest.get(base .. names[i], function(request)
      if request.is_error then
        return failed('could not download ' .. names[i])
      end
      texts[i] = request.text
      fetch(i + 1)
    end)
  end
  fetch(1)
end

-- Runs one install step, and names it if it fails.
local function step(name, fn)
  local ok, err = pcall(fn)
  if not ok then
    say('FAILED at ' .. name .. ': ' .. tostring(err))
  end
  return ok
end

function install(manifest, brainText, uiText, objectsText)
  clearTable(function() installOnClearTable(manifest, brainText, uiText, objectsText) end)
end

function installOnClearTable(manifest, brainText, uiText, objectsText)
  state.ui = uiText
  state.uiAssets = manifest.uiAssets
  -- The mod's onload expects its UI to be there, as it is on a save load.
  -- On a slow processor the veil's pictures are not ready when its XML goes
  -- up, and TTS does not redraw them when they arrive: the veil came up
  -- without its backdrop or logo (seen on a throttled Mac, 11/11/2026).
  -- So the XML is set once more once it has loaded, before anything of the
  -- mod runs and changes it. The chooser window stays meanwhile: no bare
  -- screen between the click and the veil.
  local function loaded(fn)
    Wait.condition(fn, function() return not UI.loading end, 10, fn)
  end
  setUi(manifest.uiAssets, uiText, function()
    UI.setXml(uiText)
    loaded(function()
      hideChooser()
      step('spawn', function() spawnRelease(manifest, brainText, objectsText) end)
    end)
  end)
end

-- The brain goes first, then the objects in the same frame: that is the
-- order of a save load (the brain's onLoad sees every object, and every
-- object's onLoad sees the brain ready).
function spawnRelease(manifest, brainText, objectsText)
  local started = os.clock()
  local brain = spawnObjectData({data = {
    Name = 'BlockSquare',
    GUID = BRAIN_GUID,
    Nickname = 'Star Wars: Legion',
    Locked = true,
    Transform = {
      posX = BRAIN_POSITION[1], posY = BRAIN_POSITION[2], posZ = BRAIN_POSITION[3],
      rotX = 0, rotY = 0, rotZ = 0, scaleX = 0.1, scaleY = 0.1, scaleZ = 0.1,
    },
    LuaScript = brainText,
    LuaScriptState = manifest.brainState or '',
  }})
  brain.interactable = false
  local guids = {}
  local position = 1
  while true do
    local stop = objectsText:find('\n', position, true)
    local line = objectsText:sub(position, (stop or 0) - 1)
    if line:find('{', 1, true) then
      table.insert(guids, spawnObjectJSON({json = line}).getGUID())
    end
    if not stop then break end
    position = stop + 1
  end
  trustedSpawns[BRAIN_GUID] = true
  for _, guid in ipairs(guids) do trustedSpawns[guid] = true end
  Wait.time(function() trustedSpawns = {} end, 5)
  state.objects = guids
  state.version = manifest.version
  state.channelOfVersion = state.channel
  state.fresh = false
  -- A game in progress does not need the packed copy: saves stay light.
  package = nil
  say(string.format('installed %s (%s): brain + %d objects in %.2f s',
    manifest.version, state.channel, #guids, os.clock() - started))
end

-- Before an install, the table is emptied of the previous release. Only
-- ever on a fresh table or on the host's explicit request.
-- Scripted objects go first: some react to others being destroyed (the
-- list builders recount the cards in their zone), and must be gone before
-- the scriptless zones and pieces they read. destruct() only takes effect
-- at the end of the frame, so each wave waits for the previous one to be
-- really gone. The brain goes with the scriptless wave, after every script
-- that could still call it.
function clearTable(done)
  local brain = getObjectFromGUID(BRAIN_GUID)
  local scripted, rest = {}, {}
  for _, object in ipairs(getObjects()) do
    if object ~= brain and object.getLuaScript() ~= '' then
      table.insert(scripted, object.getGUID())
      object.destruct()
    elseif object ~= brain then
      table.insert(rest, object)
    end
  end
  local function gone()
    for _, guid in ipairs(scripted) do
      if getObjectFromGUID(guid) then return false end
    end
    return true
  end
  local function second()
    if brain then brain.destruct() end
    for _, object in ipairs(rest) do object.destruct() end
    state.objects = {}
    Wait.frames(done, 2)
  end
  Wait.condition(second, gone, 10, second)
end

-- Packs the channel's latest release into this save and empties the
-- table: what is left is the shell and its package, ready for a Workshop
-- upload.
function pack(channel)
  say('packing the latest ' .. channel .. ' release...')
  resolveRelease(channel, function(base, manifest)
    fetchRelease(base, manifest, function(brain, ui, objects)
      clearTable(function()
        package = {channel = channel, manifest = manifest, brain = brain, ui = ui, objects = objects}
        state = {channel = channel, version = nil, fresh = true, objects = {}}
        -- Nothing of the chooser goes into the uploaded save: it comes back
        -- at the subscriber's first load.
        chooserOpen = false
        hideChooser()
        setUi({}, '')
        say('packed ' .. manifest.version .. ' (' .. channel .. '). The table is empty: upload it now with Modding > Workshop Upload.')
      end)
    end, function(reason) say(reason .. ', nothing packed') end)
  end, function(reason) say(reason .. ', nothing packed') end)
end

-- !loader                       what this table runs
-- !loader reinstall             wipe this table and choose a version again
-- !loader pack [stable|beta]    pack a release into this save for the Workshop
function onChat(message, player)
  if message:sub(1, 7) ~= '!loader' then
    return true
  end
  if not player.host then
    return false
  end
  local command = message:sub(9)
  if command == 'reinstall' then
    state.version = nil
    state.fresh = true
    clearTable(showChooser)
  elseif command:sub(1, 4) == 'pack' then
    local channel = command:sub(6)
    pack(RELEASES[channel] and channel or 'stable')
  else
    say('shell ' .. SHELL_VERSION .. ', ' .. tostring(state.version) .. ' (' .. tostring(state.channelOfVersion or state.channel) .. ')'
      .. (package and (', packed ' .. package.manifest.version .. ' (' .. package.channel .. ')') or ''))
  end
  return false
end

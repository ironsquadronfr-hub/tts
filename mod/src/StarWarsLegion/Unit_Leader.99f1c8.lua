require('!/Brain')

require('!/Cohesion')

-- Model mini
function onload()
    if self.getName() ~= "Unit Leader" then
        isAMini = true
        -- The brain stands a tipped leader back up, as every unit mini (see
        -- !/MiniUpright): its collisions must reach it. A registration does
        -- not travel with a save, so it is made at every load.
        self.registerCollisions(false)
        setUp()
    end
end

function setUp()
    templateInfo = Brain().getTable("templateInfo")

    moveState = false
    silhouetteState = false
    locks = {}
    startPosition = nil
    startRotation = nil

    -- A silhouette attached before a save comes back as a phantom: the
    -- attachment is restored but the script state is not, so nothing knows
    -- it is up. Purge them so the whole unit always starts clean.
    pcall(function()
      for _, guid in pairs(miniGUIDs or {}) do
        local mini = getObjectFromGUID(guid)
        if mini then removeAttachmentsNamed(mini, "Silhouette", true) end
      end
    end)

    lockBtnGreen = {0.2, 0.9, 0.05, 0.7}
    lockBtnRed = {0.9, 0.1, 0.05, 0.7}
    -- under the pointer the button fades (a light grey veil, Martin's call)
    lockBtnHover = {0.5, 0.5, 0.5, 0.5}
    lockBtnPress = {0.3, 0.3, 0.3, 0.6}

    if unitName and colorSide then
        unitData = {}
        unitData.commandType = commandType
        unitData.baseSize = baseSize
        unitData.selectedSpeed = selectedSpeed

        local unitCountPos = {}
        unitCountPos.small = {-0.3, 0.2, 0.2}
        unitCountPos.medium = {-0.4, 0.2, 0.5}
        unitCountPos.large = {0,0.2,1}
        unitCountPos.laat = {0,0.2,1.4}
        unitCountPos.huge = {0,0.2,1.6}
        unitCountPos.long = {0,0.2,3}
        -- about 0.4 in from the front edge, as on the other bases: further in,
        -- the number is hidden under the vehicle (placed by eye by Martin)
        unitCountPos.epic = {0,0.2,2.5}
        unitCountPos.snail = {0,0.2,3.4}
        unitIDButtonPos = unitCountPos[unitData.baseSize]

        resetUnitButtons()
    end
end

function resetUnitButtons()
    self.clearButtons()
    -- The buttons are new: the oblong fix has to place them again (an order
    -- token resets every enemy leader's buttons).
    oblongButtonFixScheduled = false
    local data = {click_function = "clearCohesionRuler", function_owner = self, label = unitID, position = unitIDButtonPos , scale = {0.5, 0.5, 0.5}, width = 1, height = 1, font_size = 300, color = {0.7573, 0.7573, 0.7573, 0.01}, font_color = {1, 1, 1, 100}}

    addLockButton()
    self.createButton(data)
    addSilhouetteButton()
end

function calculateButtonZOffset(baseDiameter)
   return ((baseDiameter * 0.5) + 0.1)
end

-- Oblong bases (long, snail) are longer than they are wide, so a Z offset
-- derived from baseRadius puts the SIL and LCK buttons inside the model. The
-- real depth can only be read from the mesh, which is not loaded yet when the
-- buttons are created, so re-place them once it is in. Round bases are left
-- alone, their radius is already correct.
function scheduleOblongButtonFix()
  if oblongButtonFixScheduled then return end
  if not (unitData and (unitData.baseSize == "long" or unitData.baseSize == "snail")) then
    return
  end
  oblongButtonFixScheduled = true
  Wait.time(function()
    if self == nil then return end
    local okB, bounds = pcall(function() return self.getBoundsNormalized() end)
    local okS, scale = pcall(function() return self.getScale() end)
    if not (okB and okS and bounds and scale and scale.z ~= 0) then return end
    local half = (bounds.size.z / scale.z) * 0.5 + 0.15
    for _, btn in ipairs(self.getButtons() or {}) do
      if (btn.label == "SIL" or btn.label == "LCK") and (btn.position.z or 0) < half then
        self.editButton({
          index = btn.index,
          position = {btn.position.x, btn.position.y, half},
        })
      end
    end
  end, 3)
end

function battlefieldButtonTint()
  local gameData = getObjectFromGUID(Brain().getVar("gameDataGUID"))
  return gameData ~= nil and gameData.getTable("battlefieldTint")
      or {r = 0.3, g = 0.3, b = 0.3}
end

function addSilhouetteButton()
  -- A missing game data object must not abort the button rebuild: a leader
  -- left without buttons throws on every later recolor.
  local btnTint = battlefieldButtonTint()
  local buttonOffset = calculateButtonZOffset(templateInfo.baseRadius[unitData.baseSize])
  local btnData = {
    click_function = "toggleSilhouettes",
    function_owner = self,
    label = "SIL",
    tooltip = "Toggle silhouettes on this unit",
    position = {-0.225,0.25, buttonOffset},
    width = 230,
    height = 180,
    font_size = 100,
    color= {btnTint["r"], btnTint["g"], btnTint["b"], 0.7},
    font_color= {1, 1, 1, 100}
  }
  self.createButton(btnData)
  scheduleOblongButtonFix()
end

function addLockButton()
    local buttonOffset = calculateButtonZOffset(templateInfo.baseRadius[unitData.baseSize])
    local lockBtnData = {
        click_function = "toggleLockButton",
        function_owner = self,
        label = "LCK",
        tooltip = "Toggle Physics Lock on this unit",
        position = {0.225, 0.25, buttonOffset},
        width = 230,
        height = 180,
        font_size = 100,
        color = lockBtnGreen,
        -- hover and press a grey veil, the same whether locked or not: under the
        -- pointer TTS keeps showing the hover colour the button had before a
        -- click, so a red or green one showed the old state after the click
        -- until the pointer left (seen by Martin)
        hover_color = lockBtnHover,
        press_color = lockBtnPress,
        font_color= {1, 1, 1, 100}
    }
    self.createButton(lockBtnData)
    updateLockBtnColor()       -- red if it is locked already
    scheduleOblongButtonFix()
end

function updateLockBtnColor()
    -- editButton on an object with no buttons raises a bare object reference
    -- error, and every unit move recolors every leader through the unlock
    -- sweep: a leader whose buttons failed to build once would then throw at
    -- every table event forever.
    local buttons = self.getButtons()
    if buttons == nil or #buttons == 0 then
        return
    end
    -- red also when the mini itself is locked by other means (a flying
    -- vehicle stand stuck locked showed green, seen by Martin)
    local c = (isLocked() or self.getLock()) and lockBtnRed or lockBtnGreen
    -- already this colour: leave it alone (each edit rebuilds the button)
    if lockBtnSameColour(buttons[1].color, c) then
        return
    end
    self.editButton({index = 0, color = c})
end

-- Whether a button colour as TTS gives it back is c ({r, g, b, a}).
function lockBtnSameColour(shown, c)
    if shown == nil then
        return false
    end
    for i, key in ipairs({"r", "g", "b"}) do
        if math.abs((shown[key] or shown[i] or -1) - c[i]) > 0.01 then
            return false
        end
    end
    return true
end

function toggleLockButton()
   -- red (locked one way or another): a click unlocks
   if not isLocked() and not self.getLock() then
      toggleLock("UnitLockButton")
   else
      removeAllLocks()
   end
end

function evaluateLocks()
   local newValue = isLocked()

   for k, guid in pairs(miniGUIDs) do
        local obj = getObjectFromGUID(guid)
        if obj ~= nil then
            obj.locked = newValue
        end
   end
   updateLockBtnColor()
end

function isLocked()
   if locks ~= nil then
      for i, value in pairs(locks) do
         if value == true then
            return true
         end
      end
   end
   return false
end

function tryAddLock(lockName)
   locks[lockName] = true
   evaluateLocks()
end

function tryRemoveLock(lockName)
   locks[lockName] = false
   evaluateLocks()
end

function removeAllLocks()
   if locks ~= nil then
      for key, value in pairs(locks) do
         locks[key] = false
      end
   end
   evaluateLocks()
end

function toggleLock(lockName)
   locks[lockName] = not locks[lockName]
   evaluateLocks()
end

function toggleSilhouettes()
  if silhouetteState then
    clearSilhouette()
  else
    showSilhouette()
  end
end

-- Detaches every attachment from a mini and destroys those with the given
-- name (and the unnamed ones too, if asked), putting the others back.
-- Only the matching attachments are taken off: detaching everything and
-- putting the rest back rebuilt a flying stand's ten pieces at every load,
-- and a detached piece gets a box collider from TTS (measured 26/11).
function removeAttachmentsNamed(obj, name, includeUnnamed)
  local list = obj.getAttachments() or {}
  for i = #list, 1, -1 do                  -- from the end: indexes stay valid
    local a = list[i]
    if a.name == name or (includeUnnamed and (a.name == nil or a.name == "")) then
      local removed = obj.removeAttachment(a.index)
      if removed then removed.destruct() end
    end
  end
end

-- Loops through all minis in the unit and destroys every silhouette on it. A
-- mini can carry more than one: one saved with the game comes back as a
-- phantom attachment (the script state does not survive the save), and
-- raising the silhouettes again stacks a second one on top. Destroying only
-- the first left the other detached with no collider, falling through the
-- world. Silhouettes from older saves carry no name, so unnamed attachments
-- go too; anything else attached is put back.
function clearSilhouette()
  for k, guid in pairs(miniGUIDs) do
    local obj = getObjectFromGUID(guid)

    -- Guard against players who delete their minis!
    if obj then
      -- May be empty: a mid-session reload or state drift can leave nothing
      -- attached with the state still true.
      removeAttachmentsNamed(obj, "Silhouette", true)
    end
  end
  silhouetteState = false
end

-- Removes a spawned aid's colliders once its bundle has loaded, then runs
-- onReady. A dead handle can throw on any access, hence the shielded wait.
function whenLoadedWithoutColliders(obj, onReady)
  Wait.condition(function()
    pcall(function()
      for _, colliderName in ipairs({"MeshCollider", "BoxCollider"}) do
        for _, collider in ipairs(obj.getComponentsInChildren(colliderName) or {}) do
          collider.set("enabled", false)
        end
      end
      if onReady then onReady() end
    end)
  end, function()
    local ok, ready = pcall(function()
      return obj.isDestroyed() or not obj.loading_custom
    end)
    return not ok or ready
  end)
end

-- HEIGHT GUIDE ----------------------------------------------------------------
-- One guide per unit, like cohesion: a grey pillar set down just in front of
-- the unit leader, its foot level with the leader's base. It stays where it
-- was set. Next to a piece of terrain it shows by eye what the unit can climb
-- onto: a dark line at height 1 (6 inches), marked 1 below and 2 above.
-- The button sets the guide again in front of a leader that has moved since,
-- and takes it away from a leader that has not.

local HEIGHT_GUIDE_NAME = "Height Guide"
local HEIGHT_GUIDE_MESH = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/height_guide_v1.obj"
local HEIGHT_GUIDE_TEXTURE = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/height_guide_v1.png"

function toggleHeightGuide()
  if heightGuideGUID ~= nil and not leaderMovedSinceHeightGuide() then
    clearHeightGuide()
  else
    showHeightGuide()
  end
end

-- Where the leader stood when the guide was set, to tell whether it moved.
function leaderMovedSinceHeightGuide()
  if heightGuideFrom == nil then
    return true
  end
  local pos, rotY = self.getPosition(), self.getRotation().y
  local turn = math.abs(rotY - heightGuideFrom.rotY) % 360
  return Vector.distance(pos, heightGuideFrom.pos) > 0.05
    or math.min(turn, 360 - turn) > 1
end

function clearHeightGuide()
  -- The handle can be dead: Global sweeps every "Height Guide" by name at load.
  local pillar = heightGuideGUID and getObjectFromGUID(heightGuideGUID)
  if pillar ~= nil then
    pcall(function() pillar.destruct() end)
  end
  heightGuideGUID = nil
  heightGuideFrom = nil
end

function showHeightGuide()
  clearHeightGuide()
  -- baseRadius holds the base's width in inches, despite its name
  local width = templateInfo.baseRadius[unitData.baseSize] or 1
  -- The minis' models face their object's back: in front of the leader is
  -- along -forward.
  local facing = self.getTransformForward()
  local forward = {x = -facing.x, z = -facing.z}
  local pos = self.getPosition()
  local bounds = self.getBounds()
  local bottom = bounds.center.y - bounds.size.y / 2
  local reach = width / 2 + 0.5
  local pillar = spawnObject({
    type = "Custom_Model",
    position = {pos.x + forward.x * reach, bottom, pos.z + forward.z * reach},
    rotation = {0, self.getRotation().y, 0},
    scale = {1, 1, 1},
  })
  pillar.setCustomObject({
    mesh = HEIGHT_GUIDE_MESH,
    diffuse = HEIGHT_GUIDE_TEXTURE,
    type = 0,
    material = 3,
  })
  pillar.setName(HEIGHT_GUIDE_NAME)
  pillar.setLock(true)
  pillar.use_gravity = false
  -- A guide must not push minis around.
  whenLoadedWithoutColliders(pillar)
  heightGuideGUID = pillar.getGUID()
  heightGuideFrom = {pos = pos, rotY = self.getRotation().y}
end

-- Loops through all minis in the unit
-- Spawns a silhouette at the pos and rot of each one
-- and attaches them using the new attachment feature
function showSilhouette()
  for k, guid in pairs(miniGUIDs) do
    local obj = getObjectFromGUID(guid)

    -- Guard against players who delete their minis!
    if obj then
      local pos = obj.getPosition()
      local rot = obj.getRotation()
      spawnSilhouette(obj, pos, rot)
    end
  end
  silhouetteState = true
end

function spawnSilhouette(obj, pos, rot)
  local scale = templateInfo.baseRadius[unitData.baseSize]
  local height
  local offset = 0.0
  local silhouetteData = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/sihl_metal_v2.unity3d"
  if silhType == "custom" then
    height = silhHeight
    offset = silhOffset
    if unitData.baseSize == "snail" then
      silhouetteData = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/sihl_snail_variant_metal_v2.unity3d"
      scale = 1.0
    end
    if unitData.baseSize == "long" then
      silhouetteData = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/sihl_long_variant_metal_v2.unity3d"
      scale = 1.0
    end
  else
    if unitData.baseSize == "small" then
      height = templateInfo.silhouetteHeight["small"]
    else
      height = templateInfo.silhouetteHeight["notched"]
    end
  end
  if obj ~= nil then
    local objUp = obj.getTransformUp()
    local offsetVector = Vector.new(objUp.x * offset, objUp.y * offset, objUp.z * offset)
    pos = { pos.x + offsetVector.x, pos.y + offsetVector.y, pos.z + offsetVector.z }
  end


  local silhouette = spawnObject({
    type = "Custom_AssetBundle",
    position = pos,
    rotation = rot,
    scale = {scale,height,scale}
  })
  silhouette.setCustomObject({
      assetbundle = silhouetteData,
      material = 3
  })
  silhouette.setColorTint({0.47,0.76,0.8,0.3})
  silhouette.setName("Silhouette")
  -- A silhouette is a visual aid: it must not collide with minis, and it
  -- must never block the line of sight rays. Colliders
  -- only exist once the bundle has loaded, and a dead handle can throw on
  -- any access, hence the shielded wait. Attaching also waits for the load:
  -- attaching a still-loading custom object made the engine throw a bare
  -- object reference error at the parent when the load completed. Locked in
  -- the meantime, so the collider-less bundle cannot fall through the world.
  silhouette.setLock(true)
  silhouette.use_gravity = false
  whenLoadedWithoutColliders(silhouette, function()
    -- The player may have lowered the silhouettes while this one was
    -- still loading: an orphan must die, not float unattached forever.
    if not silhouetteState then
      silhouette.destruct()
    elseif obj ~= nil then
      obj.addAttachment(silhouette)
    end
  end)
  return silhouette
end

function onDropped(player_color)
    checkVelocity()
end

function checkVelocity()
    local hasNonLeaderMinis = #miniGUIDs > 1
    if moveState == true and hasNonLeaderMinis then
        startLuaCoroutine(self, "dropCoroutine")
    end
end

function onPickedUp(player_color)
    clearCohesionRuler()
end

function dropCoroutine()
    while self.getVelocity().y ~= 0 do
        coroutine.yield(0)
    end
    if moveState == true then
        spawnCohesionRuler(self)
    end
    return 1
end


function setStartPos()
  startPosition = self.getPosition()
  startRotation = self.getRotation()
end

function printMovement()
  if startPosition == self.getPosition() and startRotation == self.getRotation() then
    return
  end
  if startPosition ~= nil then
    print(colorSide .. " " .. unitName .. " Moved From")
    print("Position " .. coordToString(startPosition) .. " to " .. coordToString(self.getPosition()))
    print("Rotation " .. coordToString(startRotation) .. " to " .. coordToString(self.getRotation()))
  end
end

function coordToString(coord)
  return "(X:" .. round(coord[1], 2) .. ", Y:" .. round(coord[2], 2) .. ", Z:" .. round(coord[3], 2) .. ")"
end

function round(num, numDecimalPlaces)
  local mult = 10^(numDecimalPlaces or 0)
  return math.floor(num * mult + 0.5) / mult
end

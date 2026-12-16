require('!/Brain')

rangeKey = "poi"

-- The range button's toggle, its ruler and its reorientation come from
-- !/TokenWithRangeRuler; the POI keeps its own button (position, size, tint),
-- its own onLoad and a SIL button, defined below and so taking over.
require('!/TokenWithRangeRuler')

-- Just above the face. Buttons count in the POI's bounds: higher up, on a
-- token 0.08 thick, they hung below it once turned over and the next flip
-- threw it through the table. Both states have their origin on the top
-- face, so the same height suits the new POI and the old one.
BUTTON_HEIGHT = 0.005

function onLoad()
  -- Only tagged objects snap to the POI points on the battlefield.
  self.addTag("POI")
  rangeOn = false
  -- Explicit, like Unit_Leader and BombCarts do: silhouettes are attachments
  -- and never survive a save, so a load always starts with none up.
  silhouetteState = false
  local tint = getObjectFromGUID(Brain().getVar("gameDataGUID")).getTable("battlefieldTint")
  createButton(tint)
  addSilhouetteButton(tint)
end

-- One button that follows the visible face (see reorientButtons).
function createButton(btnTint)
  self.createButton({
    click_function = "toggleRangeRuler",
    function_owner = self,
    label = "R",
    tooltip = "Spawn Range Ruler",
    position = {-0.2, BUTTON_HEIGHT, 1.15},
    rotation = uprightButtonRotation(0),
    width = 230,
    height = 180,
    font_size = 100,
    color= {btnTint["r"], btnTint["g"], btnTint["b"], 0.7},
    font_color= {1, 1, 1, 100}
  })
  registerOrientedButton("R", 0)
end

function addSilhouetteButton(btnTint)
  self.createButton({
    click_function = "toggleSilhouettes",
    function_owner = self,
    label = "SIL",
    tooltip = "Toggle silhouettes on this unit",
    position = {0.2, BUTTON_HEIGHT, 1.15},
    rotation = uprightButtonRotation(0),
    width = 230,
    height = 180,
    font_size = 100,
    color= {btnTint["r"], btnTint["g"], btnTint["b"], 0.7},
    font_color= {1, 1, 1, 100}
  })
  -- It had no rotation at all, so it read mirrored on the back face too.
  registerOrientedButton("SIL", 0)
end

function toggleSilhouettes()
  if silhouetteState then
    clearSilhouette()
  else
    showSilhouette()
  end
end

-- Removes the silhouette attached to the token (its only attachment).
function clearSilhouette()
  -- May be empty: silhouettes are attachments and never survive a save.
  local silToDestroy = self.removeAttachments()[1]
  if silToDestroy then
    silToDestroy.destruct()
  end
  silhouetteState = false
end

-- Attaches a silhouette at the token.
function showSilhouette()
  spawnSilhouette(self.getPosition(), self.getRotation())
  silhouetteState = true
end

-- Spawned with its bundle in its data: spawnObject then setCustomObject
-- opened TTS's import window for the player (measured 9/11/2026).
function spawnSilhouette(pos, rot)
  local silhouette = spawnObjectData({data = {
    Name = "Custom_Assetbundle",
    Transform = {
      posX = pos.x, posY = pos.y, posZ = pos.z,
      rotX = rot.x, rotY = rot.y, rotZ = rot.z,
      scaleX = 2.0, scaleY = 1.0, scaleZ = 2.0,
    },
    ColorDiffuse = {r = 1.0, g = 0.56, b = 0.17, a = 0.3},
    CustomAssetbundle = {
      AssetbundleURL = "https://raw.githubusercontent.com/ironsquadronfr-hub/swl-assets/main/assets/sihl_metal_v2.unity3d",
      AssetbundleSecondaryURL = "",
      MaterialIndex = 3,
      TypeIndex = 0,
    },
  }})
  self.addAttachment(silhouette)
  return silhouette
end

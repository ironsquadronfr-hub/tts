require('!/GameData')

-- Where the map engine places this piece when its map is loaded (see
-- placeTerrain); scripted: it keeps this script once placed.
position = {x = -25.4028015136719, y = 1.44191324710846, z = -14.9005193710327}
rotation = {x = -0.00167207431513816, y = 180.008102416992, z = -1.47594300869969E-05}
scripted = true

board_6x3 = "https://steamusercontent-a.akamaihd.net/ugc/785234780859015647/B98B08E01F9F286630AE190B71A63A3BDD6F3E42/"
board_3x3 = "https://steamusercontent-a.akamaihd.net/ugc/1861690318337394165/88B0AA7DAF539875A19C1A86867E9922F01FBE07/"
board_6x4 = "https://steamusercontent-a.akamaihd.net/ugc/1861690318337395348/1A2942C470A2BF34712B4FFBAA535F4091D8BD7A/"

function onload(save_state)
    urlString = ""

    self.createButton({
        click_function = "setBaseTint", function_owner = self, label = "Set base\ntint color", position = {0.1, 0.300000011920929, 1.3}, scale = {0.5, 0.5, 0.5}, width = 2000, height = 900, font_size = 400, color = {1, 0.9547, 0, 1}, tooltip = "Set base tint color"
    })

    self.createInput({

        input_function = "inputValue", function_owner = self, label = "Battlefield Image URL", position = {3.4, 0.3, -0.2}, scale = {0.5, 0.5, 0.5}, width = 4000, height = 500, font_size = 400, tooltip = "Battlefield Image URL", alignment = 3, value = "Battlefield Image URL"
    })

    self.createButton({
        click_function = "spawn6x3", function_owner = self, label = "Create 6x3", position = {3.4, 0.3, 0.4}, scale = {0.5, 0.5, 0.5}, width = 4000, height = 400, font_size = 300, tooltip = "Create 6x3 board with provided Image"
    })

    self.createButton({
        click_function = "spawn3x3", function_owner = self, label = "Create 3x3", position = {3.4, 0.3, 1.0}, scale = {0.5, 0.5, 0.5}, width = 4000, height = 400, font_size = 300, tooltip = "Create 3x3 board with provided Image"
    })

    self.createButton({
        click_function = "spawn6x4", function_owner = self, label = "Create 6x4", position = {3.4, 0.3, 1.6}, scale = {0.5, 0.5, 0.5}, width = 4000, height = 400, font_size = 300, tooltip = "Create 6x4 board with provided Image"
    })
end

function inputValue(obj, color, urlInput, stillEditing)
    if not stillEditing then
        urlString = urlInput
    end
end

function spawn6x3()
   setBattlefieldImage(board_6x3)
end

function spawn3x3()
   setBattlefieldImage(board_3x3)
end

function spawn6x4()
   setBattlefieldImage(board_6x4)
end

-- The battlefield is looked up at each click: setCustomObject + reload, and
-- the map engine's placeTerrain, both replace it with a new object.
function setBattlefieldImage(targetMesh)
    for _, obj in ipairs(getAllObjects()) do
        if obj.getName() == "BATTLEFIELD" then
            obj.setCustomObject({
                mesh = targetMesh,
                collider = targetMesh,
                diffuse = urlString,
                type = 0,
                material = 3})
            obj.reload()
            return
        end
    end
end

function setBaseTint()
    setBattlefieldTintData(self.getColorTint())
    broadcastToAll("Mini Base tint set!", {1,1,1})
end

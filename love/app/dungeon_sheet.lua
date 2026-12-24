-- A maintainer's picture of a whole dungeon: its rooms, twelve to a page, each as the game shows it without its people.
-- tools/capture_scene.py draws one as the scene dungeon-NAME or dungeon-NAME-PAGE.
local Dungeon = require("love.world.dungeon")
local Diorama = require("love.render.diorama")
local Projection = require("love.render.projection")
local StageGpu = require("love.render.stage_gpu")
local SunShadow = require("love.render.sun_shadow")
local StatusPalette = require("love.render.status_palette")
local WorldMaps = require("love.world.world_maps")

local DungeonSheet = {}

local ACROSS, DOWN, WIDTH, HEIGHT = 4, 3, 480, 400
-- The frame's cells: a room and a little of the dark round it.
local VIEW = { width = 10.6, height = 8.9 }

-- The rooms of a dungeon's page, over the app's own maps and colours.
function DungeonSheet.image(app, filesystem, name, page)
    local dungeon
    for _, found in ipairs(Dungeon.all(filesystem, WorldMaps.DUNGEON_PATH)) do if found.name == name then dungeon = found end end
    assert(dungeon, "no dungeon is called " .. name)
    local canvas = love.graphics.newCanvas(ACROSS * WIDTH, DOWN * HEIGHT)
    local sun = SunShadow.new()
    local first = (page - 1) * ACROSS * DOWN
    assert(dungeon.rooms[first + 1], name .. " has no page " .. page)
    for index = 1, ACROSS * DOWN do
        local room = dungeon.rooms[first + index]
        if room then
            local entry = app.world_maps:entry(room.map)
            local stage = entry.world:stage_at({ x = room.x * 10, z = room.z * 8 })
            local art = entry.room_art_runtime:current()
            local outdoor = app.world_maps:entry(0).room_art_runtime:current()
            local scene = StageGpu.new(stage, art, outdoor)
            scene:dress(art)
            local frame = love.graphics.newCanvas(WIDTH, HEIGHT)
            local scheme, shades = app:colour_scheme(), StatusPalette.BASE.shades
            local focus = Diorama.focus(stage, nil)
            sun:over({ scene }, Projection.new({ x = focus.x, y = 0.55, z = focus.z }, WIDTH, HEIGHT, scene.depth_extent, VIEW), nil, scheme, shades,
                function() end)
            love.graphics.setCanvas({ frame, depth = true })
            local round = scheme:base_ramp()[4]
            love.graphics.clear(round[1] * 0.55, round[2] * 0.55, round[3] * 0.55, 1, true, 1)
            scene:draw(scheme, shades, sun)
            love.graphics.setCanvas(canvas)
            local x, y = (index - 1) % ACROSS * WIDTH, math.floor((index - 1) / ACROSS) * HEIGHT
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(frame, x, y)
            love.graphics.print(string.format("%02x %d,%d", room.map, room.x, room.z), x + 6, y + 4)
            love.graphics.setCanvas()
            scene:release()
        end
    end
    sun:release()
    return canvas:newImageData()
end

return DungeonSheet

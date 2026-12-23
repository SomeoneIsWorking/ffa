-- The live attribute words of one room's tiles, as FFA's scripts have changed them.
local MetatileAttributes = require("love.game.room_metatile_attributes")

local LiveTiles = {}

-- `word_at(tile_x, tile_y)`; `room` defaults to the one the player stands in.
function LiveTiles.words(app, room)
    room = room or app.world:room_position(app.simulation.position)
    return function(tile_x, tile_y)
        return room and (MetatileAttributes.word(app.room_art_runtime:current(), app.map_collision.metatile_attributes,
            room, tile_x, tile_y))
    end
end

return LiveTiles

-- The Mattock's own button (plan 0195): it swings the pack's Mattock at a rock or a secret wall right before the
-- player, whatever is in hand. With nothing to break, or no Mattock, a press does nothing and spends nothing.
local AttackTile = require("love.game.attack_tile")
local LiveTiles = require("love.app.live_tiles")
local Playfield = require("love.game.playfield")

local MattockButton = {}

MattockButton.ITEM = 0x3E
-- attackTile's classes a Mattock breaks: rock, and rock over stairs.
local BREAKS = { [2] = true, [3] = true }
local AHEAD = { north = { 0, -1 }, south = { 0, 1 }, west = { -1, 0 }, east = { 1, 0 } }
-- From the player's feet, in source pixels: to the middle of the tile before it, and to each side of its body.
local REACH, HALF_BODY = 14, 7
-- Scripts 01FA-01FD and where each keeper's wall lies from the room.
local WALLS = { [0x1FA] = { 0, -1 }, [0x1FB] = { 0, 1 }, [0x1FC] = { 1, 0 }, [0x1FD] = { -1, 0 } }
-- A Mattock's reach from the player, and how far to its side.
local WALL_REACH, WALL_SIDE = 2.25, 0.75

function MattockButton.rock_ahead(app)
    local world, position = app.world, app.simulation.position
    local at, way = world:source_pixel_position(position), AHEAD[app.simulation.facing]
    local room = world:room_position(position)
    if not at or not room or not way then return false end
    local word_at = LiveTiles.words(app, room)
    for _, side in ipairs({ -HALF_BODY, HALF_BODY }) do
        local x = at.x + way[1] * REACH + (way[1] == 0 and side or 0)
        local y = at.y - 8 + way[2] * REACH + (way[2] == 0 and side / 2 or 0)
        if x >= 0 and x < 160 and y >= 0 and y < 128 then
            local word = word_at(math.floor(x / 8), math.floor(y / 8))
            if word and BREAKS[AttackTile.class_of(word)] then return true end
        end
    end
    return false
end

-- Whether a secret wall's keeper stands right before the player.
function MattockButton.wall_ahead(app)
    local position, way = app.simulation.position, AHEAD[app.simulation.facing]
    local room = Playfield.room_of(app.world, position)
    if not way or not room or not app.room_npc_lifecycle then return false end
    for _, target in ipairs(app.room_npc_lifecycle:collision_targets()) do
        local wall = target.active ~= false and target.definition and WALLS[target.definition.script_index]
        if wall and wall[1] == way[1] and wall[2] == way[2] then
            local dx, dz = target.position.x - position.x, target.position.z - position.z
            local ahead, aside = dx * way[1] + dz * way[2], math.abs(dx * way[2] + dz * way[1])
            if ahead > 0 and ahead <= WALL_REACH and aside <= WALL_SIDE then return true end
        end
    end
    return false
end

function MattockButton.ready(app)
    return app.inventory:contains_item(MattockButton.ITEM)
        and (MattockButton.rock_ahead(app) or MattockButton.wall_ahead(app))
end

return MattockButton

-- Makes one authored map (a love/world/world_maps.lua entry with its ROM art and collision) the
-- session's world: App's world, props and art handles, and every long-lived owner that walks or probes
-- the world. Startup installs the spawn's map; a room load or a save load to another map installs that
-- map. Area owners (NPCs, chests, stories) are rebuilt by love/app/room_area.lua on every install of an
-- area, so they read the installed map without a rebind of their own.
local AttackObjectCollision = require("love.game.attack_object_tile_collision")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local TileMutation = require("love.game.room_tile_mutation")
local Walkability = require("love.world.walkability")
local Water = require("love.world.water")

local WorldMapInstall = {}

function WorldMapInstall.install(app, entry)
    app.world_map = entry.map
    app.world, app.props, app.prop_collision = entry.world, entry.props, entry.prop_collision
    app.map_collision, app.room_art_runtime = entry.collision, entry.room_art_runtime
    -- The map's rooms come back from the ROM with its gates closed; the entered room is redrawn on activation.
    if entry.collision then
        local installed = TileMutation.install_map(entry.room_art_runtime, entry.collision, entry.world)
        if not installed.ok then error(installed.error) end
    end
    local function attribute(room, tile_x, tile_y)
        return MetatileAttributes.word(entry.room_art_runtime:current(), entry.collision.metatile_attributes,
            room, tile_x, tile_y)
    end
    app.attack_collision = AttackObjectCollision.new(entry.world, entry.prop_collision, entry.collision and {
        attribute = attribute,
        set_tile = function(room, command)
            return TileMutation.apply(entry.room_art_runtime, entry.collision.metatile_attributes, entry.world,
                room, command)
        end })
    app.projectile_runtime:bind_world(entry.world, entry.prop_collision)
    if app.simulation then
        app.simulation:bind_world(entry.world, entry.prop_collision, entry.collision and Water.new(entry.world, attribute))
    end
    if app.shield_contact then
        app.shield_contact:bind_floor_query(Walkability.step_query(entry.world, entry.prop_collision))
    end
end

return WorldMapInstall

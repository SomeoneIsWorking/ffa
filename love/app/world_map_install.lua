-- Makes one authored map (a love/world/world_maps.lua entry with its ROM art and collision) the
-- session's world: App's world, props and art handles, and every long-lived owner that walks or probes
-- the world. Startup installs the spawn's map; a room load or a save load to another map installs that
-- map. Area owners (NPCs, chests, stories) are rebuilt by love/app/room_area.lua on every install of an
-- area, so they read the installed map without a rebind of their own.
local AttackObjectCollision = require("love.game.attack_object_tile_collision")
local Walkability = require("love.world.walkability")

local WorldMapInstall = {}

function WorldMapInstall.install(app, entry)
    app.world_map = entry.map
    app.world, app.props, app.prop_collision = entry.world, entry.props, entry.prop_collision
    app.map_collision, app.room_art_runtime = entry.collision, entry.room_art_runtime
    app.map_art = entry.room_art_runtime and entry.room_art_runtime:current() or nil
    app.attack_collision = AttackObjectCollision.new(entry.world, entry.prop_collision)
    app.projectile_runtime:bind_world(entry.world, entry.prop_collision)
    if app.simulation then app.simulation:bind_world(entry.world, entry.prop_collision) end
    if app.shield_contact then
        app.shield_contact:bind_floor_query(Walkability.step_query(entry.world, entry.prop_collision))
    end
end

return WorldMapInstall

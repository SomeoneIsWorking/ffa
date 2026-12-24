-- Decodes everything a session presents, once, from the authored files and the supplied ROM: the
-- authored world registry (love/world/world_maps.lua) and, per authored map, that map's collision, art
-- and room art runtime, plus the map-independent ROM tables. It installs nothing; love/app.lua and
-- love/app/world_map_install.lua do. With no ROM only the authored world is read, because the ROM
-- picker and the title screen present before a decision exists.

local AttackAssets = require("love.assets.attack")
local HudTiles = require("love.assets.hud_tiles")
local ItemTables = require("love.assets.item_tables")
local VendorInventories = require("love.assets.vendor_inventories")
local MapArt = require("love.assets.map_art")
local MapCollision = require("love.assets.map_collision")
local Npc = require("love.assets.npc")
local NpcMotionTables = require("love.assets.npc_motion_tables")
local Player = require("love.assets.player")
local ProgressionAssets = require("love.assets.progression")
local ProjectileAssets = require("love.assets.projectile")
local RoomArtRuntime = require("love.game.room_art_runtime")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local Land = require("love.world.land")
local Water = require("love.world.water")
local Air = require("love.world.air")
local WorldMaps = require("love.world.world_maps")

local Assets = {}

local function failure(message)
    return { ok = false, error = message }
end

-- Every decoder here indexes the supplied ROM directly, so a short or wrong image can raise rather than
-- return. Turning that into this same failure shape means a caller never needs its own pcall to present
-- the error panel, and a truncation reads as "the ROM is too short" instead of a stack trace.
-- Returns the decoder's value, or nil plus this module's failure shape. Two returns rather than a
-- wrapper, because these decoders already have their own conventions and wrapping them in another
-- `{ok=...}` is how a caller ends up testing `.ok` on a terrain table.
local function guarded(what, decode)
    local ok, result, decode_error = pcall(decode)
    if not ok then return nil, failure(what .. " raised: " .. tostring(result)) end
    if not result then return nil, failure(tostring(decode_error)) end
    return result, nil
end

-- Every decoder here refuses on its own terms and the first refusal wins, so a bad ROM reports the
-- address that failed rather than a nil field three frames later.
-- Each decoder is guarded so a raise becomes this same failure shape, and the first refusal wins: a
-- short or wrong image then reports what could not be decoded instead of a stack trace.
local function decode_rom_assets(rom)
    -- The first refusal wins, so a short or wrong image reports what could not be decoded rather than a
    -- stack trace from whichever decoder happened to index furthest first.
    local poses, poses_error = guarded("the player pose set", function() return Player.decode_pose_set(rom) end)
    if not poses then return nil, poses_error end
    local behavior, behavior_error = guarded("the NPC behaviour table",
        function() return Npc.decode_behavior_table(rom) end)
    if not behavior then return nil, behavior_error end
    local motion, motion_error = guarded("the movement tables", function() return NpcMotionTables.load(rom) end)
    if not motion then return nil, motion_error end
    local projectiles, projectile_error = guarded("the projectile definitions",
        function() return ProjectileAssets.decode_definitions(rom) end)
    if not projectiles then return nil, projectile_error end
    local items, items_error = guarded("the item tables", function() return ItemTables.decode_tables(rom) end)
    if not items then return nil, items_error end
    local thresholds, thresholds_error = guarded("the progression thresholds",
        function() return ProgressionAssets.decode(rom) end)
    if not thresholds then return nil, thresholds_error end
    local attacks, attacks_error = guarded("the attack animations",
        function() return AttackAssets.decode_animation_set(rom) end)
    if not attacks then return nil, attacks_error end
    local hud, hud_error = guarded("the HUD font tiles", function() return HudTiles.decode(rom) end)
    if not hud then return nil, hud_error end
    local vendors, vendors_error = guarded("the vendor inventories", function() return VendorInventories.decode(rom) end)
    if not vendors then return nil, vendors_error end

    return { ok = true, player_poses = poses, behavior_table = behavior.rows,
        projectile_definitions = projectiles.definitions, item_tables = items,
        progression_tables = thresholds, attack_animations = attacks,
        hud_tiles = hud, vendor_inventories = vendors }, nil
end

-- Each authored map's own collision, art and room art runtime, decoded from its ROM header.
local function decode_map_assets(rom, entry)
    local what = string.format("the map-$%02x ", entry.map)
    local collision, collision_error = guarded(what .. "collision table",
        function() return MapCollision.decode(rom, entry.map) end)
    if not collision then return collision_error end
    local art, art_error = guarded(what .. "art table", function() return MapArt.decode(rom, collision) end)
    if not art then return art_error end
    local room_art, room_art_error = guarded(what .. "room art runtime", function() return RoomArtRuntime.new(art) end)
    if not room_art then return room_art_error end
    entry.collision, entry.room_art_runtime = collision, room_art
    entry.water = Water.new(entry.world, function(room, tile_x, tile_y)
        return MetatileAttributes.word(room_art:current(), collision.metatile_attributes, room, tile_x, tile_y)
    end)
    entry.world.media = { [1] = Land.new(entry.world, entry.water), [3] = Air.new(entry.world, entry.water), [5] = entry.water }
    return { ok = true }
end

-- Decode the presentation owners from an explicit filesystem and ROM. Returns the owner table on
-- success or a failure naming what could not be decoded; never a partial table dressed as success.
function Assets.decode(filesystem, rom)
    -- Terrain reads directories, so the seam needs list as well as read and exists. Validating the whole
    -- shape here means a caller gets a named refusal instead of a nil-method crash from deeper down.
    if type(filesystem) ~= "table" or type(filesystem.exists) ~= "function"
        or type(filesystem.read) ~= "function" or type(filesystem.list) ~= "function" then
        return failure("presentation assets need a filesystem seam with read, exists and list")
    end
    local world_maps, world_error = guarded("the authored world",
        function() return WorldMaps.from_filesystem(filesystem) end)
    if not world_maps then return world_error end
    -- No ROM is a legitimate state, not a failure: the ROM picker and the title screen both present
    -- before the player supplies one.
    if not rom then return { ok = true, world_maps = world_maps } end
    local decoded, decode_error = decode_rom_assets(rom)
    if not decoded then return decode_error end
    for _, map in ipairs(world_maps.order) do
        local map_assets = decode_map_assets(rom, world_maps:entry(map))
        if not map_assets.ok then return map_assets end
    end
    decoded.world_maps = world_maps
    return decoded
end

-- The same thing, reading the seam and ROM off an App. It still installs nothing.
function Assets.from_app(app)
    if type(app) ~= "table" then return failure("presentation assets need the app to read from") end
    return Assets.decode(app.filesystem, app.rom_bytes)
end

return Assets
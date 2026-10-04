-- Decodes everything a session presents, once, from the authored files and the supplied ROM.
--
-- This was a 40-line block inside love/app.lua's load, which put nine decoders and the authored-file
-- reads in the same function as lifecycle. Each decoder already owns one thing; what was missing was an
-- owner for the *set*, so the entry point could compose a call instead of restating the list.
--
-- It reads `app.filesystem` and `app.rom_bytes` and returns the owners; it installs nothing. The
-- filesystem seam is the same one App uses, so a test can hand it an in-memory filesystem and decode
-- against a real ROM without a LÖVE host.
--
-- The authored world and props are read even with no ROM, because the title screen and the ROM picker
-- both present before a decision exists; every ROM decode is skipped in that case rather than faked.

local AttackAssets = require("love.assets.attack")
local HudTiles = require("love.assets.hud_tiles")
local ItemTables = require("love.assets.item_tables")
local Map00Art = require("love.assets.map00_art")
local Map00CollisionAssets = require("love.assets.map00_collision")
local Npc = require("love.assets.npc")
local Player = require("love.assets.player")
local ProgressionAssets = require("love.assets.progression")
local ProjectileAssets = require("love.assets.projectile")
local Props = require("love.world.props")
local RoomArtRuntime = require("love.game.room_art_runtime")
local Terrain = require("love.world.terrain")

local Assets = {}

Assets.TERRAIN_PATH = "data/diorama/terrain"
Assets.PROPS_PATH = "data/diorama/native-props.txt"
Assets.VOXEL_PATH = "data/diorama/voxels"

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
    local projectiles, projectile_error = guarded("the projectile definitions",
        function() return ProjectileAssets.decode_definitions(rom) end)
    if not projectiles then return nil, projectile_error end
    local items, items_error = guarded("the item tables", function() return ItemTables.decode_tables(rom) end)
    if not items then return nil, items_error end
    local thresholds, thresholds_error = guarded("the progression thresholds",
        function() return ProgressionAssets.decode(rom) end)
    if not thresholds then return nil, thresholds_error end
    local sword, sword_error = guarded("the sword attack frame",
        function() return AttackAssets.decode_sword_frame(rom) end)
    if not sword then return nil, sword_error end
    local item_frames, item_frames_error = guarded("the item animation set",
        function() return AttackAssets.decode_item_animation_set(rom) end)
    if not item_frames then return nil, item_frames_error end
    local collision, collision_error = guarded("the map-$00 collision table",
        function() return Map00CollisionAssets.decode(rom) end)
    if not collision then return nil, collision_error end
    local art, art_error = guarded("the map-$00 art table",
        function() return Map00Art.decode(rom, collision) end)
    if not art then return nil, art_error end
    local room_art, room_art_error = guarded("the room art runtime", function() return RoomArtRuntime.new(art) end)
    if not room_art then return nil, room_art_error end
    local hud, hud_error = guarded("the HUD font tiles", function() return HudTiles.decode(rom) end)
    if not hud then return nil, hud_error end

    return { ok = true, player_poses = poses, behavior_table = behavior.rows,
        projectile_definitions = projectiles.definitions, item_tables = items,
        progression_tables = thresholds, attack_frame = sword, item_attack_frames = item_frames,
        map_collision = collision, map_art = art, room_art_runtime = room_art, hud_tiles = hud }, nil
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
    local world, world_error = guarded("the authored terrain",
        function() return Terrain.from_filesystem(filesystem, Assets.TERRAIN_PATH) end)
    if not world then return world_error end
    local props = {}
    if filesystem:exists(Assets.PROPS_PATH) then
        local loaded, props_error = guarded("the authored props",
            function() return Props.from_filesystem(filesystem, Assets.PROPS_PATH, Assets.VOXEL_PATH) end)
        if not loaded then return props_error end
        props = loaded
    end
    -- No ROM is a legitimate state, not a failure: the ROM picker and the title screen both present
    -- before the player supplies one.
    if not rom then return { ok = true, world = world, props = props } end
    local decoded, decode_error = decode_rom_assets(rom)
    if not decoded then return decode_error end
    decoded.world, decoded.props = world, props
    return decoded
end

-- The same thing, reading the seam and ROM off an App. It still installs nothing.
function Assets.from_app(app)
    if type(app) ~= "table" then return failure("presentation assets need the app to read from") end
    return Assets.decode(app.filesystem, app.rom_bytes)
end

return Assets
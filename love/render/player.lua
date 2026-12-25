local PlayerAssets = require("love.assets.player")
local PlayerStatus = require("love.game.player_status")
local StatusPalette = require("love.render.status_palette")

local PlayerRender = {}

-- bank01 playerSpritesLoadPlayerSpriteTiles $48fd-$4918 reads the direction's low-nibble bit in a
-- fixed order -- bit 0 east, bit 1 west, bit 2 north, bit 3 south -- and $491a adds the base sprite
-- offset the caller passed.
local DIRECTIONS = { east = 0, west = 1, north = 2, south = 3 }

-- The authoritative wPlayerSpecialFlags byte the pose and input owners branch on. A player with no
-- status owner has no status bits; a status owner that is not the authoritative one is refused
-- rather than treated as "no status".
function PlayerRender.special_flags(player)
    if type(player) ~= "table" then return nil end
    local status = player.status
    if status == nil then return 0 end
    if type(status) ~= "table" or type(status.flags) ~= "number" then return nil end
    return status.flags
end

-- The way the sprite looks: with the sword while the player spins, whatever way it walks.
function PlayerRender.facing(player)
    return type(player) == "table" and (player.attack_facing or player.facing)
end

-- The wPlayerAnimation value bank01 $491a forms: the direction base plus the caller's base sprite
-- offset, with $c0 added while the Moogle bit is set ($496d-$4978). Stone contributes nothing --
-- $4982's `res 4, C` is masked away by $48d0 before the direction chain reads C.
function PlayerRender.animation_index(direction, walking, special_flags)
    local moogle = special_flags ~= nil
        and math.floor(special_flags / PlayerStatus.MOOGLE) % 2 == 1
    return PlayerAssets.animation_index(direction, walking == true, moogle)
end

-- Whether the walk's second picture shows. gameStateNormal 01:49F6 asks 00:0C0C, which reads it off the place: the two
-- change every four pixels of Y + X, and a line of the 8px grid, where the player comes to rest, has the first.
function PlayerRender.mid_step(player)
    if not player.walking then return false end
    local along = (math.floor(player.position.x * 16 + 0.5) + math.floor(player.position.z * 16 + 0.5)) % 8
    return along >= 2 and along < 6
end

function PlayerRender.pose_index(player)
    local direction = DIRECTIONS[PlayerRender.facing(player)]
    if direction == nil then return nil end
    local special_flags = PlayerRender.special_flags(player)
    if special_flags == nil then return nil end
    return PlayerAssets.pose_set_index(
        PlayerRender.animation_index(direction, PlayerRender.mid_step(player), special_flags))
end

function PlayerRender.draw_fallback(simulation, screen_x, screen_y, scale)
    love.graphics.setColor(0.95, 0.89, 0.52, 1)
    love.graphics.circle("fill", screen_x, screen_y - scale * 0.2, math.max(5, scale * 0.22))
    love.graphics.setColor(0.20, 0.10, 0.08, 1)
    love.graphics.circle("line", screen_x, screen_y - scale * 0.2, math.max(5, scale * 0.22))
end

-- A blinking player is drawn from sprite base $30, whose tiles are blank.
function PlayerRender.hidden(player)
    return player.out_of_view == true or player.hurt_hidden == true and player.script_pose == nil
end

function PlayerRender.pose(pose_set, player)
    local index = PlayerRender.pose_index(player)
    if not pose_set or not index then return nil end
    -- A script's lying-down, hurt or minecart pose wins over a hit's (getModifiedPlayerState 01:495D runs last).
    local special = player.script_pose or player.hurt_pose or player.attack_pose
    if special and pose_set.special then
        return pose_set.special[special].poses[DIRECTIONS[PlayerRender.facing(player)] + 1]
    end
    local forms = pose_set.forms
    if forms and player.form and player.form ~= "normal" then
        local form = forms[player.form]
        if not form then return nil end
        return form.poses[index]
    end
    return pose_set.poses[index]
end

-- The decoded Dark palette families bank00 $01f4-$0213 writes, or nil when the pose set carries no
-- decoded palette. The renderer holds no ROM, so provisioning hands it over through the pose set.
function PlayerRender.palette(pose_set)
    return pose_set and pose_set.palette or nil
end

function PlayerRender.dark_active(player)
    if type(player) == "table" and player.status and player.status.is_dark then return player.status:is_dark() end
    local special_flags = PlayerRender.special_flags(player)
    if special_flags == nil then return false end
    return math.floor(special_flags / PlayerStatus.DARK) % 2 == 1
end

-- The OBJ colour table for the live status. bank00 setDarkGraphicEffect $01f4-$0203 writes OBP1 $bf
-- for the player's object surface while Dark is set, and the renderer holds no ROM, so the decoded
-- registers arrive through the pose set the provisioning owner built.
function PlayerRender.colors(pose_set, player)
    return StatusPalette.object_colors(PlayerRender.palette(pose_set), PlayerRender.dark_active(player))
end

return PlayerRender

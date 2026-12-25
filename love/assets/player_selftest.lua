local Player = require("love.assets.player")
local PlayerForm = require("love.game.player_form")
local PlayerRender = require("love.render.player")

local Selftest = {}

local function put_bytes(data, offset, bytes)
    return data:sub(1, offset) .. bytes .. data:sub(offset + #bytes + 1)
end

function Selftest.run()
    local synthetic_rom = string.rep(string.char(0), 0x40000)
    local tile_pattern = string.char(0xFF, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0xFF,
        0xFF, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0xFF)
    for _, tile in ipairs({ 0x9C, 0x9D, 0x9E, 0x9F }) do
        synthetic_rom = put_bytes(synthetic_rom, Player.PLAYER_GRAPHICS_OFFSET + tile * 16, tile_pattern)
    end
    synthetic_rom = put_bytes(synthetic_rom, Player.PLAYER_GRAPHICS_OFFSET + 0x9D * 16, string.rep(string.char(0x80, 0x80), 8))
    synthetic_rom = put_bytes(synthetic_rom, Player.TILE_ORDER_TABLE_OFFSET + 0x100,
        string.char(0x9C, 0x9D, 0x9E, 0x9F))
    synthetic_rom = put_bytes(synthetic_rom, Player.METASPRITE_TABLE_OFFSET, string.char(0x00, 0x00, 0x02))
    local pose = assert(Player.decode_form_pose(synthetic_rom, PlayerForm.CHOCOBO, 0, false))
    assert(pose.tile_order_offset == Player.TILE_ORDER_TABLE_OFFSET + 0x100
        and pose.source_tiles[1] == 0x9C and pose.tiles[1][1] == 1)
    assert(#pose.tiles == 2 and #pose.tiles[1] == 128 and pose.tiles[1][65] == 3 and pose.tiles[1][66] == 0,
        "8x16 OBJs: OAM tile 0's column shows VRAM slot 1 under slot 0, not beside it")
    assert(PlayerRender.pose_index({ facing = "east", walking = false }) == 1
        and PlayerRender.pose_index({ facing = "south", walking = true, position = { x = 0, z = 0.25 } }) == 8)
    -- The legs swing by the place: eight pixels along the grid show the second picture in their middle four.
    for _, axis in ipairs({ "x", "z" }) do
        local steps = {}
        for pixel = 0, 7 do
            local position = { x = 3, z = 5 }
            position[axis] = position[axis] + pixel / 16
            steps[pixel + 1] = PlayerRender.mid_step({ walking = true, position = position }) and "1" or "0"
        end
        assert(table.concat(steps) == "00111100")
    end
    assert(PlayerRender.pose({ forms = { chocobo = { poses = { pose } } } },
        { form = PlayerForm.CHOCOBO, facing = "east", walking = false }) == pose)
    return true
end

return Selftest

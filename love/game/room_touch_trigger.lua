-- An object's script-tile probe: moveObject 00:09C5-0A22 on a move that ends on the 8px grid,
-- prepareTileScriptOrSpikeDamage's probe tiles, and the script half of tileScriptOrSpikeDamage 00:1700. Crossing a
-- metatile edge is the only trigger, so an object standing still on a script tile probes nothing.
local bit = require("bit")

local Touch = {}
Touch.EAST, Touch.WEST, Touch.NORTH, Touch.SOUTH = 0x01, 0x02, 0x04, 0x08
-- Bit 7 of the probe direction marks the tile being left; scripts read it as sIF_TRIGGERED_OFF_BY.
Touch.LEAVING = 0x80
-- Attribute bit 15: the metatile has a script; without it the word's $3000 bits are spike damage.
Touch.SCRIPT_BIT = 0x8000

local function failure(message)
    return { ok = false, error = message }
end

local function byte(value)
    return value % 0x100
end

local function is_source(position)
    return type(position) == "table" and type(position.x) == "number" and type(position.y) == "number"
        and position.x == math.floor(position.x) and position.y == math.floor(position.y)
        and position.x >= 0 and position.x <= 0xFF and position.y >= 0 and position.y <= 0xFF
end

-- $09E8-$0A19 on the moved deltas H (y) and L (x): y decides when it moved, else x; no move, no probe.
function Touch.direction(delta_y, delta_x)
    local h, l = byte(delta_y), byte(delta_x)
    if h ~= 0 then
        local high, bit3 = h - h % 0x10, math.floor(h / 8) % 2 == 1
        if h >= 0x80 then
            return (high ~= 0xF0 and bit3) and Touch.SOUTH or Touch.NORTH
        end
        return (high == 0 or bit3) and Touch.SOUTH or Touch.NORTH
    end
    if l == 0 then return nil end
    return l >= 0x80 and Touch.WEST or Touch.EAST
end

-- FFA's hero stands with the middle on the very edge of a wall to the east or south; ours is stopped one pixel before it, where a
-- walk along that wall would never be on the grid (issue 0271). Both places of a straight move, that pixel made up across it.
local ROOM_WIDE = 160
function Touch.beside_wall(previous, source)
    local function edge(pixel) return pixel % 8 == 7 and pixel + 1 < ROOM_WIDE and pixel + 1 or pixel end
    if not previous or not source then return previous, source end
    if previous.x == source.x and previous.y ~= source.y then
        return { x = edge(previous.x), y = previous.y }, { x = edge(source.x), y = source.y }
    elseif previous.y == source.y and previous.x ~= source.x then
        return { x = previous.x, y = edge(previous.y) }, { x = source.x, y = edge(source.y) }
    end
    return previous, source
end

-- The probes of one move from `previous` to `source` (room-local source pixels, the object's raw OAM
-- anchor), in the guest's order. Each is an 8px tile and the direction byte B handed to the script.
function Touch.probes(previous, source)
    if not is_source(previous) or not is_source(source) then
        return nil, "touch probe positions must be unsigned source bytes"
    end
    -- $09C5: only a move that ends on the 8px grid probes.
    if source.x % 8 ~= 0 or source.y % 8 ~= 0 then return {} end
    local direction = Touch.direction(source.y - previous.y, source.x - previous.x)
    if not direction then return {} end
    -- $1822-$182F: D is the object's lower 8px row, E its left 8px column.
    local d, e = byte(math.floor(source.y / 8) - 1), byte(math.floor(source.x / 8) - 1)
    local function probe(x, y, b) return { x = byte(x), y = byte(y), direction = b } end
    local odd_e = e % 2 == 1
    if direction == Touch.EAST then
        -- $1843: the leading column enters; once aligned, the column behind is left.
        return { odd_e and probe(e + 1, d, Touch.EAST) or probe(e - 1, d, Touch.LEAVING + Touch.EAST) }
    elseif direction == Touch.WEST then
        return { odd_e and probe(e, d, Touch.WEST) or probe(e + 2, d, Touch.LEAVING + Touch.WEST) }
    end
    local list = {}
    local function vertical(column)
        if direction == Touch.NORTH then
            list[#list + 1] = probe(column, d, Touch.NORTH)
            list[#list + 1] = probe(column, d + 1, Touch.LEAVING + Touch.NORTH)
        else
            list[#list + 1] = probe(column, d, Touch.SOUTH)
            list[#list + 1] = probe(column, d - 1, Touch.LEAVING + Touch.SOUTH)
        end
    end
    -- $186B/$1892: the lower row crosses a metatile edge moving north at an odd D, south at an even D;
    -- an object straddling two metatile columns probes both, the right one first.
    local crossing = (direction == Touch.NORTH) == (d % 2 == 1)
    if not crossing then return {} end
    if odd_e then vertical(e + 1) end
    vertical(e)
    return list
end

-- $1711-$1719: the SCRIPT_AT_POS byte, (Y<<4)|X of the probe's unclamped metatile.
function Touch.position_byte(probe)
    local row, column = math.floor(probe.y / 2), math.floor(probe.x / 2)
    return bit.bor((row % 0x10) * 0x10 + math.floor(row / 0x10), column)
end

-- tileScriptOrSpikeDamage for each probe: a script metatile looks its position up in the room's list
-- (love/assets/room_scripts.lua touch_scripts), and the first match runs. runScriptByIndex sets
-- wMainGameStateFlags bit 1, which ends every later probe of the move at $170B.
-- `attribute_at(tile_x, tile_y)` answers the live metatile's attribute word.
function Touch.find(probes, attribute_at, record)
    for _, probe in ipairs(probes) do
        local word, word_error = attribute_at(probe.x, probe.y)
        if not word then return failure(word_error) end
        if word >= Touch.SCRIPT_BIT then
            local position = Touch.position_byte(probe)
            for _, touch in ipairs(record and record.touch_scripts or {}) do
                if touch.position == position then
                    return { ok = true, touch = touch, direction = probe.direction, probe = probe }
                end
            end
        end
    end
    return { ok = true }
end

-- The spike half of tileScriptOrSpikeDamage (00:1746-177D) for one move's probes: a metatile being
-- entered with no script bit, no $4000 bit and a level in its $3000 bits. The first one starts the
-- player's damage timer, which ends the check for the rest. Answers the level, 1-3, or nil.
function Touch.spike_level(probes, attribute_at)
    for _, probe in ipairs(probes) do
        local word, word_error = attribute_at(probe.x, probe.y)
        if not word then return nil, word_error end
        local level = math.floor(word / 0x1000) % 4
        if word < Touch.SCRIPT_BIT and math.floor(word / 0x4000) % 2 == 0 and probe.direction < Touch.LEAVING
            and level > 0 then
            return level
        end
    end
    return nil
end

return Touch

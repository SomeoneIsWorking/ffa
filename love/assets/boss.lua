-- FFA's 21 bosses: bossDataTable 04:4739, 24 bytes a row, and what its pointers lead to. A boss is one head
-- object and the body objects placed around it. Its moves are a tree: a pattern picks one of four keyframe
-- lists and a starting tile, a keyframe holds a list of head actions for a number of passes, and a head
-- action moves the head and names the body objects' places for that step.
local Metasprite = require("love.assets.metasprite")
local Projectile = require("love.assets.projectile")

local Boss = {}

Boss.BANK, Boss.TABLE_CPU_ADDRESS, Boss.ROW_BYTES, Boss.COUNT = 0x04, 0x4739, 24, 21
Boss.OBJECT_LIMIT = 14
-- The four action types in bits 6-7 of an action byte (.headActionTypeJumptable 04:41C5).
Boss.MOVE, Boss.PROJECTILE, Boss.SCRIPT, Boss.TRAIL = 0, 1, 2, 3
Boss.NO_PROJECTILE = 0xFF
-- Only a safety bound on a list with no end.
Boss.MAX_LIST = 512

local function signed_nibble(value)
    return value >= 8 and value - 16 or value
end

-- Reads bank $04 by CPU address.
local function reader(rom)
    local base = Boss.BANK * 0x4000 - 0x4000
    local function byte(address)
        return assert(rom:byte(base + address + 1), string.format("boss data at 04:%04x is outside the ROM", address))
    end
    return byte, function(address) return byte(address) + byte(address + 1) * 0x100 end
end

-- One action byte: bits 0-1 the direction (getBitValue 00:299A), 2-5 the metasprite frame, 6-7 the type.
local function decode_action(value)
    return { direction = 2 ^ (value % 4), frame = math.floor(value / 4) % 16, type = math.floor(value / 64) }
end

local Decoder = {}
Decoder.__index = Decoder

-- The head actions up to $FF: an action byte and a step whose low nibble is y and high nibble x.
function Decoder:actions(address)
    if not self.action_lists[address] then
        local list, at = {}, address
        while self.byte(at) ~= 0xFF do
            assert(#list < Boss.MAX_LIST, string.format("boss action list at 04:%04x has no end", address))
            local action, step = decode_action(self.byte(at)), self.byte(at + 1)
            action.dx, action.dy = signed_nibble(math.floor(step / 16)), signed_nibble(step % 16)
            list[#list + 1], at = action, at + 2
        end
        assert(#list > 0, string.format("boss action list at 04:%04x is empty", address))
        self.action_lists[address] = list
    end
    return self.action_lists[address]
end

-- For each head action, one row of three bytes for every body object: its action, x and y from the head.
function Decoder:bodies(address, body_count, steps)
    local key = address * 0x10000 + body_count * 0x1000 + steps
    if not self.body_lists[key] then
        local rows = {}
        for step = 1, steps do
            local row = {}
            for index = 1, body_count do
                local at = address + ((step - 1) * body_count + index - 1) * 3
                local part = decode_action(self.byte(at))
                part.dx, part.dy = self.byte(at + 1), self.byte(at + 2)
                row[index] = part
            end
            rows[step] = row
        end
        self.body_lists[key] = rows
    end
    return self.body_lists[key]
end

-- Five bytes a keyframe up to $FF: passes, head actions, body places.
function Decoder:keyframes(address, body_count)
    local key = address * 0x10 + body_count
    if not self.keyframe_lists[key] then
        local list, at = {}, address
        while self.byte(at) ~= 0xFF do
            assert(#list < Boss.MAX_LIST, string.format("boss keyframe list at 04:%04x has no end", address))
            local actions = self:actions(self.word(at + 1))
            list[#list + 1] = { passes = self.byte(at), actions = actions,
                bodies = self:bodies(self.word(at + 3), body_count, #actions) }
            at = at + 5
        end
        assert(#list > 0, string.format("boss keyframe list at 04:%04x is empty", address))
        self.keyframe_lists[key] = list
    end
    return self.keyframe_lists[key]
end

-- Ten bytes a pattern up to $FFFF: four keyframe lists, one drawn at random, and the head's starting tile.
function Decoder:patterns(address, body_count)
    local list, at = {}, address
    while self.word(at) ~= 0xFFFF do
        assert(#list < Boss.MAX_LIST, string.format("boss pattern list at 04:%04x has no end", address))
        local choices = {}
        for choice = 0, 3 do choices[choice] = self:keyframes(self.word(at + choice * 2), body_count) end
        list[#list + 1] = { choices = choices, x = (self.byte(at + 8) * 8 + 8) % 0x100,
            y = (self.byte(at + 9) * 8 + 16) % 0x100 }
        at = at + 10
    end
    return list
end

function Boss.decode(rom, boss_id)
    if type(rom) ~= "string" or type(boss_id) ~= "number" or boss_id ~= math.floor(boss_id)
        or boss_id < 0 or boss_id >= Boss.COUNT then
        return nil, "boss " .. tostring(boss_id) .. " is outside the 21-row boss table"
    end
    local byte, word = reader(rom)
    local decoder = setmetatable({ byte = byte, word = word, action_lists = {}, body_lists = {},
        keyframe_lists = {} }, Decoder)
    local row = Boss.TABLE_CPU_ADDRESS + boss_id * Boss.ROW_BYTES
    local object_count = byte(row + 4)
    if object_count < 1 or object_count > Boss.OBJECT_LIMIT then return nil, "boss object count is malformed" end
    local stats = {}
    for index = 1, object_count do
        local at = word(row + 16) + (index - 1) * 8
        stats[index] = { collision_flags = byte(at), immunity_mask = byte(at + 1), weakness_mask = byte(at + 2),
            touch_damage = byte(at + 3), physical_defense = byte(at + 4), magical_defense = byte(at + 5),
            touch_status_effect = byte(at + 6) }
    end
    -- bossLoadTiles 04:4373 loads the row's own tiles and its projectile's, which hold the explosion too.
    local tiles, projectile_type = {}, byte(row + 5)
    if projectile_type ~= Boss.NO_PROJECTILE then
        local loaded, tile_error = Projectile.load_tiles(rom, tiles, projectile_type)
        if not loaded then return nil, tile_error end
    end
    Metasprite.load_tiles(rom, tiles, byte(row + 8), byte(row + 9) * 2, word(row + 10), word(row + 12), byte)
    local metasprites, poses, body_count = word(row + 14), {}, object_count - 1
    return { id = boss_id, speed = byte(row), hp_roll = byte(row + 1), experience = byte(row + 2),
        money = byte(row + 3), object_count = object_count, projectile_type = projectile_type,
        defeat_script_index = word(row + 6), stats = stats,
        attack = decoder:patterns(word(row + 18), body_count),
        entrance = decoder:patterns(word(row + 20), body_count),
        death = decoder:keyframes(word(row + 22), body_count),
        pose = function(frame, direction_index)
            local key = frame * 4 + direction_index
            if poses[key] == nil then 
                poses[key] = Metasprite.pose(tiles, metasprites, frame, direction_index, byte) or false
            end
            return poses[key] or nil
        end }
end

return Boss

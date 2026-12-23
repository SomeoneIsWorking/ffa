-- wRoomClearedStatus ($C400): 64 (map, room) byte pairs, most recent first; map bit 7 = cleared.
local History = {}
History.__index = History
History.ENTRIES = 0x40
History.CLEARED = 0x80
-- 00:21E8: a cleared room found with B >= $3D (the four most recent entries) stays cleared.
History.RECENT_COUNTER = 0x3D

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function History.new()
    local history = setmetatable({ bytes = {} }, History)
    history:clear()
    return history
end

-- clearRoomStatusHistory 00:21B4 fills all $80 bytes with $FF; script $AB calls it.
function History:clear()
    for index = 1, History.ENTRIES * 2 do
        self.bytes[index] = 0xFF
    end
    return { ok = true }
end

-- LoadRoomXY_to_A 00:220E.
function History.room_byte(room_x, room_y)
    return (room_x % 16) * 16 + room_y % 16
end

-- getRoomClearedStatusAndUpdateList 00:21BF: insert at the head, shifting the list down until the
-- room's own older entry is displaced; that entry's map byte (with its cleared bit) becomes the head.
function History:enter(map, room)
    if not is_byte(map) or map >= History.CLEARED or not is_byte(room) then
        return failure("room cleared history requires a map number below $80 and a room byte")
    end
    local bytes = self.bytes
    local carried_map, carried_room = map, room
    for counter = History.ENTRIES, 1, -1 do
        local slot = (History.ENTRIES - counter) * 2 + 1
        local old_map, old_room = bytes[slot], bytes[slot + 1]
        bytes[slot], bytes[slot + 1] = carried_map, carried_room
        carried_map, carried_room = old_map, old_room
        if old_map % History.CLEARED == map and old_room == room then
            bytes[1] = old_map
            if old_map < History.CLEARED then
                return { ok = true, recently_cleared = false }
            end
            if counter >= History.RECENT_COUNTER then
                return { ok = true, recently_cleared = true }
            end
            bytes[1] = old_map - History.CLEARED
            return { ok = true, recently_cleared = false }
        end
    end
    return { ok = true, recently_cleared = false }
end

-- checkRoomVisited 00:21F6: whether the room is among the 64 entries.
function History:contains(map, room)
    local wanted = History.room_byte(room.x, room.z)
    for slot = 1, History.ENTRIES * 2, 2 do
        if self.bytes[slot] % History.CLEARED == map and self.bytes[slot + 1] == wanted then return true end
    end
    return false
end

-- runRoomScriptOnAllEnemiesDefeated 00:24AA sets bit 7 of the head entry's map byte.
function History:mark_cleared()
    if self.bytes[1] < History.CLEARED then
        self.bytes[1] = self.bytes[1] + History.CLEARED
    end
end

function History:snapshot()
    local bytes = {}
    for index, value in ipairs(self.bytes) do
        bytes[index] = value
    end
    return bytes
end

function History:restore(bytes)
    if type(bytes) ~= "table" or #bytes ~= History.ENTRIES * 2 then
        return failure("room cleared history snapshot is malformed")
    end
    for _, value in ipairs(bytes) do
        if not is_byte(value) then return failure("room cleared history snapshot is malformed") end
    end
    self.bytes = {}
    for index, value in ipairs(bytes) do
        self.bytes[index] = value
    end
    return { ok = true }
end

return History

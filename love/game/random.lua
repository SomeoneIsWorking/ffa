local Random = {}
Random.__index = Random

Random.TABLE_OFFSET = 0x2A1E
Random.TABLE_SIZE = 0x100

local function valid_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function Random.from_rom(rom, state0, state1)
    if type(rom) ~= "string" or Random.TABLE_OFFSET + Random.TABLE_SIZE > #rom then
        return nil, string.format("ROM has %d bytes; random table needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, Random.TABLE_OFFSET,
            Random.TABLE_OFFSET + Random.TABLE_SIZE - 1)
    end
    state0 = state0 or 0
    state1 = state1 or 0
    if not valid_byte(state0) or not valid_byte(state1) then
        return nil, "random state requires two unsigned bytes"
    end
    local table = {}
    for index = 0, Random.TABLE_SIZE - 1 do
        table[index] = rom:byte(Random.TABLE_OFFSET + index + 1)
    end
    return setmetatable({ table = table, state0 = state0, state1 = state1 }, Random)
end

function Random:next_byte()
    self.state0 = (self.state0 + 1) % 256
    if self.state1 == self.state0 then
        self.state1 = (self.state1 - 1) % 256
    end
    return (self.table[self.state0] + self.table[self.state1]) % 256
end

return Random

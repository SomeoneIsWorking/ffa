local SpawnState = {}

local function failure(message)
    return { ok = false, error = message }
end

local function byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function SpawnState.create(actor_id, definition, stats, random)
    if not byte(actor_id) or type(definition) ~= "table" or definition.actor_id ~= actor_id
        or type(definition.record_bytes) ~= "string" or #definition.record_bytes ~= 24
        or type(stats) ~= "table" or type(stats.record_bytes) ~= "string"
        or #stats.record_bytes ~= 14 then
        return failure("NPC spawn requires matching 24-byte definition and 14-byte stats")
    end
    if not random or type(random.next_byte) ~= "function" then
        return failure("NPC spawn requires the native FFA random owner")
    end
    local delay_roll = random:next_byte()
    local hp_roll = random:next_byte()
    if not byte(delay_roll) or not byte(hp_roll) then
        return failure("NPC spawn random sequence must return two bytes")
    end
    local base_hp = stats.record_bytes:byte(2)
    local high_nibble = math.floor(hp_roll / 16)
    local hp = high_nibble == 0 and base_hp * 4
        or math.floor(base_hp * (256 - high_nibble) * 4 / 256)
    -- spawnNPC stores the NPC's stat-table pointer in runtime +$10 and the mutable speed in +$2, and
    -- bank03 npcWalkSpeedDefault ($4ffd-$500c) restores +$2 from that row's first byte. The stat row
    -- in hand is therefore the only authority for both, and keeping the decoded default beside the
    -- spawn's own speed is what lets action $0f restore it later.
    local speed = stats.record_bytes:byte(1)
    if not byte(speed) then
        return failure("NPC spawn stat row has no decoded walk speed byte")
    end
    return { ok = true, actor_id = actor_id, collision_flags = definition.collision_byte,
        movement_speed = speed, default_movement_speed = speed,
        behavior_delay = delay_roll % 8 + 1,
        current_hp = hp, delay_roll = delay_roll, hp_roll = hp_roll }
end

return SpawnState

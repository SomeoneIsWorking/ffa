local NpcBehavior = {}

NpcBehavior.PROXIMITY_LIMIT = 0x08
NpcBehavior.BEHAVIOR_ROW_SIZE = 0x20
-- bank03 npcBehaviorTable. npcRunBehavior ($409d) reaches it as the row byte scaled by sixteen plus
-- the column the random byte selected, so the table's own address is the base every row address in
-- this module is measured from.
NpcBehavior.BEHAVIOR_TABLE_ADDRESS = 0x563E

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_word(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

local function selection(behavior_index, selector_offset, distance_x, distance_z, source)
    return {
        behavior_index = behavior_index,
        selector_offset = selector_offset,
        distance_x = distance_x,
        distance_z = distance_z,
        selection_source = source,
    }
end

function NpcBehavior.tick(input, behavior_bytes, behavior_table)
    if type(input) ~= "table" or type(behavior_bytes) ~= "string" or #behavior_bytes ~= 4
        or type(behavior_table) ~= "table" then
        return failure("NPC behavior requires four selector bytes and a decoded behavior table")
    end
    for _, key in ipairs({ "delay_ticks", "movement_speed", "current_behavior", "random_byte",
        "npc_x", "npc_z", "player_x", "player_z", "player_hp", "npc_hp" }) do
        if not is_byte(input[key]) and key ~= "player_hp" and key ~= "npc_hp" then
            return failure("NPC behavior input '" .. key .. "' must be an unsigned byte")
        end
    end
    -- call_03_41fc 03:422C compares getHP with the NPC's runtime +$0C word: both are 16-bit.
    if not is_word(input.player_hp) or not is_word(input.npc_hp) then
        return failure("NPC and player HP must be unsigned 16-bit words")
    end
    if input.selector_path_ready == false then
        return {
            ok = true,
            phase = "upstream_boundary",
            next_delay_ticks = input.movement_speed,
            behavior_index = -1,
            candidate_action = -1,
        }
    end
    if input.delay_ticks ~= 1 then
        return {
            ok = true,
            phase = "waiting",
            next_delay_ticks = (input.delay_ticks - 1) % 256,
            behavior_index = -1,
            candidate_action = -1,
        }
    end
    if input.current_behavior ~= 0 then
        return failure(string.format("expired NPC behavior has current action $%02x", input.current_behavior))
    end
    local distance_x = math.abs(input.player_x - input.npc_x)
    local distance_z = math.abs(input.player_z - input.npc_z)
    local selected
    if distance_x <= NpcBehavior.PROXIMITY_LIMIT then
        selected = selection(behavior_bytes:byte(3), 2, distance_x, distance_z, "x_proximity")
    elseif distance_z <= NpcBehavior.PROXIMITY_LIMIT then
        selected = selection(behavior_bytes:byte(4), 3, distance_x, distance_z, "z_proximity")
    elseif input.player_hp >= input.npc_hp then
        selected = selection(behavior_bytes:byte(1), 0, distance_x, distance_z,
            "player_hp_at_least_npc_hp")
    else
        selected = selection(behavior_bytes:byte(2), 1, distance_x, distance_z,
            "player_hp_below_npc_hp")
    end
    if not is_byte(input.random_byte) then
        return failure("NPC behavior random byte must be unsigned")
    end
    local row = behavior_table[selected.behavior_index]
    if type(row) ~= "string" or #row ~= NpcBehavior.BEHAVIOR_ROW_SIZE then
        return failure(string.format("behavior row $%02x must contain exactly 32 actions",
            selected.behavior_index))
    end
    local column = input.random_byte % 16
    if input.random_byte == column then
        column = column + 16
    end
    selected.ok = true
    selected.phase = "behavior_candidate"
    selected.next_delay_ticks = input.movement_speed
    selected.candidate_action = row:byte(column + 1)
    selected.behavior_table_column = column
    selected.behavior_table_address = NpcBehavior.BEHAVIOR_TABLE_ADDRESS
        + selected.behavior_index * NpcBehavior.BEHAVIOR_ROW_SIZE + column
    return selected
end

-- Every action byte one NPC can select. bank03 $40a7-$40b5 masks the random byte to a column of the
-- row its selector byte names, and adds $10 when the mask already equals the whole byte, so both
-- halves of a row's 32 columns are reachable and the union over the NPC's four selector rows is the
-- complete set of behaviours the guest can hand its dispatch table. Refuses like tick does, with
-- `ok = false` and the reason, rather than reporting a partial set.
function NpcBehavior.candidate_actions(behavior_bytes, behavior_table)
    if type(behavior_bytes) ~= "string" or #behavior_bytes ~= 4
        or type(behavior_table) ~= "table" then
        return failure("NPC candidate actions require four selector bytes and a decoded behavior table")
    end
    local selectors = {}
    for index = 1, 4 do
        local row_index = behavior_bytes:byte(index)
        local row = behavior_table[row_index]
        if type(row) ~= "string" or #row ~= NpcBehavior.BEHAVIOR_ROW_SIZE then
            return failure(string.format(
                "behavior selector %d names row $%02x, which is not a 32-action behavior row",
                index, row_index))
        end
        local actions = {}
        for column = 1, #row do
            actions[#actions + 1] = row:byte(column)
        end
        selectors[#selectors + 1] = {
            selector = index,
            row = row_index,
            address = NpcBehavior.BEHAVIOR_TABLE_ADDRESS
                + row_index * NpcBehavior.BEHAVIOR_ROW_SIZE,
            actions = actions,
        }
    end
    local unique = {}
    for _, selector in ipairs(selectors) do
        for _, action in ipairs(selector.actions) do
            unique[action] = true
        end
    end
    local actions = {}
    for action in pairs(unique) do
        actions[#actions + 1] = action
    end
    table.sort(actions)
    return { ok = true, selectors = selectors, actions = actions }
end

return NpcBehavior

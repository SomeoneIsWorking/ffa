-- Durable/transient split contract for the LÖVE save writers.
--
-- Asserts the guest's four durable blocks and the 123-byte payload exactly, that the excluded
-- transients stay outside the payload's address set, and that love/game/save_codec.lua carries no
-- field whose guest address is one of them. The live guest-vs-LÖVE comparison is
-- tools/check_save_contract_oracle.py; this covers the split on its own.

package.path = "./?.lua;./?/init.lua;" .. package.path

local SaveContract = require("love.oracle.save_contract")

local SaveContractSelftest = {}

local PAYLOAD_BYTES = 123
local TERMINATOR_VALUE = 0xC6
local BLOCK_LENGTHS = { save_header = 49, equipped_block = 50, item_amounts = 16, resume_record = 8 }
local BLOCK_COUNT = 4
local RESUME_ROLES = 8

-- The four exclusions, as the guest writer's own metadata names them.
local EXCLUDED_LABELS = { "rnd_state", "npc_runtime", "projectile_runtime", "will_charge", "will_subpoint" }

local function check(failures, condition, message)
    if not condition then failures[#failures + 1] = message end
    return condition
end

local function in_range(address, base, length)
    return address >= base and address < base + length
end

function SaveContractSelftest.run()
    local failures = {}

    -- The durable payload is the guest's four blocks, in full.
    local durable = SaveContract.durable_addresses()
    check(failures, #durable == PAYLOAD_BYTES,
        "durable payload holds " .. #durable .. " addresses; the guest writes " .. PAYLOAD_BYTES)
    check(failures, SaveContract.PAYLOAD_BYTES == PAYLOAD_BYTES,
        "SaveContract.PAYLOAD_BYTES is " .. tostring(SaveContract.PAYLOAD_BYTES))

    local unique, duplicates = {}, {}
    for _, byte in ipairs(durable) do
        if unique[byte.address] then duplicates[#duplicates + 1] = string.format("0x%04x", byte.address) end
        unique[byte.address] = true
    end
    check(failures, #duplicates == 0, "durable payload repeats " .. table.concat(duplicates, ","))

    local partition = SaveContract.payload_partition()
    check(failures, #partition == BLOCK_COUNT,
        "durable payload partitions into " .. #partition .. " blocks; the guest writes " .. BLOCK_COUNT)
    local total = 0
    for _, block in ipairs(partition) do
        local expected = BLOCK_LENGTHS[block.field]
        check(failures, expected ~= nil, "unknown durable block " .. tostring(block.field))
        check(failures, block.length == expected,
            "block " .. block.field .. " declares " .. block.length .. " bytes; expected "
                .. tostring(expected))
        check(failures, #block.addresses == block.length,
            "block " .. block.field .. " lists " .. #block.addresses .. "/" .. block.length .. " addresses")
        for offset, address in ipairs(block.addresses) do
            total = total + 1
        end
    end
    check(failures, total == PAYLOAD_BYTES,
        "blocks list " .. total .. " addresses in total; the payload is " .. PAYLOAD_BYTES)

    -- Every block's addresses are contiguous from its base, which is what makes the address set a
    -- contract rather than a bag.
    for _, block in ipairs(partition) do
        for offset, address in ipairs(block.addresses) do
            local base = block.addresses[1]
            check(failures, address == base + offset - 1,
                "block " .. block.field .. " address " .. offset .. " is " .. string.format("0x%04x", address)
                    .. "; expected " .. string.format("0x%04x", base + offset - 1))
        end
    end

    -- The resume record is the guest's eight-byte map/room/player/form/music/metatile row.
    local roles = SaveContract.resume_roles()
    check(failures, #roles == RESUME_ROLES,
        "resume record names " .. #roles .. " roles; the guest writes " .. RESUME_ROLES)
    local resume_block
    for _, block in ipairs(partition) do
        if block.field == "resume_record" then resume_block = block end
    end
    check(failures, resume_block ~= nil and #resume_block.addresses == RESUME_ROLES,
        "resume record block is missing or incomplete")

    -- The terminator is the single literal byte outside every block.
    check(failures, SaveContract.TERMINATOR_VALUE == TERMINATOR_VALUE,
        "terminator is " .. tostring(SaveContract.TERMINATOR_VALUE) .. "; the guest writes $c6")

    -- No excluded transient lies inside the payload.
    local excluded = SaveContract.excluded_transients()
    check(failures, #excluded > 0, "no excluded transients are declared")
    local seen_labels = {}
    for _, transient in ipairs(excluded) do
        seen_labels[transient.label] = true
        check(failures, transient.length > 0,
            "excluded transient " .. transient.symbol .. " has a non-positive extent")
        for _, byte in ipairs(durable) do
            check(failures, not in_range(byte.address, transient.base, transient.length),
                "durable address " .. string.format("0x%04x", byte.address) .. " lies inside excluded "
                    .. transient.symbol)
        end
    end
    for _, label in ipairs(EXCLUDED_LABELS) do
        check(failures, seen_labels[label] == true, "no excluded transient covers " .. label)
    end

    -- The four exclusions the guest keeps out of the payload are exactly the ones this project
    -- records: RNG state, NPC runtime, projectile runtime, Will charge and its subpoint.
    local required = { "wRndState0", "wRndState1", "wWillCharge", "wWillChargeSubPoint" }
    local by_symbol = {}
    for _, transient in ipairs(excluded) do by_symbol[transient.symbol] = transient end
    for _, symbol in ipairs(required) do
        check(failures, by_symbol[symbol] ~= nil, "excluded transient " .. symbol .. " is not declared")
    end
    local labels_present = 0
    for _, label in ipairs(EXCLUDED_LABELS) do
        if seen_labels[label] then labels_present = labels_present + 1 end
    end
    check(failures, labels_present == #EXCLUDED_LABELS,
        "only " .. labels_present .. "/" .. #EXCLUDED_LABELS .. " exclusion categories are declared")

    -- Every field the LÖVE writers make durable is either a guest payload address, an adaptation,
    -- a recomputation, or a transient leak. An unclassified field means the table stopped tracking
    -- the codec, which is the failure this differential exists to catch.
    local classified = { durable = 0, adaptation = 0, recomputed_on_load = 0, not_persisted = 0,
        excluded_transient = 0 }
    local durable_fields = SaveContract.durable_fields()
    for _, field in ipairs(durable_fields) do
        local verdict = classified[field.verdict] and field.verdict or nil
        check(failures, verdict ~= nil,
            "LÖVE field " .. field.field .. " has unclassified verdict " .. tostring(field.verdict))
        if verdict then classified[verdict] = classified[verdict] + 1 end
        if field.verdict == "durable" then
            check(failures, unique[field.guest_address] == true,
                "LÖVE field " .. field.field .. " claims guest address "
                    .. string.format("0x%04x", field.guest_address or 0) .. ", which is not durable")
        end
        if field.verdict == "adaptation" or field.verdict == "not_persisted"
            or field.verdict == "recomputed_on_load" then
            check(failures, type(field.note) == "string" and field.note ~= "",
                "LÖVE field " .. field.field .. " is " .. field.verdict .. " without stating why")
        end
    end
    -- Every verdict the product should actually exhibit must be represented. `excluded_transient` and
    -- `recomputed_on_load` are defects or derived fields rather than shapes a correct save has, so
    -- their absence is the point -- asserting they are present would demand the bug this differential
    -- exists to catch.
    for _, verdict in ipairs({ "durable", "adaptation", "not_persisted" }) do
        check(failures, classified[verdict] > 0, "no LÖVE save field has verdict " .. verdict)
    end

    -- Owner gaps are reported by address, never silently dropped.
    local gaps = SaveContract.owner_gaps()
    local gap_seen = {}
    for _, gap in ipairs(gaps) do
        check(failures, unique[gap.address] == true,
            "reported owner gap " .. string.format("0x%04x", gap.address) .. " is not a durable address")
        check(failures, gap.reason ~= nil, "owner gap " .. gap.guest .. " says not why the player loses nothing by it")
        gap_seen[gap.address] = true
    end
    local owned = 0
    for _, byte in ipairs(durable) do
        if byte.save_field ~= nil then
            owned = owned + 1
            check(failures, gap_seen[byte.address] ~= true,
                "address " .. string.format("0x%04x", byte.address) .. " is both owned and a reported gap")
        end
    end
    check(failures, owned + #gaps == PAYLOAD_BYTES,
        "owned (" .. owned .. ") plus owner gaps (" .. #gaps .. ") cover " .. (owned + #gaps)
            .. " of " .. PAYLOAD_BYTES .. " durable bytes")
    check(failures, owned > 0, "no durable byte has a LÖVE owner at all")

    -- Every transient leak is a real excluded transient, and the leak set is reported not hidden.
    local leaks = SaveContract.transient_leaks()
    for _, leak in ipairs(leaks) do
        check(failures, by_symbol[leak.symbol] ~= nil,
            "leaked field " .. leak.field .. " names " .. leak.symbol .. ", which is not excluded")
        check(failures, unique[leak.address] == nil,
            "leaked field " .. leak.field .. " claims durable address "
                .. string.format("0x%04x", leak.address))
        check(failures, type(leak.note) == "string" and leak.note ~= "",
            "leaked field " .. leak.field .. " does not say why the guest excludes it")
    end
    local leak_symbols = {}
    for _, leak in ipairs(leaks) do leak_symbols[leak.symbol] = true end
    -- The four excluded transients must NOT be carried. This is the defect the differential exists
    -- to catch: jp_02_71fb's payload never reaches them, loadSRAMInitGame re-primes wWillCharge and
    -- reseeds the RNG, so persisting any of them would make a LÖVE save disagree with an FFA one.
    for _, symbol in ipairs(required) do
        check(failures, leak_symbols[symbol] == nil,
            "excluded transient " .. symbol .. " is carried by a LÖVE field but the guest excludes it")
    end

    if #failures > 0 then
        for _, message in ipairs(failures) do
            if message ~= "" then io.stderr:write("save contract selftest: " .. message .. "\n") end
        end
        return false
    end
    return true
end

return SaveContractSelftest

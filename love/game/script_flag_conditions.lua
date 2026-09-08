local FlagConditions = {}

local function failure(message)
    return { ok = false, error = message }
end

function FlagConditions.matches(progression, conditions, require_conditions)
    if not progression or not progression.get_script_flag then
        return failure("script flag conditions require the progression owner")
    end
    if type(conditions) ~= "table" or require_conditions and #conditions == 0 then
        return failure(require_conditions and "IfFlags requires at least one condition"
            or "IfFlags conditions must be an array of unsigned bytes")
    end
    for _, condition in ipairs(conditions) do
        if type(condition) ~= "number" or condition ~= math.floor(condition)
            or condition < 0 or condition > 0xFF then
            return failure("IfFlags conditions must be unsigned bytes")
        end
        local flag = condition % 0x80
        local expected = condition < 0x80
        local actual = progression:get_script_flag(flag)
        if not actual.ok then return actual end
        if actual.set ~= expected then
            return { ok = true, matched = false, condition = condition }
        end
    end
    return { ok = true, matched = true }
end

return FlagConditions

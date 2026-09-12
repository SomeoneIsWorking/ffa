local Counts = {}

function Counts.resolve(column, random_byte)
    if type(column) ~= "table" then return { ok = false, error = "room spawn count needs a decoded column" } end
    local minimum, maximum = column.min_count, column.max_count
    if type(minimum) ~= "number" or type(maximum) ~= "number" or minimum < 0
        or maximum < minimum or maximum > 0xFF then
        return { ok = false, error = "room spawn count range is invalid" }
    end
    if minimum == maximum then return { ok = true, count = minimum, consumes_random = false } end
    if type(random_byte) ~= "number" or random_byte ~= math.floor(random_byte)
        or random_byte < 0 or random_byte > 0xFF then
        return { ok = false, error = "variable room spawn count requires one random byte" }
    end
    return { ok = true, count = minimum + math.floor(random_byte * (maximum - minimum + 1) / 256),
        consumes_random = true, random_byte = random_byte }
end

return Counts

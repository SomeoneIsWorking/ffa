local WillCharge = {}
WillCharge.__index = WillCharge
WillCharge.MAX_CHARGE = 0x40
WillCharge.SUBPOINT_THRESHOLD = 0x96

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

function WillCharge.new(initial_charge, initial_subpoint)
    initial_charge, initial_subpoint = initial_charge or 0, initial_subpoint or 0
    if not is_u8(initial_charge) or initial_charge > WillCharge.MAX_CHARGE then initial_charge = 0 end
    if not is_u8(initial_subpoint) then initial_subpoint = 0 end
    return setmetatable({ charge = initial_charge, subpoint = initial_subpoint }, WillCharge)
end

function WillCharge:tick(stat_will)
    if not is_u8(stat_will) then return { ok = false, error = "stat_will must be an unsigned 8-bit value" } end
    self.subpoint = (self.subpoint + stat_will) % 256
    local increased = false
    if self.subpoint >= WillCharge.SUBPOINT_THRESHOLD then
        self.subpoint = self.subpoint - WillCharge.SUBPOINT_THRESHOLD
        self.charge = math.min(self.charge + 1, WillCharge.MAX_CHARGE)
        increased = true
    end
    return { ok = true, charge_increased = increased, charge = self.charge, subpoint = self.subpoint }
end

function WillCharge:consume()
    local consumed = self.charge
    self.charge = 0
    return consumed
end

function WillCharge:fill()
    local previous = self.charge
    self.charge = WillCharge.MAX_CHARGE
    return { ok = true, previous = previous, charge = self.charge }
end

function WillCharge:snapshot()
    return { charge = self.charge, subpoint = self.subpoint }
end

function WillCharge:validate(snapshot)
    if type(snapshot) ~= "table" or not is_u8(snapshot.charge) or snapshot.charge > WillCharge.MAX_CHARGE
        or not is_u8(snapshot.subpoint) then
        return { ok = false, error = "Will snapshot is invalid" }
    end
    return { ok = true }
end

function WillCharge:restore(snapshot)
    local valid = self:validate(snapshot)
    if not valid.ok then return valid end
    self.charge, self.subpoint = snapshot.charge, snapshot.subpoint
    return { ok = true, will = self:snapshot() }
end

return WillCharge

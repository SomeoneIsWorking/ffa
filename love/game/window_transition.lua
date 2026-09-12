local Transition = {}
Transition.__index = Transition
Transition.HIDDEN, Transition.OPENING, Transition.OPEN, Transition.CLOSING =
    "hidden", "opening", "open", "closing"

local function failure(message)
    return { ok = false, error = message }
end

function Transition.new(outer_rows)
    if type(outer_rows) ~= "number" or outer_rows ~= math.floor(outer_rows) or outer_rows <= 0 then
        return nil, "source window transition requires a positive outer row count"
    end
    return setmetatable({ phase = Transition.HIDDEN, outer_rows = outer_rows,
        first_visible_row = 0, visible_row_count = 0, setup_pending = false }, Transition)
end

function Transition:begin_open()
    if self.phase ~= Transition.HIDDEN then return failure("source window can open only from hidden") end
    self.first_visible_row, self.visible_row_count, self.setup_pending = 0, 0, true
    self.phase = Transition.OPENING
    return { ok = true, changed = false, opened = false, closed = false }
end

function Transition:begin_close()
    if self.phase ~= Transition.OPEN then return failure("source window can close only from open") end
    self.setup_pending = true
    self.phase = Transition.CLOSING
    return { ok = true, changed = false, opened = false, closed = false }
end

function Transition:tick()
    if self.phase ~= Transition.OPENING and self.phase ~= Transition.CLOSING then
        return failure("source window has no active row transition")
    end
    if self.setup_pending then
        self.setup_pending = false
        return { ok = true, changed = false, opened = false, closed = false }
    end
    if self.phase == Transition.OPENING then
        self.visible_row_count = self.visible_row_count + 1
        local opened = self.visible_row_count == self.outer_rows
        if opened then self.phase = Transition.OPEN end
        return { ok = true, changed = true, opened = opened, closed = false }
    end
    self.first_visible_row = self.first_visible_row + 1
    self.visible_row_count = self.visible_row_count - 1
    local closed = self.visible_row_count == 0
    if closed then self.phase = Transition.HIDDEN end
    return { ok = true, changed = true, opened = false, closed = closed }
end

function Transition:reset()
    self.phase, self.first_visible_row, self.visible_row_count, self.setup_pending =
        Transition.HIDDEN, 0, 0, false
end

function Transition:is_open()
    return self.phase == Transition.OPEN
end

function Transition:view()
    return { phase = self.phase, first_visible_row = self.first_visible_row,
        visible_row_count = self.visible_row_count, outer_rows = self.outer_rows }
end

return Transition

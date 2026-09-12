local PlayerForm = {}

PlayerForm.NORMAL = "normal"
PlayerForm.CHOCOBO = "chocobo"
PlayerForm.CHOCOBOT = "chocobot"
PlayerForm.CHOCOBOAT = "chocoboat"

local SOURCE_COLLISION_FLAGS = {
    [PlayerForm.NORMAL] = 0x90,
    [PlayerForm.CHOCOBO] = 0xE1,
    [PlayerForm.CHOCOBOT] = 0xF1,
    [PlayerForm.CHOCOBOAT] = 0xF5,
}

function PlayerForm.is_valid(form)
    return SOURCE_COLLISION_FLAGS[form] ~= nil
end

function PlayerForm.source_collision_flags(form)
    return SOURCE_COLLISION_FLAGS[form]
end

function PlayerForm.can_combat(form)
    return form == PlayerForm.NORMAL
end

return PlayerForm

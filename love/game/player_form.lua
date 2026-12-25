local PlayerForm = {}

PlayerForm.NORMAL = "normal"
PlayerForm.CHOCOBO = "chocobo"
PlayerForm.CHOCOBOT = "chocobot"
PlayerForm.CHOCOBOAT = "chocoboat"
-- Only a save knows this one (getPlayerForm 00:017E gives it 4): in play the cart is a pose of the normal form.
PlayerForm.MINECART = "minecart"

-- The player object's collision flags: setPlayerNormalSprite 01:5114 and clearPlayerDamaged 00:0267
-- write $C9; the mounts are 01:5149, 01:5169 and 01:5189.
local SOURCE_COLLISION_FLAGS = {
    [PlayerForm.NORMAL] = 0xC9,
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

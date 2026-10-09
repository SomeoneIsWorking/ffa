-- The session is at a guest location with no authored world (love/app/room_session.lua offstage()):
-- a dark frame naming the guest map and room, so the gap is visible rather than a stale view.
local Offstage = {}

function Offstage.label(location)
    return string.format("Offstage: map $%02X room (%d,%d) has no authored world",
        location.map, location.room.x, location.room.z)
end

function Offstage.draw(location, width, height)
    love.graphics.clear(0.02, 0.02, 0.03, 1)
    love.graphics.setColor(0.75, 0.75, 0.8, 1)
    love.graphics.printf(Offstage.label(location), 32, height * 0.45, width - 64, "center")
end

return Offstage

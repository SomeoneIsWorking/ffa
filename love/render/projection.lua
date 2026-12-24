-- The diorama camera: orthographic, axis-aligned like FFA's own screen, looking north and down at
-- PITCH_DEGREES above the horizon. It is centred on the player; screen x is world x, so a cell's
-- pixels stay square across the frame and FFA's top-down art reads the way the Game Boy drew it.
local Projection = {}
Projection.__index = Projection

Projection.PITCH_DEGREES = 58
-- World units visible across the narrow axis of the frame: a 10x8 room plus a margin of base.
Projection.VIEW_WIDTH, Projection.VIEW_HEIGHT = 15, 10
-- Where the player stands on screen, as a fraction of the height from the top.
Projection.CENTRE_HEIGHT = 0.52

local pitch = math.rad(Projection.PITCH_DEGREES)
local SIN, COS = math.sin(pitch), math.cos(pitch)

-- The camera basis in world space: right is east; up is screen-up; forward points into the frame.
Projection.RIGHT = { 1, 0, 0 }
Projection.UP = { 0, COS, -SIN }
Projection.FORWARD = { 0, -SIN, -COS }
-- The height of an upright surface that covers one unit of screen.
Projection.UPRIGHT = 1 / COS

-- The basis of a camera leaning a little off its place: `lean` is { yaw, pitch } in radians, round the point it looks at.
local function basis(lean)
    if not lean or lean.yaw == 0 and lean.pitch == 0 then return Projection.RIGHT, Projection.UP, Projection.FORWARD end
    local sin, cos = math.sin(pitch + lean.pitch), math.cos(pitch + lean.pitch)
    local across, along = math.sin(lean.yaw), math.cos(lean.yaw)
    return { along, 0, across }, { sin * across, cos, -sin * along }, { cos * across, -sin, -cos * along }
end

-- `toward` is the way to the camera. `view` widens the frame past the player's, for a picture of a whole place: { width, height } in units.
function Projection.new(camera, width, height, depth_extent, view, lean)
    assert(width > 0 and height > 0 and depth_extent > 0)
    local scale = math.min(width / (view and view.width or Projection.VIEW_WIDTH),
        height / (view and view.height or Projection.VIEW_HEIGHT))
    local sx, sy = 2 * scale / width, 2 * scale / height
    local depth = 1 / depth_extent
    local offset_y = 1 - 2 * Projection.CENTRE_HEIGHT
    local right, up, forward = basis(lean)
    local function row(axis, factor, constant)
        return { axis[1] * factor, axis[2] * factor, axis[3] * factor,
            constant - factor * (axis[1] * camera.x + axis[2] * camera.y + axis[3] * camera.z) }
    end
    local matrix = {
        row(right, sx, 0),
        row(up, sy, offset_y),
        row(forward, depth, 0),
        { 0, 0, 0, 1 },
    }
    return setmetatable({ width = width, height = height, scale = scale, matrix = matrix,
        toward = { -forward[1], -forward[2], -forward[3] } }, Projection)
end

-- The same frame for a land moved by `shift`.
function Projection:moved(shift)
    local matrix = {}
    for index, row in ipairs(self.matrix) do
        matrix[index] = { row[1], row[2], row[3], row[4] + row[1] * shift.x + row[2] * shift.y + row[3] * shift.z }
    end
    return setmetatable({ width = self.width, height = self.height, scale = self.scale, matrix = matrix,
        toward = self.toward }, Projection)
end

function Projection:screen(position)
    local x, y, z = position.x, position.y, position.z
    local row_x, row_y = self.matrix[1], self.matrix[2]
    local clip_x = row_x[1] * x + row_x[2] * y + row_x[3] * z + row_x[4]
    local clip_y = row_y[1] * x + row_y[2] * y + row_y[3] * z + row_y[4]
    return (clip_x + 1) * self.width * 0.5, (1 - clip_y) * self.height * 0.5
end

-- Clip-space depth of a position; larger is farther from the camera.
function Projection:depth(position)
    local row = self.matrix[3]
    return row[1] * position.x + row[2] * position.y + row[3] * position.z + row[4]
end

return Projection

-- The diorama's tilt-shift: a sharp band through the player's row, blurring toward the top and
-- bottom of the frame like a macro lens over a miniature. The blur radius per screen row is
-- TiltShift.radius, uploaded as a one-column texture so the shader reads this function's values.
-- It only averages neighbouring scene pixels: no tint, no grade, the band itself is untouched.
local TiltShift = {}
TiltShift.__index = TiltShift

-- Half-height of the sharp band and length of the ramp to full blur, as fractions of the frame
-- height, and the full blur radius in pixels per 720 rows.
TiltShift.BAND, TiltShift.RAMP, TiltShift.MAX_RADIUS = 0.16, 0.3, 5

function TiltShift.radius(row, focus_row, height)
    local distance = math.abs(row - focus_row) / height
    local t = math.min(1, math.max(0, (distance - TiltShift.BAND) / TiltShift.RAMP))
    return TiltShift.MAX_RADIUS * height / 720 * t * t * (3 - 2 * t)
end

local BLUR = [[
extern Image radii;
extern vec2 direction;
extern float max_radius;
const float WEIGHTS[5] = float[](0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216);

vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords)
{
    float radius = Texel(radii, vec2(0.5, uv.y)).r * max_radius;
    vec2 step = direction * radius / 4.0;
    vec4 sum = Texel(scene, uv) * WEIGHTS[0];
    for (int i = 1; i < 5; i++) {
        sum += Texel(scene, uv + step * float(i)) * WEIGHTS[i];
        sum += Texel(scene, uv - step * float(i)) * WEIGHTS[i];
    }
    return sum * color;
}
]]

function TiltShift.new()
    return setmetatable({ shader = love.graphics.newShader(BLUR), width = 0, height = 0 }, TiltShift)
end

function TiltShift:_resize(width, height, focus_row)
    if self.width == width and self.height == height and self.focus_row == focus_row then return end
    self:_release_targets()
    self.scene = love.graphics.newCanvas(width, height)
    self.horizontal = love.graphics.newCanvas(width, height)
    local peak = math.max(TiltShift.radius(0, focus_row, height), TiltShift.radius(height, focus_row, height), 1e-6)
    local data = love.image.newImageData(1, height)
    for row = 0, height - 1 do
        local value = TiltShift.radius(row + 0.5, focus_row, height) / peak
        data:setPixel(0, row, value, value, value, 1)
    end
    self.radii = love.graphics.newImage(data)
    self.radii:setFilter("linear", "linear")
    self.peak, self.width, self.height, self.focus_row = peak, width, height, focus_row
end

-- Runs `draw_scene` into an offscreen target, then blurs it onto the current target.
function TiltShift:draw(width, height, focus_row, draw_scene)
    self:_resize(width, height, focus_row)
    love.graphics.push("all")
    love.graphics.setCanvas({ self.scene, depth = true })
    draw_scene()
    love.graphics.pop()
    self.shader:send("radii", self.radii)
    self.shader:send("max_radius", self.peak)
    love.graphics.push("all")
    love.graphics.setShader(self.shader)
    love.graphics.setCanvas(self.horizontal)
    love.graphics.clear(0, 0, 0, 0)
    self.shader:send("direction", { 1 / width, 0 })
    love.graphics.draw(self.scene)
    love.graphics.setCanvas()
    self.shader:send("direction", { 0, 1 / height })
    love.graphics.setBlendMode("replace")
    love.graphics.draw(self.horizontal)
    love.graphics.pop()
end

function TiltShift:_release_targets()
    for _, name in ipairs({ "scene", "horizontal", "radii" }) do
        if self[name] then self[name]:release() end
        self[name] = nil
    end
end

function TiltShift:release()
    self:_release_targets()
    self.shader:release()
end

return TiltShift

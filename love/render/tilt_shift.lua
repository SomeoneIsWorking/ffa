-- The diorama's tilt-shift: a sharp band through the player's row, blurring toward the top and
-- bottom of the frame like a macro lens over a miniature. The blur radius per screen row is
-- TiltShift.radius, uploaded as a one-column texture so the shader reads this function's values.
-- It only averages neighbouring scene pixels: no tint, no grade, the band itself is untouched.
local Shaders = require("love.render.shaders")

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

-- The blur is worked out on a picture half as wide and high, which is a quarter of the work and looks the same, for what is blurred
-- has no fine detail left. The frame then takes each row from the sharp picture or from that one.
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
-- Below so many pixels of radius the sharp picture still shows through.
local JOIN = [[
extern Image radii;
extern Image blurred;
extern float max_radius;
const float FULL = 2.0;

vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords)
{
    float part = clamp(Texel(radii, vec2(0.5, uv.y)).r * max_radius / FULL, 0.0, 1.0);
    vec3 shown = part >= 1.0 ? Texel(blurred, uv).rgb : part <= 0.0 ? Texel(scene, uv).rgb : mix(Texel(scene, uv).rgb, Texel(blurred, uv).rgb, part);
    return vec4(shown, 1.0) * color;
}
]]

Shaders.later(BLUR)
Shaders.later(JOIN)

function TiltShift.new()
    return setmetatable({ shader = Shaders.of(BLUR), join = Shaders.of(JOIN), width = 0, height = 0 }, TiltShift)
end

function TiltShift:_resize(width, height, focus_row)
    if self.width == width and self.height == height and self.focus_row == focus_row then return end
    self:_release_targets()
    self.scene = love.graphics.newCanvas(width, height)
    self.half_width, self.half_height = math.ceil(width / 2), math.ceil(height / 2)
    self.across, self.blurred = love.graphics.newCanvas(self.half_width, self.half_height), love.graphics.newCanvas(self.half_width, self.half_height)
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

-- Runs `draw_scene` into an offscreen target of `width` by `height`, `focus` of its height being the middle of the sharp band, and
-- draws it over the current target's `full_width` by `full_height`, with its blur if it `blurs`.
function TiltShift:draw(width, height, focus, draw_scene, full_width, full_height, blurs)
    self:_resize(width, height, height * focus)
    love.graphics.push("all")
    love.graphics.setCanvas({ self.scene, depth = true })
    draw_scene()
    love.graphics.pop()
    if blurs then self:_blur() end
    love.graphics.push("all")
    if blurs then
        self.join:send("radii", self.radii)
        self.join:send("max_radius", self.peak)
        self.join:send("blurred", self.blurred)
        love.graphics.setShader(self.join)
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setBlendMode("replace")
    love.graphics.draw(self.scene, 0, 0, 0, full_width / width, full_height / height)
    love.graphics.pop()
end

function TiltShift:_blur()
    local shader = self.shader
    shader:send("radii", self.radii)
    shader:send("max_radius", self.peak)
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setBlendMode("replace")
    love.graphics.setShader(shader)
    love.graphics.setCanvas(self.across)
    love.graphics.clear(0, 0, 0, 1)
    shader:send("direction", { 1 / self.width, 0 })
    love.graphics.draw(self.scene, 0, 0, 0, self.half_width / self.width, self.half_height / self.height)
    love.graphics.setCanvas(self.blurred)
    love.graphics.clear(0, 0, 0, 1)
    shader:send("direction", { 0, 1 / self.height })
    love.graphics.draw(self.across)
    love.graphics.pop()
end

function TiltShift:_release_targets()
    for _, name in ipairs({ "scene", "across", "blurred", "radii" }) do
        if self[name] then self[name]:release() end
        self[name] = nil
    end
end

function TiltShift:release()
    self:_release_targets()
end

return TiltShift

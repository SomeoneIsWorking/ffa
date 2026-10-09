function love.conf(t)
    t.identity = "ffa-love2d"
    t.version = "12.0"
    t.window.title = "Final Fantasy Adventure — LÖVE2D migration"
    t.window.width = 1280
    t.window.height = 720
    t.window.resizable = true
    t.window.vsync = 1
    t.window.depth = true
    -- A hidden run is a maintainer or test run and stays silent.
    t.modules.audio = not love._hidden
end

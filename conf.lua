function love.conf(t)
    t.identity = "ffa-love2d"
    t.version = love._version_major == 12 and "12.0" or "11.5"
    t.window.title = "Final Fantasy Adventure — LÖVE2D migration"
    t.window.width = 1280
    t.window.height = 720
    t.window.resizable = true
    t.window.vsync = 1
    t.window.depth = love._version_major == 12 and true or 24
end

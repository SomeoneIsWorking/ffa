-- The spells, hits and deaths, played before a still camera with the game's own sound (tools/film_teaser.py, docs/plans/0199).
local function shot(name, scene, seconds, width, x, z, prepare)
    local view = { at = 0, width = width, x = x, z = z }
    return { name = name, scene = scene, seconds = seconds, live = true, sharp = true, camera = { view }, prepare = prepare }
end

return {
    shot("fall", "fall-0", 1.8, 9, -1, 0), shot("fire", "spell-5-0", 2, 9, -1.5, 0), shot("ice", "spell-6-0", 2, 9, -1.5, 0),
    shot("lightning", "spell-7-0", 2, 9, -1.5, 0), shot("nuke", "spell-8-0", 2, 9, -1.5, 0), shot("cure", "spell-1-0", 2, 9, -1, 0),
    shot("sleep", "spell-4-0", 2, 9, -1, 0), shot("boss", "bossfall-0-0", 2.6, 10, -2, -1),
}

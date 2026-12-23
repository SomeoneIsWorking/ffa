-- FFA's story as the scripted player walks it, chapter by chapter (third_party/FFA-Disassembly/docs/notes/world-graph.md has
-- the order; the scripts named are the ones each step must set off).
return {
    { name = "the arena: Jackal", play = function(player)
        player:beat("Jackal")
    end },
    { name = "Willy's cell, the arena again, and the way out", play = function(player)
        player:talk()
        player:leave(5, 0, 8, 1, { 0x01, 5, 7 })
        player:walk(player:spot(4, 7, 5, 4))
        player:beat("Jackal")
        player:leave(4, 7, 4, 0, { 0x01, 3, 6 })
    end },
    { name = "past the Dark Lord to the falls", play = function(player)
        player:enter(2, 6)
        player:settle()
        player:say("after the scene at the falls")
        if not player:at(0x00, 5, 6) then player:fail("the fall does not end in the meadow") end
    end },
    { name = "the girl in the woods", play = function(player)
        player:enter(9, 8)
        player:clear()
        player:persuade(1, 3, "the girl comes along")
    end },
    { name = "Bogard, who gives the Mattock", play = function(player)
        player:leave(6, 4, 7, 3, { 0x06, 3, 2 })
        player:persuade(1, 4, "Bogard believes them")
    end },
    { name = "the Mattock and the cave to the east", play = function(player)
        player:travel(3, 1)
        player:open_chest("Mattok")
        player:travel(3, 2)
        player:go_out(0x00, 6, 4)
        player:leave(9, 5, 6, 4, { 0x0D, 0, 5 })
        player:clear_tile(0, 5, 4, 6, "s")
        player:travel(0, 7)
        player:leave(0, 7, 8, 6, { 0x00, 9, 6 })
    end },
    { name = "the Battle Axe", play = function(player)
        player:go(0x02, 0, 0)
        player:afford(150)
        player:buy({ "Key", 1 }, { "Mattok", 1 }, { "Cure", 1 })
        player:equip("Battle")
    end },
    { name = "a night at Kett's: the girl is gone", play = function(player)
        player:go(0x03, 3, 0)
        player:take(3, 0, 4, 2)
        player:expect(1, 5, "the girl vanishes in the night")
    end },
    { name = "the Bronze Key", play = function(player)
        player:travel(4, 1)
        player:go_out(0x00, 10, 9)
        player:go(0x00, 13, 10)
        player:clear()
        player:open_chest("Bronze")
        player:leave(14, 8, 5, 1, { 0x09, 3, 1 })
    end },
    { name = "the Sickle", play = function(player)
        player:go(0x09, 2, 0)
        player:switch(2, 0, 4, 6, 1, 1)
        player:leave(2, 0, 1, 1, { 0x0F, 6, 6 })
        player:leave(6, 6, 7, 5, { 0x0A, 5, 0 })
        player:go(0x0A, 6, 1)
        player:open_chest("Sickle")
        for _, tile_x in ipairs({ 3, 2 }) do player:clear_tile(6, 1, tile_x, 3, "z", "Sickle") end
        player:go(0x0A, 5, 0)
        player:leave(5, 0, 1, 1, { 0x0F, 6, 6 })
        player:leave(6, 6, 2, 1, { 0x09, 2, 0 })
    end },
    { name = "down the marsh cave", play = function(player)
        for _, room in ipairs({ { 2, 2 }, { 1, 2 }, { 0, 2 }, { 0, 1 } }) do player:go(0x09, unpack(room)) end
        player:clear_tile(0, 1, 4, 2, "z", "Sickle")
        for _, room in ipairs({ { 0, 0 }, { 1, 0 } }) do player:go(0x09, unpack(room)) end
        player:clear_tile(1, 0, 8, 1, "s")
        player:leave(1, 0, 8, 1, { 0x0F, 5, 6 })
        player:go(0x0A, 4, 0)
    end },
    { name = "the Mirror", play = function(player)
        player:go(0x0A, 4, 1)
        player:clear()
        player:take(4, 1, 5, 1, function() return player:flag(0x0F, 0) end)
        for _, tile_y in ipairs({ 1, 6 }) do player:clear_tile(4, 1, 6, tile_y, "s") end
        player:switch(4, 1, 5, 6, 8, 6)
        player:leave(4, 1, 8, 6, { 0x0F, 6, 7 })
        player:enter(7, 7)
        player:clear()
        player:open_chest()
        player:open_chest("Mirror")
        player:expect(9, 0, "the Mirror is found")
    end },
    { name = "the Mirror shows what the doorman is", play = function(player)
        player:go(0x02, 0, 0)
        player:buy({ "Key", 3 }, { "Mattok", 2 })
        player:go(0x03, 4, 1)
        player:equip("Mirror")
        player:talk()
        player:clear()
        player:expect(4, 4, "the way into Kett's is open")
    end },
    { name = "the Chain", play = function(player)
        player:go(0x02, 6, 2)
        player:clear_tile(6, 2, 3, 3, "s")
        player:switch(6, 2, 4, 3, 8, 6)
        player:go(0x03, 7, 0)
        player:clear()
        player:open_chest("Chain")
        player:chain(7, 0, 5, 4, "right")
    end },
    { name = "over the roof of Kett's", play = function(player)
        player:go(0x02, 6, 2)
        player:leave(6, 2, 8, 1, { 0x01, 2, 3 })
        player:chain(1, 3, 6, 2, "left")
        player:leave(0, 3, 1, 7, { 0x02, 2, 2 })
        player:go(0x02, 2, 0)
        player:clear()
        player:fail("look")
    end },
}

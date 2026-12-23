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
        player:buy({ "Key", 1 }, { "Cure", 1 })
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
    { name = "the Mirror", play = function(player)
        player:travel(2, 0)
        player:clear()
        player:walk(player:spot(2, 0, 4, 6))
        player:leave(2, 0, 1, 1, { 0x0F, 6, 6 })
        player:go(0x0F, 7, 7)
        player:clear()
        player:open_chest()
        player:open_chest("Mirror")
        player:expect(9, 0, "the Mirror is found")
    end },
}

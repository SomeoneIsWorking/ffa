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
}

-- FFA's story as the scripted player walks it, chapter by chapter (third_party/FFA-Disassembly/docs/notes/world-graph.md has
-- the order; the scripts named are the ones each step must set off).
local chapters = {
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
        player:open_chest("Bronze", "item")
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
        -- The tiles over the way out shut it; a plate on the floor opens it again. Along the near wall no foot touches them.
        if not player:is_open(7, 0, 4, 6) then player:switch(7, 0, 2, 4, 4, 6) end
        player:walk({ x = 70 + (player:here_x() < 5 and 2.5 or 7.5), z = 7 }, 0.3)
        player:walk({ x = 75, z = 7 }, 0.3)
        player:go(0x02, 6, 2)
        player:leave(6, 2, 8, 1, { 0x01, 2, 3 })
        player:chain(1, 3, 6, 2, "left")
        player:leave(0, 3, 1, 7, { 0x02, 2, 2 })
        player:within(0x03, 2, 0, function()
            if not player:is_open(2, 0, 8, 6) then player:clear_tile(2, 0, 8, 6, "s") end
        end, function()
            -- The stairs lead back into a room without its statue; the next room's door brings it again.
            if player:at(0x02, 2, 0) then player:go(0x02, 3, 0) end
            player:go(0x02, 2, 0)
            player.placed = nil
            player:push(2, 0, 4, 3)
            player:leave(2, 0, 8, 1, { 0x03, 2, 0 })
        end)
        player:leave(2, 0, 8, 6, { 0x05, 2, 0 })
    end },
    { name = "the girl in the casket", play = function(player)
        player:go(0x05, 3, 1)
        player:clear()
        player:persuade(1, 6, "the girl is free")
    end },
    { name = "Vampire Lee", play = function(player)
        player:go(0x01, 0, 3)
        player:chain(1, 3, 3, 4, "right")
        player:go(0x03, 4, 1)
        player:beat("Vampire")
        player:expect(4, 5, "the way to Wendel")
    end },
    { name = "Wendel", play = function(player)
        -- Through the marsh's plants, and over the river by the post on its far bank.
        player:go(0x00, 12, 10)
        player:clear_tile(12, 10, 7, 6, "z", "Sickle")
        player:go(0x00, 11, 10)
        player:chain(11, 10, 6, 1, "left")
        player:go(0x0E, 1, 7)
        player:go(0x04, 6, 2)
        player:settle()
        player:expect(2, 0, "Cibba shows the hero what the pendant holds")
        player:travel(6, 3)
        player:go_out(0x01, 1, 5)
        -- The town's gate runs the airship's story and ends beside Cibba again.
        player:go(0x0E, 1, 7)
        player:take(1, 7, 5, 7)
        player:expect(2, 1, "Julius takes the girl")
        player:travel(6, 3)
        player:go_out(0x01, 1, 5)
    end },
    { name = "the dwarfs' cave", play = function(player)
        player:go(0x0E, 0, 6)
        player:leave(0, 6, 7, 4, { 0x02, 0, 1 })
        player:buy({ "Iron", 1, 185 }, { "Iron", 1, 140 }, { "Iron", 1, 315 })
        player:dress()
        player:go_out(0x0E, 0, 6)
        -- Through the fir wood to the west, and by its chain posts to the south coast and back, whose shop sells oil for the dwarfs' cart.
        player:go(0x00, 11, 13)
        player:cut_way("Battle", { { 117, 107 }, { 116, 107 } })
        player:go(0x00, 9, 13)
        player:chain(9, 13, 3, 4, "down")
        player:go(0x00, 10, 15)
        player:leave(10, 15, 2, 2, { 0x02, 0, 0 })
        player:buy({ "Oil", 1, 500 }, { "Mattok", 4, 60 }, { "Key", 4 })
        player:go_out(0x00, 10, 15)
        player:chain(10, 14, 5, 6, "up")
        -- Out of the wood north to the dwarfs' cave.
        player:go(0x00, 10, 12)
        player:cut_way("Battle", { { 103, 98 }, { 103, 97 }, { 105, 94 }, { 106, 94 }, { 106, 93 }, { 107, 93 }, { 107, 92 },
            { 105, 91 }, { 104, 91 }, { 104, 90 }, { 104, 89 }, { 103, 89 } })
        player:go(0x0A, 5, 5)
    end },
    { name = "Silver with Watts", play = function(player)
        player:equip("Oil")
        player:cross(player:side(2))
        player:ride_to(0, 7, "Battle", { { 2, 6, 0.9, 1.6, 6, 3, "up" }, { 2, 7, 5.9, 6.6, 6, 5, "up" } })
        player:expect(0xA, 3, "Watts comes along")
        player:go(0x01, 0, 5)
        player:beat("Megapede")
        player:expect(4, 6, "the Megapede is beaten")
        player:open_chest()
        player:expect(2, 4, "the Silver is found")
    end },
    { name = "through Gaia's mouth to Bogard", play = function(player)
        -- Back through the fir wood, to Watts' own cave on its south side.
        player:cut_way("Battle", { { 103, 89 }, { 104, 89 }, { 104, 90 }, { 104, 91 }, { 105, 91 }, { 107, 92 }, { 107, 93 },
            { 106, 93 }, { 106, 94 }, { 105, 94 }, { 103, 97 }, { 103, 98 } })
        player:go(0x0A, 6, 7)
        player:buy({ "Silver", 1, 700 }, { "Silver", 1, 562 })
        player:dress()
        player:equip("Silver", 5) -- the sword; armour and shield share its name
        -- Two plates, and the second one trodden on opens the south door.
        player:go(0x0A, 0, 4)
        player:tread(0, 4, 2, 4, 0xF, 0, true)
        player:tread(0, 4, 7, 4, 0xF, 0, false)
        player:go(0x0A, 0, 5)
        player:leave(0, 5, 8, 6, { 0x00, 8, 13 })
        player:expect(0xA, 4, "Bogard comes along")
    end },
    { name = "Glaive's airship", play = function(player)
        -- West through the fir wood, over the river and up the cliff by the posts, and along the ledge to the hangar.
        player:cut_way("Battle", { { 82, 115 }, { 82, 116 }, { 71, 101 }, { 75, 85 }, { 76, 85 }, { 77, 85 } })
        player:chain(8, 10, 1, 4, "right")
        player:chain(9, 9, 5, 5, "up")
        player:chain(7, 9, 9, 5, "left")
        player:equip("Silver", 5)
        player:go(0x0E, 6, 2)
        player:go(0x04, 2, 4)
    end },
    { name = "the girl behind the door", play = function(player)
        player:persuade(2, 6, "the girl is behind the locked door")
        player:go(0x0E, 4, 2)
        player:talk()
        if not player:at(0x04, 0, 0) then player:fail("the window does not end the airship's story") end
        player:say("down from the sky")
    end },
    { name = "the egg", play = function(player)
        player:go_out(0x0E, 5, 3)
        player:go(0x00, 6, 7)
        player:chain(6, 7, 1, 5, "right")
        player:talk()
        player:expect(3, 1, "the Chocobo is out of its egg")
    end },
    { name = "Medusa", play = function(player)
        player:chain(6, 7, 3, 2, "left")
        player:equip("Silver", 5)
        -- An eight walked round the two palms opens the desert's cave.
        player:go(0x00, 2, 12)
        player:tread(2, 12, 6, 3, 0xF, 0, true)
        player:tread(2, 12, 8, 3, 0xF, 1, true)
        player:tread(2, 12, 6, 3, 0xF, 2, true)
        player:switch(2, 12, 4, 3, 7, 1)
        player:go(0x08, 5, 4)
        player:expect(0xA, 5, "Amanda comes along")
        -- By a secret wall to the south, round to the plate that opens the way to the Ice spell.
        player:go(0x08, 5, 5)
        player:go(0x08, 1, 3)
        player:tread_door(1, 3, 1, 5, 1, { 3, 6 })
        player:walk(player:spot(1, 3, 3, 6)) -- off by the south: the plate to the north shuts the door again
        player:go(0x08, 2, 3)
        player:clear()
        player:open_chest("Ice")
        -- One door is held open by a statue on its plate, the next by a snowman.
        player:go(0x08, 2, 6)
        player:tries(6, function()
            player:push(2, 6, 1, 1)
            player:go(0x08, 2, 5)
            player:hold_down(2, 5, 1, 1, { player:spot(2, 5, 4, 2), player:spot(2, 5, 4, 5) })
                if not player:door_open(3) then player:fail("the plate of (2,5) is lost") end
        end, function() player:go(0x08, 1, 3) player:go(0x08, 2, 6) end) -- far enough for the room to fill again
        player:go(0x08, 2, 4)
        player:go(0x01, 3, 0)
        player:beat("Medusa")
        player:expect(4, 7, "Medusa is beaten")
        player:settle()
        player:clear()
        player:expect(3, 4, "Amanda is no Medusa")
        player:talk()
        player:expect(6, 5, "Amanda's tears are in the pack")
    end },
    { name = "Lester and Davias", play = function(player)
        player:go(0x02, 5, 5)
        player:equip("Amanda")
        player:persuade(3, 5, "Lester is no parrot any more")
        -- A lap round the pillar, over its plates, shows the stairs.
        player:go(0x02, 2, 4)
        player:tread(2, 4, 6, 4, 0xF, 0, true)
        player:tread(2, 4, 5, 2, 0xF, 1, true)
        player:tread(2, 4, 3, 3, 0xF, 2, true)
        player:switch(2, 4, 4, 5, 8, 6)
        player:go(0x0F, 1, 5)
        player:beat("Davias")
        player:expect(5, 0, "the harp clears the gas")
    end },
}

for _, chapter in ipairs(require("tools.story.chapters_after_davias")) do chapters[#chapters + 1] = chapter end

return chapters

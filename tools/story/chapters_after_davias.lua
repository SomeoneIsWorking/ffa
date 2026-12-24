-- The route from Davias' tower to The End (tools/story/chapters.lua).
return {
    { name = "the Metal Crab", play = function(player)
        -- Under the mountains, past the crab, to the meadows the vines hang from.
        player:go(0x00, 3, 7)
        player:cut_way("Battle", { { 35, 54 }, { 36, 54 }, { 37, 54 } })
        player:go(0x0D, 6, 7)
        player:cut_way("Battle", { { 67, 59 } })
        player:go(0x0D, 5, 6)
        player:cut_way("Battle", { { 57, 52 }, { 55, 53 }, { 54, 53 }, { 52, 51 } })
        player:go(0x0D, 3, 7)
        player:equip("Silver", 5)
        player:beat("Metal Crab")
        player:expect(2, 3, "the Metal Crab is beaten")
        player:go(0x00, 1, 2)
        player:cut_way("Battle", { { 33, 18 } })
        player:go(0x00, 4, 0)
    end },
    { name = "the Cyclops", play = function(player)
        -- The far side of the desert's cave: its corridor has no end but to the north, and a door opens when a statue leaves its plate.
        player:cut_way("Battle", { { 47, 11 } })
        player:go(0x08, 0, 3)
        player:go(0x08, 2, 2)
        player:tries(4, function()
            player:go(0x08, 1, 1)
            if player:door_open(3) then return end
            player:clear()
            player:push(1, 1, 1, 2)
        end, function()
            if player:door_open(3) then return end
            player:go(0x08, 2, 2) -- the statues stand in their places again for one who comes back
        end)
        player:go(0x08, 1, 0)
        player:go(0x08, 3, 0)
        player:cut_way("Battle", { { 36, 3 } })
        player:go(0x01, 4, 4)
        player:equip("Silver", 5)
        player:beat("Cyclops")
        player:expect(5, 1, "the Cyclops is beaten")
        player:open_chest("Star")
    end },
    { name = "Golem", play = function(player)
        -- Back through the cave to its corridor's north; nothing but the Star hurts the Golem.
        player:go(0x08, 3, 0)
        player:cut_way("Battle", { { 36, 3 } })
        player:go(0x08, 0, 2)
        player:equip("Star")
        player:go(0x08, 0, 1)
        player:beat("Golem")
        player:expect(5, 3, "the Golem is beaten")
        player:go(0x0F, 6, 5)
    end },
    { name = "round Glaive", play = function(player)
        -- Out over the great fall where the story began, and round the castle's front to its backyard.
        player:go(0x01, 2, 6)
        player:go(0x01, 4, 6)
        player:go(0x01, 4, 5)
        player:cut_way("Battle", { { 32, 45 }, { 31, 45 }, { 31, 46 } })
        player:go(0x0F, 0, 4)
        player:go(0x0F, 6, 4)
        player:equip("Silver", 5)
        player:go(0x0F, 5, 4)
        player:beat("Chimera")
        player:expect(5, 2, "the Chimera is beaten")
        player:go(0x05, 7, 0)
        player:go(0x0F, 3, 1)
        player:go(0x04, 0, 4)
    end },
    { name = "the Dark Lord", play = function(player)
        -- By the posts among the statues to the plate that shows the stairs, and back.
        player:go(0x04, 0, 2)
        player:chain(0, 2, 8, 1, "left")
        player:chain(0, 2, 5, 4, "left")
        player:switch(0, 2, 2, 3, 8, 6)
        player:chain(0, 2, 2, 6, "right")
        player:go(0x05, 0, 2)
        player:go(0x05, 0, 3)
        player:tries(8, function()
            player:go(0x04, 3, 2)
            local places = { player:spot(3, 2, 1, 4), player:spot(3, 2, 8, 2) }
            player:hold_down(3, 2, 2, 6, places)
            player:hold_down(3, 2, 2, 1, places)
            -- The first may have been pushed off again while the second was made.
            player:expect(0xF, 0, "both plates are held down")
            player:expect(0xF, 1, "and the stairs show")
        end, function() player:go(0x06, 4, 2) end) -- four rooms away, or its monsters are not back
        player:go(0x01, 1, 4)
        player:clear()
        player:expect(5, 4, "the Dark Lord is beaten")
    end },
    { name = "Julius at the fall", play = function(player)
        player:take(1, 4, 8, 7)
        player:go(0x01, 3, 6)
        player:walk(player:spot(3, 6, 0, 6))
        for _ = 1, 60 do player:tick("left") end
        player:settle()
        player:expect(3, 7, "Julius throws the hero down")
    end },
    { name = "Chocobot", play = function(player)
        player:go(0x0F, 2, 6)
        player:take(2, 6, 2, 5)
        player:settle()
        player:expect(4, 1, "Doctor Bowow makes a Chocobot")
    end },
    { name = "over the sea", play = function(player)
        player:go(0x00, 9, 2)
        player:talk()
        player:mount(true)
        -- Down the river past the mountains to the ledge that leads round to the eastern peaks.
        player:shore(6, 0, 7, 3)
        player:shore(10, 5, 7, 5)
        player:mount(false)
        player:cut_way("Battle", { { 107, 36 }, { 107, 35 }, { 107, 34 }, { 106, 34 }, { 106, 33 } })
        -- Through the caves under the peaks and over their ledges to the volcano's top.
        player:go(0x0D, 1, 5)
    end },
    { name = "the statue on the moving floor", play = function(player)
        player:switch(1, 5, 8, 1, 4, 4) -- the statue's floor begins to carry it round
        player:push(1, 5, 8, 1)
        player:go(0x0D, 2, 5)
        player:chain(2, 5, 4, 6, "right")
        player:go(0x0C, 0, 0)
        player:go(0x0B, 1, 1)
    end },
    { name = "the ice that runs round", play = function(player)
        player:go(0x0E, 4, 4)
        player:go(0x0A, 2, 0)
        player:chain(2, 0, 6, 2, "left", true) -- over the ice, which runs one way
        player:go(0x0A, 0, 0)
        player:cross(player:side(4))
        local aboard = true
        player:tries(6, function()
            -- A blow may throw the hero back onto the ice, which goes round for ever.
            if aboard or player.app.simulation.slide then player:chain_in_passing(0, 1, 3, 1, "down") end
            aboard = false
            player:switch(0, 1, 7, 3, 4, 1)
            player:tread_door(0, 1, 7, 6, 4)
            player:go(0x0A, 0, 2)
        end, function() end)
    end },
    { name = "Kary", play = function(player)
        player:go(0x0A, 4, 3)
        player:over_the_belts()
        player:go(0x0A, 1, 4)
        player:chain(1, 4, 6, 4, "left")
        player:chain(1, 4, 2, 1, "right")
        player:go(0x0E, 4, 5)
        player:go(0x0A, 5, 3)
        player:chain(5, 3, 2, 3, "right")
        player:chain(5, 3, 5, 6, "right")
        player:go(0x0A, 6, 2)
        player:chain(6, 2, 1, 1, "right")
        player:go(0x01, 3, 3)
        player:go(0x01, 4, 3)
        player:beat("Kary")
        player:expect(5, 5, "Kary is beaten")
    end },
    { name = "Lorim thaws", play = function(player)
        player:open_chest()
        player:expect(7, 2, "the hero has the sword of ice")
        player:go(0x00, 10, 2)
        player:talk() -- the Chocobot waits by the cave
        player:cut_way("Battle", { { 106, 33 }, { 106, 34 }, { 107, 34 }, { 107, 35 }, { 107, 36 } })
        player:go(0x00, 12, 5)
        player:go(0x03, 4, 7)
        player:go(0x03, 5, 6)
        player:talk()
    end },
    { name = "down the eastern coast", play = function(player)
        player:travel(4, 7)
        player:go_out(0x00, 12, 5)
        player:talk() -- the Chocobot waits at the gate
        player:mount(true)
        player:shore(10, 5, 7, 5)
        player:shore(13, 6, 5, 4)
        player:mount(false)
        player:go(0x00, 14, 5)
        player:chain(14, 5, 3, 3, "down")
        player:go(0x00, 15, 10)
        -- South along the river, through the rocks that lie across the road.
        player:go(0x00, 14, 10)
        player:cut_way("Star", { { 147, 86 } })
        player:go(0x00, 14, 11)
        player:cut_way("Star", { { 147, 90 } })
        player:go(0x00, 14, 12)
        player:cut_way("Star", { { 146, 100 } })
        player:go(0x00, 15, 13)
        player:cut_way("Star", { { 154, 109 } })
        player:go(0x00, 14, 14)
        player:cut_way("Star", { { 147, 113 } })
        player:go(0x00, 14, 13)
        player:cut_way("Star", { { 147, 109 } })
        player:walk(player:spot(14, 13, 3, 5)) -- over the bridge to the western bank
        player:walk(player:spot(14, 14, 4, 3))
        player:cut_way("Star", { { 144, 117 } })
        player:go(0x00, 14, 15)
        player:cut_way("Star", { { 142, 123 } })
        player:go(0x00, 13, 15)
    end },
    { name = "over the edge of the world", play = function(player)
        -- The pack holds twelve pieces of gear: the old ones go, or later chests give nothing.
        player:leave(13, 15, 5, 2, { 0x02, 0, 1 })
        player:sell_gear({ "Sickle", "Chain", "Battle", "Star", "Ice" })
        player:buy({ "Thunder", 1 })
        player:go_out(0x00, 13, 15)
        player:walk(player:spot(13, 15, 5, 7))
        player:over_the_edge("down")
        player:go(0x00, 14, 0)
        player:cut_way("Star", { { 147, 5 } })
        player:go(0x00, 14, 1)
        player:go(0x00, 15, 1)
        player:cut_way("Star", { { 153, 11 } })
        player:walk(player:spot(15, 1, 9, 4))
        player:over_the_edge("right")
        player:cut_way("Star", { { 2, 11 } })
        player:go(0x00, 0, 0)
        player:cut_way("Star", { { 7, 4 } })
        player:walk(player:spot(0, 0, 0, 3))
        player:over_the_edge("left")
        player:take(15, 0, 4, 4) -- the Bone Key opens it
        player:go(0x0B, 2, 5)
        player:cut_way("Star", { { 22, 41 }, { 23, 41 } })
        player:take(2, 5, 4, 1, function() return player:is_open(2, 5, 4, 3) end) -- the plate fills the pits
        player:forget()
        player:cut_way("Star", { { 27, 46 }, { 26, 46 } })
        player:tread_door(2, 5, 5, 6, 1)
        player:go(0x0B, 3, 2)
        player:go(0x01, 0, 7)
    end },
    { name = "the Kraken", play = function(player)
        player:go(0x01, 1, 7)
        player:beat("the Kraken")
        player:expect(5, 6, "the Kraken is beaten")
        player:take(1, 7, 8, 2)
        player:go(0x0B, 7, 6)
    end },
    { name = "the knights' plates", play = function(player)
        player:go(0x0B, 4, 6)
        local function down() return player:at(0x01, 4, 1) end -- the stairs open under the hero who stands there
        player:tries(8, function()
            if down() then return end
            player:go(0x0B, 4, 6)
            player:cut_way("Sickle", { { 48, 50 }, { 41, 50 } })
            player:walk(player:spot(4, 6, 7, 4))
            local places = { player:spot(4, 6, 1, 4), player:spot(4, 6, 8, 4) }
            player:hold_down(4, 6, 8, 1, places)
            player:hold_down(4, 6, 1, 1, places)
            player:expect(0xF, 0, "both plates are held down")
            player:expect(0xF, 1, "and the stairs show")
        end, function()
            if down() then return end
            -- A room its hero has cleared fills again when four others lie between.
            player:go(0x0B, 7, 6)
            player:go(0x00, 0, 14)
        end)
        player:go(0x01, 4, 1)
        player:go(0x01, 3, 1)
        player:go(0x0C, 4, 6)
        player:go(0x01, 7, 0)
    end },
    { name = "Iflyte", play = function(player)
        player:go(0x0D, 4, 3)
        player:go(0x0D, 7, 3)
        player:cut_way("Star", { { 78, 30 } }) -- stairs under the rock
        player:go(0x01, 7, 1)
        player:go(0x0D, 5, 0)
        player:tries(8, function()
            player:go(0x0D, 4, 0)
            local places = { player:spot(4, 0, 1, 3), player:spot(4, 0, 8, 6) }
            player:hold_down(4, 0, 8, 2, places)
            player:hold_down(4, 0, 7, 1, places)
        end, function()
            player:go(0x0D, 5, 0)
            player:go(0x01, 7, 1)
            player:go(0x0D, 5, 0)
        end)
        player.gentle = nil
        player:shatter(4, 0, 7, 1, "right")
        player:go(0x0E, 1, 2)
        player:go(0x0E, 0, 2)
        player:beat("Iflyte")
        player:expect(5, 7, "Iflyte is beaten")
    end },
    { name = "Lich", play = function(player)
        player:settle()
        player:open_chest("Rusty")
        player:settle()
        player:talk() -- the Chocobot waits by the cave
        -- Back over the edges of the map on foot, for a rider clears no rocks.
        player:walk(player:spot(15, 0, 9, 3))
        player:over_the_edge("right")
        player:cut_way("Star", { { 7, 4 } })
        player:go(0x00, 0, 1)
        player:cut_way("Star", { { 2, 11 } })
        player:walk(player:spot(0, 1, 0, 3))
        player:over_the_edge("left")
        player:cut_way("Star", { { 153, 11 } })
        player:go(0x00, 14, 1)
        player:go(0x00, 14, 0)
        player:cut_way("Star", { { 147, 5 } })
        player:go(0x00, 13, 0)
        player:walk(player:spot(13, 0, 5, 0))
        player:over_the_edge("up")
        -- And up the eastern coast.
        player:go(0x00, 14, 15)
        player:cut_way("Star", { { 142, 123 } })
        player:walk(player:spot(14, 14, 4, 6))
        player:cut_way("Star", { { 144, 117 }, { 147, 109 } }) -- the first lies there again for one thrown back south
        player:walk(player:spot(14, 14, 8, 0))
        player:cut_way("Star", { { 147, 113 } })
        player:go(0x00, 15, 13)
        player:cut_way("Star", { { 154, 109 } })
        player:go(0x00, 14, 12)
        player:cut_way("Star", { { 146, 100 } })
        player:go(0x00, 14, 11)
        player:cut_way("Star", { { 147, 90 } })
        player:go(0x00, 14, 10)
        player:cut_way("Star", { { 146, 85 } })
        player:chain(14, 6, 3, 5, "right")
        player:go(0x00, 13, 6)
        player:mount(true)
        player:shore(13, 6, 5, 4)
        player:shore(6, 13, 4, 1)
        player:mount(false)
        player:go(0x0C, 0, 6)
        player:go(0x0E, 3, 5)
        player:walk(player:spot(3, 5, 5, 3)) -- round by the cave's floor, not back up the stairs
        player:enter(3, 4)
        player:beat("Lich")
        player:expect(6, 0, "Lich is beaten")
    end },
    { name = "the Cave of Ruins", play = function(player)
        player:settle()
        player:talk() -- the Chocobot waits on the palm island
        player:mount(true)
        player:shore(6, 13, 4, 1)
        player:shore(6, 0, 7, 3)
        player:mount(false)
        player:go(0x00, 7, 0)
        player:equip("Nuke")
        for _ = 1, 4 do
            if player:is_open(7, 0, 7, 5) then break end
            player:walk(player:spot(7, 0, 5, 5))
            player:drink_magic()
            player:tick("right")
            player:tick("v")
            for _ = 1, 200 do player:tick() end
            player:settle()
        end
        player:expect(6, 6, "the Nuke breaks the crystal")
        player:go(0x0E, 7, 7)
        player:go(0x04, 5, 7)
        player:go(0x04, 6, 6)
        player:open_chest("Dragon", 33) -- the shield
        player:go(0x04, 3, 4)
        player:open_chest("Dragon", 10) -- the sword
    end },
    { name = "the Mantis Ant", play = function(player)
        player:go(0x04, 6, 0)
        player:beat("the Mantis Ant")
        player:expect(2, 5, "the Mantis Ant is beaten")
        player:go(0x04, 7, 0)
        player:equip("Rusty") -- the sword is the key
        player:take(7, 0, 6, 4)
        player:expect(4, 2, "the Tower of Dime wakes")
    end },
    { name = "the Tower of Dime", play = function(player)
        player:go(0x00, 7, 3)
        player:settle()
        player:expect(2, 2, "the Tower of Dime stands")
        player:go(0x06, 1, 7)
        -- Four plates behind a fence, which the chain leads over, open the way on.
        player:go(0x06, 3, 5)
        player:chain(3, 5, 2, 4, "right")
        for _ = 1, 4 do
            if player:door_open(3) then break end
            for _, plate in ipairs({ { 4, 4 }, { 4, 3 }, { 5, 3 }, { 5, 4 } }) do player:walk(player:spot(3, 5, plate[1], plate[2]), 0.1) end
        end
        player:chain(3, 5, 4, 3, "left")
        player:go(0x06, 3, 4)
        player:go(0x0F, 6, 3)
        player:go(0x02, 0, 6)
        player:tries(6, function()
            player:go(0x02, 0, 6)
            player.gentle = true
            for _, column in ipairs({ 3, 6 }) do player:freeze_behind(0, 6, column, 5, "down") end
        end, function() player:go(0x04, 1, 6) end)
        player:go(0x0F, 3, 4)
        player:beat("Garuda")
        player:expect(6, 1, "Garuda is beaten")
    end },
    { name = "the falling tower", play = function(player)
        player:go(0x0F, 2, 4)
        player:enter(1, 4)
        player:settle()
        player:say("the tower has sunk")
    end },
    { name = "the shrine's first dragon", play = function(player)
        player:dragon({ 0x06, 6, 4 }, 6, 2, { 1, 0 })
    end },
    { name = "the shrine's second dragon", play = function(player)
        -- Through the maze of mirrors.
        for _, room in ipairs({ { 0x06, 7, 2 }, { 0x06, 4, 1 }, { 0x05, 7, 4 }, { 0x05, 7, 5 }, { 0x05, 6, 5 }, { 0x04, 4, 5 }, { 0x04, 3, 7 } }) do
            player:go(unpack(room))
        end
        player:tries(8, function()
            player:go(0x04, 3, 7)
            player:guide_ice(3, 7, { 1, 1 }, "down down down right right up right right down right down down left left left")
        end, function() player:go(0x04, 3, 6) player:go(0x04, 3, 5) end)
        player:dragon({ 0x04, 4, 7 }, 2, 7, { 6, 1 })
    end },
    { name = "the shrine's third dragon", play = function(player)
        for _, room in ipairs({ { 0x03, 4, 5 }, { 0x03, 5, 3 }, { 0x06, 0, 0 }, { 0x06, 1, 2 }, { 0x02, 2, 7 }, { 0x02, 3, 7 }, { 0x02, 7, 7 } }) do
            player:go(unpack(room))
        end
        player:tries(8, function()
            player:go(0x02, 7, 7)
            local places = { player:spot(7, 7, 4, 2), player:spot(7, 7, 4, 6) }
            player:hold_down(7, 7, 1, 5, places)
        end, function() player:go(0x02, 5, 7) player:go(0x02, 4, 7) end)
        player:dragon({ 0x02, 7, 4 }, 6, 4, { 7, 5 })
    end },
    { name = "Excalibur", play = function(player)
        player:go(0x0F, 7, 2)
        player:talk()
        player:expect(7, 0, "Excalibur is found")
    end },
    { name = "Julius", play = function(player)
        player:go(0x0F, 5, 1)
        player:dress()
        player:cross(player:side(3))
        player.patience = 40000 -- the scenes and credits after his last shape
        player:clear() -- his likeness, then he himself
        player:expect(3, 0, "Julius falls")
        player:beat("his last shape")
        if not player:ended() then player:settle() end
        if not player:ended() then player:fail("the game goes on after its last boss") end
        player:say("The End")
    end },
}

-- The startup decision: no world before it, New Game installs the canonical projection, Load
-- restores a slot the real store holds, and cancel returns to the title from every phase.
--
-- Everything here runs the shipping owners: the real SaveStore over an in-memory filesystem, the
-- real SaveController, and a real App over the real ROM. Nothing is a hand-built menu.

local App = require("love.app")
local Input = require("love.input")
local Inventory = require("love.game.inventory")
local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local SaveCodec = require("love.game.save_codec")
local SaveStore = require("love.game.save_store")
local TitleScreen = require("love.game.title_screen")

local Selftest = {}
Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

local function read_rom()
    if love and love.filesystem then
        return assert(love.filesystem.read(Selftest.ROM_PATH))
    end
    local file = assert(io.open(Selftest.ROM_PATH, "rb"))
    local bytes = file:read("*a")
    file:close()
    return bytes
end

-- The same seam love/assets/rom_source.lua and Terrain use, over an in-memory tree so the store is
-- the real owner with somewhere private to write.
local function terrain_files()
    local files = {}
    local rows = {}
    for row = 0, 7 do
        rows[#rows + 1] = "level-row " .. row .. " " .. string.rep("0 ", 9) .. "0"
    end
    files["data/diorama/terrain/00-00-00.terrain"] = table.concat(rows, "\n") .. "\n"
    files["data/diorama/terrain/00-map.terrain"] =
        "support ground level=0 wall=$00 projection=world 0 0 1 0 1 1 0 1\n"
    files["data/diorama/native-start.txt"] = "spawn 1 1 0\n"
    for _, path in ipairs({ "data/palettes/colour.txt", "data/diorama/voxels/conifer.vox" }) do
        local fixture_file = assert(io.open(path, "rb"))
        files[path] = fixture_file:read("*a")
        fixture_file:close()
    end
    return files
end

local function world_filesystem(files)
    return {
        read = function(_, path) return assert(files[path], "missing fixture " .. path) end,
        list = function() return { "00-00-00.terrain", "00-map.terrain" } end,
        exists = function(_, path) return files[path] ~= nil end,
    }
end

-- The save store's own filesystem, over one table. This is the authority the title screen reads, so
-- a slot's whole visible life is this table and nothing else.
local function save_filesystem()
    local files = {}
    return {
        create_directory = function() return true end,
        exists = function(_, path) return files[path] ~= nil end,
        read = function(_, path) return files[path] end,
        write = function(_, path, bytes) files[path] = bytes return true end,
    }, files
end

-- A snapshot the real codec accepts, produced by the real owners. The inventory is the same
-- one-record-per-table shape love/save_selftest.lua uses, because Inventory refuses empty tables.
-- A saved hero wears one piece of each kind, as every session does.
local function saved_inventory()
    local inventory = assert(Inventory.new({ [9] = { multi_use = true, default_amount = 2 } }, { [1] = {} },
        { [1] = { power = 4, category_flags = Inventory.CATEGORY_WEAPON }, [17] = { power = 2, category_flags = Inventory.CATEGORY_ARMOR },
            [28] = { power = 0, category_flags = Inventory.CATEGORY_SHIELD }, [39] = { power = 2, category_flags = Inventory.CATEGORY_HELM } }))
    assert(inventory:install_equipped_loadout({ weapon_id = 1, helm_id = 39, armor_id = 17, shield_id = 28 }).ok)
    return inventory:snapshot()
end

local function snapshot_for(position_x)
    return {
        version = SaveCodec.VERSION, map = 0x00,
        position = { x = position_x, y = 0, z = 16 }, facing = "south",
        player_vitals = { current_hp = 7, max_hp = 19 },
        player_mana = { current_mana = 2, max_mana = 6 },
        player_stats = { stamina = 3, power = 4, wisdom = 5, will = 6 },
        will = { charge = 1, subpoint = 0 },
        status = PlayerStatus.new():snapshot(),
        random = { state0 = 0, state1 = 0 },
        progression = assert(Progression.new(4, 33, 77)):snapshot(),
        inventory = saved_inventory(),
    }
end

-- The App wires its own save store from love.filesystem, which is absent under luajit. Replacing it
-- with a real SaveStore over a private table is the seam; everything downstream of it is shipping.
local function app_with_store(rom, store)
    local app = App.new(world_filesystem(terrain_files()))
    app.save_controller.store = store
    app.title_screen.store = store
    app:load(rom)
    return app
end

local function press(app, key)
    app.input:keypressed(key)
    app:advance_title_screen()
    app.input:keyreleased(key)
end

local function assert_no_session(app, context)
    assert(app.simulation == nil and app.room_session == nil and #app.actors == 0
        and app.inventory == nil and app.player_vitals == nil and app.progression == nil,
        context .. ": a world exists before the startup decision")
end

function Selftest.run()
    local rom = read_rom()

    -- No decision, no world, and no tick: however long the title screen is shown and however much
    -- input arrives, the simulation does not exist to advance.
    local store = SaveStore.new(save_filesystem())
    local app = app_with_store(rom, store)
    assert(app.rom_ready and not app.error_message, "the validated ROM must load")
    assert_no_session(app, "after load")
    assert(app.title_screen:is_active() and app.title_screen:current_phase() == TitleScreen.TITLE,
        "the title screen must be the first presentation")
    for _ = 1, 32 do
        app:update(App.FIXED_STEP_SECONDS)
    end
    -- The cursor moves with the d-pad...
    app.input:keypressed("down")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("down")
    assert(app.title_screen:current_phase() == TitleScreen.TITLE and app.simulation == nil,
        "navigation must not decide")
    -- ...and Z on Continue opens the slot list rather than the world.
    app.input:keypressed("z")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("z")
    assert_no_session(app, "after a Z press on Continue")
    assert(app.title_screen:current_phase() == TitleScreen.SLOTS,
        "Z on Continue must open the slot list, not enter the world")

    -- The slot list is the store's own state, one entry per store slot, with an empty store reading
    -- EMPTY rather than a save.
    local empty_view = app.title_screen:view()
    assert(empty_view.page_title == "CONTINUE" and #empty_view.options == SaveStore.SLOT_COUNT)
    for _, option in ipairs(empty_view.options) do
        assert(option.label:find("EMPTY", 1, true), "an empty store must not show a save: " .. option.label)
    end
    assert(empty_view.note:find("0 of " .. SaveStore.SLOT_COUNT, 1, true),
        "the empty store must be reported honestly")
    assert(empty_view.message == "" and empty_view.hint:find("X BACK", 1, true),
        "the slot list must show its cancel control and no refusal")

    -- Cancel is complete: X from the slot list returns to the title, and X at the title is refused
    -- rather than dropping the player into the world.
    assert(app.title_screen:handle(Input.B).kind == "cancel")
    assert(app.title_screen:current_phase() == TitleScreen.TITLE)
    assert(app.title_screen:handle(Input.B).kind == "blocked" and app.simulation == nil,
        "the title screen must not be escapable into gameplay")

    -- An empty slot is refused where it is chosen, and the store's own reason is shown.
    app.title_screen:handle(Input.DOWN)
    assert(app.title_screen:handle(Input.A).kind == "opened")
    assert(app.title_screen:current_phase() == TitleScreen.SLOTS)
    local refused = app.title_screen:handle(Input.A)
    assert(refused.kind == "blocked" and app.title_screen:current_phase() == TitleScreen.SLOTS
        and app.simulation == nil)
    assert(app.title_screen:view().message:find("is empty", 1, true),
        "an empty slot must show the store's reason")
    assert(app.title_screen:handle(Input.B).kind == "cancel")
    -- Cancelling puts the cursor back on New Game, and the cursor wraps at both ends, so UP from the
    -- first entry lands on Options and DOWN returns to New Game.
    assert(app.title_screen:handle(Input.UP).kind == "changed")
    assert(app.title_screen:view().options[3].selected, "UP from New Game must land on Options")
    assert(app.title_screen:handle(Input.DOWN).kind == "changed")
    assert(app.title_screen:view().options[1].selected, "DOWN must wrap back onto New Game")

    -- New Game installs the canonical projection, not a restatement of it: the values are the
    -- ones love/game/new_game_state.lua produces for this ROM.
    local decided = app.title_screen:handle(Input.A)
    assert(decided.kind == "decided" and decided.choice.kind == "new_game")
    assert(not app.title_screen:is_active() and app.simulation ~= nil and app.simulation.tick_count == 0,
        "New Game must install a session that has not advanced a tick")
    local new_game = app
    assert(new_game.player_vitals.current_hp == 19 and new_game.player_vitals.max_hp == 19
        and new_game.player_mana.current_mana == 6 and new_game.player_mana.max_mana == 6,
        "the session must adopt the projection's HP and mana")
    assert(new_game.player_stats.values.stamina == 2 and new_game.player_stats.values.power == 2
        and new_game.player_stats.values.wisdom == 2 and new_game.player_stats.values.will == 2,
        "the session must adopt the projection's four stats")
    assert(new_game.progression.level == 1 and new_game.progression.experience == 0
        and new_game.progression.money == 50, "the session must adopt the projection's level/XP/money")
    assert(new_game.will_charge.charge == 1 and new_game.inventory ~= nil
        and new_game.level_up ~= nil and not new_game.level_up:is_active(),
        "the session must adopt the projection's remaining owners")
    assert(new_game.player_menu ~= nil, "the in-game menu must exist once a session does")
    -- The button that decided must not be spent by the session: the first update is gated on its
    -- release, so no tick runs while it is held.
    app.input:keypressed("z")
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation.tick_count == 0 and app.attack.state == 0,
        "the confirm button leaked into the first gameplay tick")
    app.input:keyreleased("z")
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation.tick_count == 1, "the session must tick once the selection input is released")

    -- A save written by the store is what the title screen offers, and Load restores it through the
    -- transactional controller rather than reading the file itself.
    local save_fs, save_files = save_filesystem()
    local saving_store = SaveStore.new(save_fs)
    local saved = assert(saving_store:save(1, snapshot_for(48)))
    assert(saved.ok and save_files[saved.path] ~= nil, "the store must write the slot")
    local loading_app = app_with_store(rom, saving_store)
    assert_no_session(loading_app, "the loading app before its decision")
    assert(loading_app.title_screen:handle(Input.DOWN).kind == "changed")
    assert(loading_app.title_screen:handle(Input.A).kind == "opened"
        and loading_app.title_screen:current_phase() == TitleScreen.SLOTS)
    local slot_view = loading_app.title_screen:view()
    assert(slot_view.options[1].label:find("SAVED  GEN 1", 1, true),
        "a stored save must read as saved with its generation: " .. slot_view.options[1].label)
    assert(slot_view.options[2].label:find("EMPTY", 1, true),
        "the untouched slot must still read empty")
    local loaded = loading_app.title_screen:handle(Input.A)
    assert(loaded.kind == "decided" and loaded.choice.kind == "load" and loaded.choice.slot == 1)
    assert(loading_app.simulation ~= nil
        and loading_app.simulation.position.x == 48 / 16
        and loading_app.player_vitals.current_hp == 7
        and loading_app.progression.level == 4 and loading_app.progression.money == 77,
        "Load must restore the chosen slot into the session")
    assert(loading_app.title_screen.current_decision == nil
        or loading_app.title_screen:current_decision().kind == "load")

    -- A save the store cannot read is refused without leaving startup, and the refusal is the
    -- store's reason rather than a guess.
    local corrupt_fs, corrupt_files = save_filesystem()
    local corrupt_store = SaveStore.new(corrupt_fs)
    local corrupt_slot = assert(corrupt_store:save(2, snapshot_for(32)))
    corrupt_files[corrupt_slot.path] = corrupt_files[corrupt_slot.path]:gsub("checksum=[0-9a-f]+",
        "checksum=00000000", 1)
    local corrupt_app = app_with_store(rom, corrupt_store)
    corrupt_app.title_screen:handle(Input.DOWN)
    corrupt_app.title_screen:handle(Input.A)
    corrupt_app.title_screen:handle(Input.DOWN)
    local corrupt_view = corrupt_app.title_screen:view()
    assert(corrupt_view.options[2].label:find("UNREADABLE", 1, true),
        "an unreadable save must not read as a save: " .. corrupt_view.options[2].label)
    local corrupt_refused = corrupt_app.title_screen:handle(Input.A)
    assert(corrupt_refused.kind == "blocked"
        and corrupt_app.title_screen:current_phase() == TitleScreen.SLOTS
        and corrupt_app.simulation == nil, "an unreadable slot must be refused inside startup")
    assert(corrupt_app.title_screen:view().message:find("Save slot 2", 1, true),
        "the refusal must be the store's own reason")

    -- A load that cannot be restored leaves the title screen, not a world that does not match the
    -- save the player chose. The session the load built is torn down before the refusal returns.
    local broken_fs, broken_files = save_filesystem()
    local broken_store = SaveStore.new(broken_fs)
    local broken_slot = assert(broken_store:save(1, snapshot_for(48)))
    broken_files[broken_slot.path] = broken_files[broken_slot.path]
        :gsub("position=48,", "position=248,", 1)
    local broken_app = app_with_store(rom, broken_store)
    broken_app.title_screen:handle(Input.DOWN)
    broken_app.title_screen:handle(Input.A)
    local broken = broken_app.title_screen:handle(Input.A)
    assert(broken.kind == "blocked" and broken_app.simulation == nil
        and broken_app.room_session == nil and broken_app.inventory == nil
        and broken_app.title_screen:current_phase() == TitleScreen.SLOTS,
        "a refused load must leave startup with no half-installed session")
    assert(broken_app.title_screen:view().message ~= "", "a refused load must say why")

    -- A start that cannot be built is refused on the title screen too, rather than raising out of
    -- the update. A ROM without the tables the projection reads is the honest way to reach it.
    local empty_app = App.new(world_filesystem(terrain_files()))
    empty_app.save_controller.store = store
    empty_app.title_screen.store = store
    empty_app.rom_bytes = nil
    empty_app.rom_ready = true
    empty_app.title_screen:open()
    local refusal = empty_app.title_screen:handle(Input.A)
    assert(refusal.kind == "blocked" and empty_app.simulation == nil
        and empty_app.title_screen:current_phase() == TitleScreen.TITLE,
        "a new game that cannot be built must stay on the title screen")
    assert(empty_app.title_screen:view().message:find("needs the FFA base ROM", 1, true),
        "the refusal must name the missing input")

    -- The in-game menu is still reachable after a decision, which is where save and load live now
    -- that startup owns the first one.
    assert(new_game.player_menu:handle(Input.MENU).kind == "opened"
        and new_game.player_menu:is_open())
    assert(new_game.player_menu:handle(Input.B).kind == "closed")
    return true
end

return Selftest
-- Asserts the four source-grounded player-status consequences issue 0151 names.
--
-- Each assertion is anchored on a disassembly address rather than on a remembered value:
--
--   1. Moogle defense zero -- bank02 moogleTempZeroDP $78b5-$78c5 saves the derived DP, zeroes
--      wDupTotalDP and wTotalDP, and the equipment recompute at $4f79-$4f8f re-runs the zero while
--      wStatusEffect bit 3 is set, so endMoogStatusEffect $79ba-$79d1 restores the latest base.
--   2. Status-driven Moogle pose family -- bank01 playerSpritesLoadPlayerSpriteTiles $48be-$4978
--      adds $c0 to the base sprite offset while wPlayerSpecialFlags bit 3 is set, giving eight
--      Moogle poses (four directions times standing and walking) over the same eight normal ones.
--   3. Stone -- getModifiedPlayerState $4982 clears bit 4 of C, but $48c7-$48d0 masks C with $0f
--      and the $48fd-$491a direction chain reads only bits 0..2, so the clear is dead before the
--      animation is formed: Stone changes no pose and no walking phase. The A/B gate at
--      $4a29-$4a38 tests wPlayerSpecialFlags bit 3 only, so Moogle -- not Stone -- skips the normal
--      A/B action and continues into the d-pad branch.
--   4. Dark palette -- bank00 setDarkGraphicEffect $01f4-$0203 writes BGP $3f and OBP1 $bf from
--      `ld A, nn` immediates and removeDarkGraphicEffect $0204-$0213 writes $e4 and $d0; the
--      adapter decodes those four operands into DMG shade numbers.

local Attack = require("love.game.attack")
local PlayerAssets = require("love.assets.player")
local PlayerCombat = require("love.game.player_combat")
local PlayerRender = require("love.render.player")
local PlayerStatus = require("love.game.player_status")
local StatusPalette = require("love.render.status_palette")

local Selftest = {}

local function put_byte(data, offset, value)
    return data:sub(1, offset) .. string.char(value) .. data:sub(offset + 2)
end

-- A four-item loadout with the FFA category bits PlayerCombat.from_equipment insists on, so the
-- projection under test is the real one and not a stubbed copy of it.
local function loadout(helm_power, armor_power)
    local definitions = {}
    local function define(id, category_flags, power)
        definitions[id] = { id = id, category_flags = category_flags, power = power,
            element_mask = 0, bonus_mask = 0 }
    end
    define(PlayerCombat.WEAPON_ID, PlayerCombat.CATEGORY_WEAPON, 8)
    define(PlayerCombat.HELM_ID, PlayerCombat.CATEGORY_HELM, helm_power)
    define(PlayerCombat.ARMOR_ID, PlayerCombat.CATEGORY_ARMOR, armor_power)
    define(PlayerCombat.SHIELD_ID, PlayerCombat.CATEGORY_SHIELD, 4)
    return definitions
end

-- ------------------------------------------------------------ 1. the Moogle defense zero

local function assert_moogle_defense_zero()
    local combat = assert(PlayerCombat.from_equipment(loadout(5, 9)))
    local status = PlayerStatus.new(0)
    local stats = { power = 6, stamina = 11 }

    -- $4f79-$4f87: base DP = Stamina + equipped helm defense + equipped armor defense.
    local clear = assert(PlayerCombat.refresh(combat, stats, status))
    assert(clear.base_dp == 25 and clear.total_dp == 25 and clear.moogle_active == false,
        "without a status the projection must expose the equipment-derived base DP")

    -- $78b5-$78c5: setupMoogStatusEffect zeroes both DP bytes while retaining that base.
    assert(PlayerStatus.new(PlayerStatus.MOOGLE):inflict(PlayerStatus.MOOGLE).ok)
    local active = PlayerStatus.new(PlayerStatus.MOOGLE)
    local zeroed = assert(PlayerCombat.refresh(combat, stats, active))
    assert(zeroed.base_dp == 25 and zeroed.total_dp == 0 and zeroed.moogle_active == true,
        "Moogle must expose zero defense over the retained base")

    -- $4f8f re-runs moogleTempZeroDP on every recompute, so a mid-status equipment change stays
    -- zero and re-bases the retained value rather than exposing the new total.
    local raised = { power = 6, stamina = 20 }
    local rezeroed = assert(PlayerCombat.refresh(combat, raised, active))
    assert(rezeroed.base_dp == 34 and rezeroed.total_dp == 0,
        "an equipment recompute under Moogle must stay zero and re-save the latest base")

    -- $79bd-$79c3: clearing restores exactly the base the last recompute left behind.
    assert(active:clear(PlayerStatus.MOOGLE).ok)
    local restored = assert(PlayerCombat.refresh(combat, raised, active))
    assert(restored.base_dp == 34 and restored.total_dp == 34 and restored.moogle_active == false,
        "clearing Moogle must restore the latest equipment-derived base DP")

    -- The retained base is re-derived on every projection, never a second persisted authority.
    assert(combat.base_dp == nil and combat.moogle_active == nil,
        "the DP projection must not persist a retained base or a status byte as combat state")

    -- The same consequence has to hold for the inventory loadout path, which is what the equipment
    -- menu actually calls.
    local inventory_combat = assert(PlayerCombat.from_equipment(loadout(5, 9)))
    local inventory = { equipped_weapon_id = PlayerCombat.WEAPON_ID,
        equipped_helm_id = PlayerCombat.HELM_ID, equipped_armor_id = PlayerCombat.ARMOR_ID,
        equipped_shield_id = PlayerCombat.SHIELD_ID }
    local moogled = assert(PlayerCombat.refresh_from_inventory(inventory_combat, inventory,
        raised, PlayerStatus.new(PlayerStatus.MOOGLE)))
    assert(moogled.total_dp == 0 and moogled.base_dp == 34,
        "the inventory equipment path must expose the same Moogle defense zero")
    assert(assert(PlayerCombat.refresh_from_inventory(inventory_combat, inventory, raised,
        PlayerStatus.new(0))).total_dp == 34,
        "the inventory equipment path must restore the base when the status clears")
end

-- -------------------------------------------- 2/3. the pose family and Stone's dead clear

local function pose_facing_names()
    return { "east", "west", "north", "south" }
end

local function assert_moogle_pose_family()
    -- The guest's pose cases enumerate $48be-$4978 as animation = direction base + walking base,
    -- with $c0 added for Moogle. Assert the whole 24-case product the producer traces.
    local expected = {
        { form = "normal", flags = 0, animations = { 0, 4, 8, 12, 16, 20, 24, 28 } },
        { form = "moogle", flags = PlayerStatus.MOOGLE,
            animations = { 192, 196, 200, 204, 208, 212, 216, 220 } },
    }
    for _, family in ipairs(expected) do
        for index, animation in ipairs(family.animations) do
            local walking = index > 4
            local direction = (index - 1) % 4
            local actual = PlayerRender.animation_index(direction, walking, family.flags)
            assert(actual == animation,
                string.format("%s pose %d formed animation $%02x, not the guest's $%02x", family.form,
                    index, actual, animation))
        end
    end

    -- $496d-$4978 adds $c0 only while the base sprite offset is below $40. Standing is $00 and the
    -- walking phase is $10, so all eight Moogle poses are reachable and none is a standing-only set.
    assert(PlayerAssets.animation_index(0, false, PlayerStatus.MOOGLE) < 0x40
        + PlayerAssets.MOOGLE_ANIMATION_OFFSET,
        "the standing Moogle base sprite offset must still be below the guest's $40 gate")

    -- The status-driven family resolves through the decoded pose set, so the eight Moogle entries
    -- are the same tiles the asset owner decoded, not a parallel list.
    local poses = {}
    for index = 1, PlayerAssets.POSE_SET_SIZE do poses[index] = { animation = index - 1 } end
    local pose_set = { poses = poses }
    local faces = pose_facing_names()
    for index, face in ipairs(faces) do
        local standing = { facing = face, walking = false, status = PlayerStatus.new(0) }
        assert(PlayerRender.pose_index(standing) == index,
            "the normal standing pose must stay on the existing facing selection")
        assert(PlayerRender.pose(pose_set, standing) == poses[index],
            "the normal standing pose must resolve to the decoded set entry")
        local moogled = { facing = face, walking = false, status = PlayerStatus.new(PlayerStatus.MOOGLE) }
        assert(PlayerRender.pose_index(moogled) == 8 + index,
            "Moogle must select the eight-pose form family, not the normal entry")
        assert(PlayerRender.pose(pose_set, moogled) == poses[8 + index],
            "the Moogle pose must resolve to its own decoded set entry")
    end
    local walking = { facing = "south", walking = true, position = { x = 0.25, z = 0 }, status = PlayerStatus.new(PlayerStatus.MOOGLE) }
    assert(PlayerRender.pose_index(walking) == 16,
        "the Moogle walking phase must be the last of the sixteen poses")
end

local function assert_stone_changes_nothing()
    -- $4982's `res 4, C` is dead before the animation is formed, so every Stone pose equals the
    -- corresponding normal one and the walking phase survives.
    local faces = pose_facing_names()
    for index, face in ipairs(faces) do
        for _, walking in ipairs({ false, true }) do
            local stone = PlayerRender.animation_index(index - 1, walking, PlayerStatus.STONE)
            local normal = PlayerRender.animation_index(index - 1, walking, 0)
            assert(stone == normal,
                "Stone must not change the animation the sprite routine forms")
            local subject = { facing = face, walking = walking, position = { x = 0.25, z = 0 }, status = PlayerStatus.new(PlayerStatus.STONE) }
            assert(PlayerRender.pose_index(subject) == PlayerRender.pose_index(
                    { facing = face, walking = walking, position = { x = 0.25, z = 0 }, status = PlayerStatus.new(0) }),
                "Stone must keep the normal pose, standing or walking")
        end
    end

    -- $4a29-$4a38 reads wPlayerSpecialFlags bit 3 and nothing else. Moogle therefore bypasses the
    -- normal A/B action and lands in the same d-pad branch a buttonless frame takes; Stone is not
    -- gated at all and still routes A/B.
    local moogle = Attack:route_status(Attack.A_BUTTON, PlayerStatus.MOOGLE)
    assert(moogle.action_pressed and moogle.moogle and not moogle.action_route and moogle.dpad_route,
        "Moogle must skip the A/B action and continue into the d-pad branch")
    local stone = Attack:route_status(Attack.A_BUTTON, PlayerStatus.STONE)
    assert(stone.action_pressed and not stone.moogle and stone.action_route and not stone.dpad_route,
        "$4a29 tests bit 3 only, so Stone must still route the normal A/B action")
    local stone_move = Attack:route_status(0, PlayerStatus.STONE)
    assert(not stone_move.action_route and stone_move.dpad_route,
        "a Stone frame with no button pressed must continue into the d-pad branch")

    -- The refused action must leave the state machine where a movement frame can still run.
    local attack = Attack.new()
    assert(attack:route_input(Attack.A_BUTTON, false, PlayerStatus.MOOGLE) == false
        and attack.state == Attack.NORMAL and attack.dispatch_requested == false,
        "a Moogle frame must not consume the A/B action or leave the attack state")
    local stone_attack = Attack.new()
    assert(stone_attack:route_input(Attack.A_BUTTON, false, PlayerStatus.STONE) == true,
        "Stone must not suppress the A/B action the guest would dispatch")
end

-- ------------------------------------------------------- 4. the Dark palette decode

local function assert_dark_palette_decode()
    -- Build the four `ld A, nn` operands bank00 $01f4/$01f9/$0204/$0209 carry, so the adapter under
    -- test is decoding structure rather than a remembered constant list.
    local rom = string.rep(string.char(0), PlayerAssets.DARK_PALETTE_OPERAND_LAST + 2)
    local offsets = PlayerAssets.DARK_PALETTE_OPERANDS
    rom = put_byte(rom, offsets.dark_background, 0x3F)
    rom = put_byte(rom, offsets.dark_object, 0xBF)
    rom = put_byte(rom, offsets.normal_background, 0xE4)
    rom = put_byte(rom, offsets.normal_object, 0xD0)

    local palette = assert(StatusPalette.from_rom(rom, offsets))
    assert(palette.registers.dark_background == 0x3F and palette.registers.dark_object == 0xBF
        and palette.registers.normal_background == 0xE4 and palette.registers.normal_object == 0xD0,
        "the adapter must decode the four source palette registers")

    -- A register holds colour 0's shade in bits 1-0 and colour 3's in bits 7-6. $3f = 00 11 11 11
    -- puts colours 0-2 on the darkest shade and colour 3 on the lightest; $e4 = 11 10 01 00 is the
    -- identity.
    assert(table.concat(palette.background.dark.shades, ",") == "3,3,3,0",
        "BGP $3f must decode to shade numbers 3,3,3,0")
    assert(table.concat(palette.background.normal.shades, ",") == "0,1,2,3",
        "BGP $e4 must decode to shade numbers 0,1,2,3")
    -- $bf = 10 11 11 11 and $d0 = 11 01 00 00.
    assert(table.concat(palette.object.dark.shades, ",") == "3,3,3,2",
        "OBP1 $bf must decode to shade numbers 3,3,3,2")
    assert(table.concat(palette.object.normal.shades, ",") == "0,0,1,3",
        "OBP1 $d0 must decode to shade numbers 0,0,1,3")
    assert(palette.background.dark.darkest_fraction == 3
        and palette.background.normal.darkest_fraction == 1,
        "the darkest-shade count must come from the decoded register, not a written-down constant")

    -- Every decoded shade must resolve to a colour the project already owns.
    for _, family in ipairs({ palette.background.dark, palette.background.normal,
        palette.object.dark, palette.object.normal }) do
        for _, color in ipairs(StatusPalette.colors(nil, family.shades)) do
            assert(type(color[1]) == "number" and type(color[4]) == "number",
                "every decoded shade must resolve to a project colour")
        end
    end

    -- The two shade tables are interned so a render cache can key on identity, and selecting Dark
    -- twice must return the same table rather than rebuilding it per frame.
    assert(StatusPalette.background(palette, true) == StatusPalette.background(palette, true),
        "the Dark background shade table must be interned")
    assert(StatusPalette.background(palette, true) ~= StatusPalette.background(palette, false),
        "the Dark and normal background shade tables must be distinct")
    assert(StatusPalette.object(palette, true) == StatusPalette.object(palette, true),
        "the Dark object shade table must be interned")

    -- A ROM too short to hold the recorded operands must refuse rather than fall back to a default.
    local short, short_error = StatusPalette.from_rom(string.rep(string.char(0), 0x100), offsets)
    assert(short == nil and short_error:match("out of") ~= nil,
        "a ROM too short for the operands must refuse with its reason")
    local no_operands, operands_error = StatusPalette.from_rom(rom, nil)
    assert(no_operands == nil and operands_error:match("operand offsets") ~= nil,
        "the decode must refuse without the recorded operand offsets")
end

function Selftest.run()
    assert_moogle_defense_zero()
    assert_moogle_pose_family()
    assert_stone_changes_nothing()
    assert_dark_palette_decode()
    return true
end

return Selftest

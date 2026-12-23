-- The script opcodes this port decodes and executes, one row per opcode of scriptOpcodeTable 02:4576.
-- One row per opcode this interpreter decodes AND executes. `handler` is the bank $00 CPU address
-- the guest's own dispatch table points that opcode at, and the comment names the disassembly
-- routine. Anything absent from this table is not a guess: the decoder stops there and the runner
-- refuses by name and address, because the alternative -- accepting the byte and skipping its
-- effect -- is a room script that looks like it ran.
--
-- `shape` is the instruction's operand form, taken from the handler's own reads of the script
-- pointer: `getNextScriptInstruction` (bank00 $3727) leaves HL past the opcode byte, so a handler
-- that never reads [HL] consumes nothing and one that reads twice consumes two operand bytes.
local OP = {
    [0x00] = { name = "end", shape = "none", handler = 0x3297 },  -- scriptOpCodeEND, bank00 $3297
    [0x01] = { name = "else", shape = "else", handler = 0x32F3 },  -- scriptOpCodeJR, bank00 $32F3
    [0x02] = { name = "call", shape = "call", handler = 0x32FE },  -- scriptOpCodeCall, bank00 $32FE
    [0x03] = { name = "loop", shape = "loop", handler = 0x332F },  -- scriptOpCodeLoop, bank00 $332F
    [0x04] = { name = "message", shape = "message", handler = 0x333D },  -- scriptOpCodeMsg, bank00 $333D
    [0x08] = { name = "if_flags", shape = "conditions", handler = 0x3370 },  -- scriptOpCodeIfFlags, bank00 $3370
    [0x09] = { name = "if_equipped", shape = "conditions", handler = 0x3390 },  -- scriptOpCodeIfEquiped, bank00 $3390
    [0x0A] = { name = "if_inventory", shape = "conditions", handler = 0x33B0 },  -- scriptOpCodeIfInventory, bank00 $33B0
    [0x0B] = { name = "if_triggered_on", shape = "conditions", handler = 0x344E },  -- scriptOpCodeIfTriggeredOnBy, bank00 $344E
    [0x0C] = { name = "if_triggered_off", shape = "conditions", handler = 0x345B },  -- scriptOpCodeIfTriggeredOffBy, bank00 $345B
    -- scriptOpCodeFullHealDummyFA, bank00 $3947. The dispatch table points 27 opcodes at this one
    -- routine: $12/$13, $22/$23 ... $72/$73 (the two slots each NPC row leaves where a walk-speed
    -- pair used to be), $82/$83, $8c/$8d/$8e, $92/$93, $c0, $f1/$f2, $f5, $f7 and $fa.
    [0x12] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x13] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x22] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x23] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x32] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x33] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x42] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x43] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x52] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x53] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x62] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x63] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x72] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x73] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x80] = { name = "player_step", shape = "none", handler = 0x15A4 },  -- scriptOpCodePlayerStepForward, bank00 $15A4
    [0x82] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x83] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8C] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8D] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x8E] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x92] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0x93] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xA0] = { name = "player_on_chocobo", shape = "none", handler = 0x0194 },  -- scriptOpCodePlayerOnChocobo, bank00 $0194
    [0xA1] = { name = "player_on_chocobot", shape = "none", handler = 0x01A3 },  -- scriptOpCodePlayerOnChocobot, bank00 $01A3
    [0xAB] = { name = "clear_room_history", shape = "none", handler = 0x0D83 },  -- scriptOpCodeClearRoomHistory, bank00 $0D83
    [0xB0] = { name = "set_room_tile", shape = "room_tile", handler = 0x0F1E },  -- scriptOpCodeSetRoomTile, bank00 $0F1E
    [0xBA] = { name = "special_effect", shape = "special_effect", handler = 0x0EB2 },  -- scriptOpCodeCreateEffect, bank00 $0EB2
    [0xBC] = { name = "fade_to_normal", shape = "none", handler = 0x10DC },  -- scriptOpCodeFadeToNormal, bank00 $10DC
    [0xBD] = { name = "fade_to_black", shape = "none", handler = 0x1046 },  -- scriptOpCodeFadeToBlack, bank00 $1046
    [0xBF] = { name = "flash_screen", shape = "none", handler = 0x0FE0 },  -- scriptOpCodeFlashScreen, bank00 $0FE0
    [0xC0] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xC1] = { name = "full_mana", shape = "none", handler = 0x3960 },  -- scriptOpCodeFullMana, bank00 $3960
    [0xC2] = { name = "clear_status", shape = "u8", handler = 0x3979 },  -- scriptOpCodeClearStatus, bank00 $3979
    [0xC3] = { name = "alt_nop", shape = "none", handler = 0x3A01 },  -- scriptOpCodeAltNOP, bank00 $3A01
    [0xC4] = { name = "give_status", shape = "u8", handler = 0x399B },  -- scriptOpCodeGiveStatus, bank00 $399B
    [0xC5] = { name = "set_location_flags", shape = "u8", handler = 0x3B66 },  -- scriptOpCodeSetLocationFlags, bank00 $3B66
    [0xC7] = { name = "rng", shape = "none", handler = 0x39B2 },  -- scriptOpCodeRNG, bank00 $39B2
    [0xCC] = { name = "halt", shape = "none", handler = 0x3A9B },  -- scriptOpCodeHalt, bank00 $3A9B
    [0xD0] = { name = "give_money", shape = "u16le", handler = 0x3A47 },  -- scriptOpCodeGiveMoney, bank00 $3A47
    [0xD1] = { name = "take_money", shape = "u16le", handler = 0x3A6A },  -- scriptOpCodeTakeMoney, bank00 $3A6A
    [0xD2] = { name = "give_xp", shape = "u16le", handler = 0x3A05 },  -- scriptOpCodeGiveXP, bank00 $3A05
    [0xD4] = { name = "give_item", shape = "u8", handler = 0x3AA0 },  -- scriptOpCodeGiveItem, bank00 $3AA0
    [0xD5] = { name = "remove_item", shape = "u8", handler = 0x3B2F },  -- scriptOpCodeRemoveItemFromInventory, bank00 $3B2F
    [0xD6] = { name = "give_magic", shape = "u8", handler = 0x3AB2 },  -- scriptOpCodeGiveMagic, bank00 $3AB2
    [0xD7] = { name = "remove_magic", shape = "u8", handler = 0x3B3A },  -- scriptOpCodeRemoveMagicFromInventory, bank00 $3B3A
    [0xD8] = { name = "give_equipment", shape = "u8", handler = 0x3AC4 },  -- scriptOpCodeGiveEquipment, bank00 $3AC4
    [0xD9] = { name = "remove_equipment", shape = "u8", handler = 0x3B45 },  -- scriptOpCodeRemoveEquipmentFromInventory, bank00 $3B45
    [0xDA] = { name = "set_flag", shape = "u8", handler = 0x3BD0 },  -- scriptOpCodeSetFlag, bank00 $3BD0
    [0xDB] = { name = "clear_flag", shape = "u8", handler = 0x3BDA },  -- scriptOpCodeClearFlag, bank00 $3BDA
    [0xE0] = { name = "open_north_door", shape = "none", handler = 0x0FB4 },  -- scriptOpCodeOpenNorthDoor, bank00 $0FB4
    [0xE1] = { name = "close_north_door", shape = "none", handler = 0x0FBF },  -- scriptOpCodeCloseNorthDoor, bank00 $0FBF
    [0xE2] = { name = "open_south_door", shape = "none", handler = 0x0FCA },  -- scriptOpCodeOpenSouthDoor, bank00 $0FCA
    [0xE3] = { name = "close_south_door", shape = "none", handler = 0x0FD5 },  -- scriptOpCodeCloseSouthDoor, bank00 $0FD5
    [0xE4] = { name = "open_east_door", shape = "none", handler = 0x0F88 },  -- scriptOpCodeOpenEastDoor, bank00 $0F88
    [0xE5] = { name = "close_east_door", shape = "none", handler = 0x0F93 },  -- scriptOpCodeCloseEastDoor, bank00 $0F93
    [0xE6] = { name = "open_west_door", shape = "none", handler = 0x0F9E },  -- scriptOpCodeOpenWestDoor, bank00 $0F9E
    [0xE7] = { name = "close_west_door", shape = "none", handler = 0x0FA9 },  -- scriptOpCodeCloseWestDoor, bank00 $0FA9
    [0xEC] = { name = "run_room_script", shape = "none", handler = 0x0E73 },  -- scriptOpCodeRunRoomScript, bank00 $0E73
    [0xF0] = { name = "delay", shape = "u8", handler = 0x3BF9 },  -- scriptOpCodeDelay, bank00 $3BF9
    [0xF3] = { name = "load_room_instant", shape = "room_load", handler = 0x11CE },  -- scriptOpCodeLoadRoomInstant, bank00 $11CE
    [0xF4] = { name = "load_room", shape = "room_load", handler = 0x11B7 },  -- scriptOpCodeLoadRoom, bank00 $11B7
    [0xF1] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF2] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF5] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF6] = { name = "open_shop", shape = "u8", handler = 0x3C97 },  -- scriptOpCodeOpenShop, bank00 $3C97
    [0xF7] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xF8] = { name = "set_music", shape = "u8", handler = 0x119B },  -- scriptOpCodeSetMusic, bank00 $119B
    [0xF9] = { name = "sound_effect", shape = "u8", handler = 0x1194 },  -- scriptOpCodeSFX, bank00 $1194
    [0xFA] = { name = "full_heal", shape = "none", handler = 0x3947 },
    [0xFB] = { name = "shake_screen", shape = "none", handler = 0x0E8C },  -- scriptOpCodeShakeScreen, bank00 $0E8C
    [0xFC] = { name = "set_npc_types", shape = "u8", handler = 0x27F9 },  -- scriptOpCodeSetNPCTypes, bank00 $27F9
    [0xFD] = { name = "spawn_npc", shape = "u8", handler = 0x2820 },  -- scriptOpCodeSpawnNPC, bank00 $2820
}

-- The NPC script-movement families. The guest spells one block out eight times over -- once per NPC
-- row for objects 7..13 (scriptOpCodeNpc1..7) and once for the follower -- and every handler is the
-- same six instructions: `call checkForFollower / add A, row / ld C, A / ld A, behavior / call
-- scriptObjectBehaviorMove / ret`. So the row base and the operation offset are all that differ, and
-- both are stated here once instead of eighty times.
--
-- `handler` is the guest's own handler, checked against bank02 $4576 by
-- tools/check_room_script_opcodes.py; `behavior` is the byte the handler loads into A and
-- scriptObjectBehaviorMove ($2879) hands to bank03 objectBehaviorMove ($4B70), which stores it in the
-- NPC's runtime record. `npc` is the row number the handler adds to checkForFollower's answer, so a
-- mounted follower shifts it up one record exactly as bank00 $125F does.
--
-- `slot` is the offset within the row's opcode block: the guest leaves $x2/$x3 for
-- scriptOpCodeFullHealDummyFA and $xC-$xF for scriptOpCodeNOP, which is why a row's movement opcodes
-- are $10, $11, $16, $17, $18, $1A and $1B rather than nine consecutive bytes. The handler offsets are
-- the guest's own: NPC row N's block starts at $125C + (N - 1) * $74, so
-- scriptOpCodeNpc1StepForward is $125C and scriptOpCodeNpc7WalkSpeedDefault is $157C.
--
-- The tenth operation, set-position (slot $09), reads two one-based tile operands, so it has a shape of
-- its own (scriptNpcSetPosition 00:123E).
local MOVEMENT_ROW_STRIDE = 0x74
local MOVEMENT_OPERATIONS = {
    { slot = 0x00, offset = 0x00, follower_offset = 0x00, name = "npc_step_forward", behavior = 0x04 },
    { slot = 0x01, offset = 0x0C, follower_offset = 0x0D, name = "npc_step_backward", behavior = 0x05 },
    { slot = 0x06, offset = 0x18, follower_offset = 0x1A, name = "npc_face_right", behavior = 0x1C },
    { slot = 0x07, offset = 0x24, follower_offset = 0x27, name = "npc_face_left", behavior = 0x1D },
    { slot = 0x04, offset = 0x30, follower_offset = 0x34, name = "npc_face_up", behavior = 0x1E },
    { slot = 0x05, offset = 0x3C, follower_offset = 0x41, name = "npc_face_down", behavior = 0x1F },
    { slot = 0x08, offset = 0x48, follower_offset = 0x4E, name = "npc_delete" },
    { slot = 0x0A, offset = 0x5C, follower_offset = 0x6E, name = "npc_walk_speed_4", behavior = 0x0E },
    { slot = 0x0B, offset = 0x68, follower_offset = 0x7B, name = "npc_walk_speed_default",
        behavior = 0x0F },
}

-- No handler in this family reads a byte from the script pointer, so a decoded movement instruction is
-- exactly its opcode byte and `shape` is one shape for all of them.
--
-- `npc_row` is the row number the handler adds to checkForFollower's answer, so 0 is NPC 1 and 6 is
-- NPC 7. The follower's row loads C with $00 in place of an `add A, row`, so its row number is also 0
-- -- the guest really does send both it and NPC 1 to the same record -- and `follower` is what tells
-- the two apart, because the follower's handlers branch to noFollower while the NPC rows do not.
for _, operation in ipairs(MOVEMENT_OPERATIONS) do
    for row = 0, 6 do
        OP[0x10 + row * 0x10 + operation.slot] = {
            name = operation.name,
            shape = "npc_movement",
            handler = 0x125C + row * MOVEMENT_ROW_STRIDE + operation.offset,
            npc_row = row,
            follower = false,
            behavior = operation.behavior,
        }
    end
    -- The follower row is $90-$9B with its handlers at $1606-$168D: the same six instructions, with
    -- `ld C, $00` where the NPC rows add their row number and a `jr NZ, noFollower` in front of every
    -- operation but set-position, which steps over its two operands when there is no follower.
    OP[0x90 + operation.slot] = {
        name = operation.name,
        shape = "npc_movement",
        handler = 0x1606 + operation.follower_offset,
        npc_row = 0,
        follower = true,
        behavior = operation.behavior,
    }
end

-- scriptOpCodeNOP, bank00 $3f01: `call getNextScriptInstruction` and nothing else. The dispatch
-- table points 48 opcodes at it -- the gaps each NPC row leaves where a second walk-speed pair used
-- to be, plus a handful of spare slots -- so a script that reaches one of those slots runs on in
-- the guest. Refusing here would stop a script the game itself walks straight through, which is the
-- opposite of failing loudly: it would fail on an operation the guest defines as doing nothing.
for _, opcode in ipairs({
    0x05, 0x06, 0x07, 0x0D, 0x0E, 0x0F, 0x1C, 0x1D, 0x1E, 0x1F,
    0x2C, 0x2D, 0x2E, 0x2F, 0x3C, 0x3D, 0x3E, 0x3F, 0x4C, 0x4D,
    0x4E, 0x4F, 0x5C, 0x5D, 0x5E, 0x5F, 0x6C, 0x6D, 0x6E, 0x6F,
    0x7C, 0x7D, 0x7E, 0x7F, 0x9E, 0x9F, 0xA7, 0xA8, 0xB1, 0xB2,
    0xB3, 0xB4, 0xB5, 0xBB, 0xCD, 0xCE, 0xCF, 0xDF,
}) do
    OP[opcode] = { name = "nop", shape = "none", handler = 0x3F01 }
end

-- scriptOpCodeNpcNSetPosition: `checkForFollower / add A, row / ld C, A / call scriptNpcSetPosition`.
for row = 0, 6 do
    OP[0x19 + row * 0x10] = { name = "npc_set_position", shape = "npc_position",
        handler = 0x12AE + row * MOVEMENT_ROW_STRIDE, npc_row = row, follower = false }
end
OP[0x99] = { name = "npc_set_position", shape = "npc_position", handler = 0x1663, npc_row = 0, follower = true }

-- Operations the host performs (love/app/story_operations.lua); each names its handler in bank $00.
local HOST = {
    [0x81] = { "player_step_backward", "none", 0x15B7 },  -- scriptOpCodePlayerStepBackwards
    [0x84] = { "player_face_up", "none", 0x15E3 },  -- scriptOpCodePlayerDirectionUp
    [0x85] = { "player_face_down", "none", 0x15EF },  -- scriptOpCodePlayerDirectionDown
    [0x86] = { "player_face_right", "none", 0x15CB },  -- scriptOpCodePlayerDirectionRight
    [0x87] = { "player_face_left", "none", 0x15D7 },  -- scriptOpCodePlayerDirectionLeft
    [0x88] = { "set_fast_movement", "none", 0x0153 },  -- scriptOpCodeSetFastMovement
    [0x89] = { "clear_fast_movement", "none", 0x015E },  -- scriptOpCodeClearFastMovement
    [0x8A] = { "player_set_position", "pair", 0x15FB },  -- scriptOpCodePlayerSetPosition
    [0x8B] = { "player_jump", "u8", 0x0D1B },  -- scriptOpCodePlayerJump
    [0x8F] = { "wait_movement", "none", 0x168E },  -- scriptOpWaitWhileMovement
    [0x9C] = { "give_follower", "u8", 0x0F0A },  -- scriptOpCodeGiveFollower
    [0x9D] = { "give_follower", "u8", 0x0F14 },  -- scriptOpCodeGiveFollower_Dup
    [0xA2] = { "player_on_chocoboat", "none", 0x01B2 },  -- scriptOpCodePlayerOnChocobotWater
    [0xA3] = { "player_in_minecart", "none", 0x01D0 },  -- scriptOpCodePlayerInMinecart
    [0xA4] = { "player_normal_sprite", "none", 0x01C1 },  -- scriptOpCodeSetPlayerNormalSprite
    [0xA5] = { "player_hurt_sprite", "none", 0x01DC },  -- scriptOpCodeSetPlayerHurtSprite
    [0xA6] = { "player_laydown_sprite", "none", 0x01E8 },  -- scriptOpCodeSetPlayerLaydownSprite
    [0xA9] = { "check_can_open_map", "none", 0x0D5F },  -- scriptOpCodeCheckIfCanOpenMap
    [0xAA] = { "clear_player_attack", "none", 0x2F7F },  -- scriptOpCodeClearPlayerAttack
    [0xAC] = { "open_map", "none", 0x11E5 },  -- scriptOpCodeOpenMap
    [0xAD] = { "wait_map_close", "none", 0x0DBC },  -- scriptOpCodeWaitMapClose
    [0xAE] = { "close_map", "none", 0x11F8 },  -- scriptOpCodeCloseMap
    [0xAF] = { "change_into_empty_chest", "none", 0x2CE7 },  -- scriptOpCodeChangeIntoEmptyChest
    [0xB6] = { "letterbox_effect", "none", 0x0D8C },  -- scriptOpCodeSetLetterboxGraphicEffect
    [0xB7] = { "normal_effect", "none", 0x0D9B },  -- scriptOpCodeSetNormalGraphicEffect
    [0xB8] = { "dark_effect", "none", 0x1178 },  -- scriptOpCodeSetDarkGraphicEffect
    [0xB9] = { "clear_dark_effect", "none", 0x1186 },  -- scriptOpCodeClearDarkGraphicEffect
    [0xBE] = { "fade_to_white", "none", 0x10A7 },  -- scriptOpCodeFadeToWhite
    [0xC6] = { "name_entry", "none", 0x39C7 },  -- scriptOpCodeStartNameEntry
    [0xC8] = { "reset_game", "none", 0x3B9E },  -- scriptOpCodeResetGame
    [0xC9] = { "chest_script_1", "script_index", 0x390E },  -- scriptOpCodeSetChestOpenScript1
    [0xCA] = { "chest_script_2", "script_index", 0x3919 },  -- scriptOpCodeSetChestOpenScript2
    [0xCB] = { "chest_script_3", "script_index", 0x3924 },  -- scriptOpCodeSetChestOpenScript3
    [0xD3] = { "take_xp", "u16le", 0x3A14 },  -- scriptOpCodeTakeXP
    [0xDC] = { "text_speed_lock", "none", 0x3B50 },  -- scriptOpCodeTextSpeedLockOn
    [0xDD] = { "text_speed_unlock", "none", 0x3B5B },  -- scriptOpCodeTextSpeedLockOff
    [0xDE] = { "take_equipped_item", "none", 0x3B76 },  -- scriptOpCodeTakeEquipedItem
    [0xE8] = { "scroll_down", "none", 0x0F5A },  -- scriptOpCodeScrollRoomDown
    [0xE9] = { "scroll_up", "none", 0x0F71 },  -- scriptOpCodeScrollRoomUp
    [0xEA] = { "scroll_left", "none", 0x0F2C },  -- scriptOpCodeScrollRoomLeft
    [0xEB] = { "scroll_right", "none", 0x0F43 },  -- scriptOpCodeScrollRoomRight
    [0xEF] = { "set_next_room", "pair", 0x0E7F },  -- scriptOpCodeSetNextRoom
    [0xFE] = { "spawn_boss", "u8", 0x0E69 },  -- scriptOpCodeSpawnBoss
}
local HOST_NAMES = {}
for opcode, row in pairs(HOST) do
    OP[opcode] = { name = row[1], shape = row[2], handler = row[3], host = true }
    HOST_NAMES[row[1]] = true
end
OP[0xED] = { name = "run_exit_script", shape = "none", handler = 0x0E77 }  -- scriptOpCodeRunRoomExitScript
OP[0xEE] = { name = "run_all_killed_script", shape = "none", handler = 0x0E7B }  -- scriptOpCodeRunRoomAllKilledScript

return { table = OP, host_names = HOST_NAMES }

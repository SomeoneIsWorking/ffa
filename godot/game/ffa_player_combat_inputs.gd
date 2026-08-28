class_name FfaPlayerCombatInputs
extends RefCounted

## Decode the weapon-side inputs consumed by FFA's NPC damage path.
##
## The equipment table is read from the supplied ROM during setup and the returned dictionary is
## ordinary native state. The caller still owns the current player stat/equipment values; this
## owner does not guess a starting loadout or retain the ROM.
const EQUIPMENT_TABLE_OFFSET: int = 0xA1EA
const EQUIPMENT_RECORD_SIZE: int = 0x10
const EQUIPMENT_RECORD_COUNT: int = 46
const WEAPON_ELEMENTS_OFFSET: int = 0x0B
const WEAPON_BONUS_ELEMENTS_OFFSET: int = 0x0C
const WEAPON_AP_OFFSET: int = 0x0D

## `equipment_id` is FFA's one-based equipped-item value. `stat_power` is the current WRAM stat;
## `main_game_state` selects the evidenced 3/4 special-state adjustment.
static func decode_weapon(rom: PackedByteArray, equipment_id: int, stat_power: int,
		main_game_state: int = 0) -> Dictionary:
	var validation_error := _validate(rom, equipment_id, stat_power, main_game_state)
	if not validation_error.is_empty():
		return {"ok": false, "error": validation_error}
	var record_offset := EQUIPMENT_TABLE_OFFSET + (equipment_id - 1) * EQUIPMENT_RECORD_SIZE
	var weapon_ap: int = int(rom[record_offset + WEAPON_AP_OFFSET])
	var total_ap := (stat_power + weapon_ap) & 0xFF
	var effective_ap := (total_ap * 3) >> 2 if main_game_state == 5 else total_ap
	return {
		"ok": true,
		"equipment_id": equipment_id,
		"weapon_ap": weapon_ap,
		"total_ap": total_ap,
		"attack_power": effective_ap,
		"attack_elements": int(rom[record_offset + WEAPON_ELEMENTS_OFFSET]),
		"weapon_bonus_elements": int(rom[record_offset + WEAPON_BONUS_ELEMENTS_OFFSET]),
		"main_game_state": main_game_state,
	}

static func _validate(rom: PackedByteArray, equipment_id: int, stat_power: int,
		main_game_state: int) -> String:
	if equipment_id < 1 or equipment_id > EQUIPMENT_RECORD_COUNT:
		return "equipment_id must be in the FFA one-based range 1..46"
	if stat_power < 0 or stat_power > 0xFF:
		return "stat_power must be an unsigned 8-bit value"
	if main_game_state < 0 or main_game_state > 0xFF:
		return "main_game_state must be an unsigned 8-bit value"
	var record_end := EQUIPMENT_TABLE_OFFSET + equipment_id * EQUIPMENT_RECORD_SIZE
	if rom.size() < record_end:
		return "ROM is shorter than the selected equipment record"
	return ""

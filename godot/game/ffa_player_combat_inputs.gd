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
	var validation_error := _validate_record(rom, equipment_id)
	if not validation_error.is_empty():
		return {"ok": false, "error": validation_error}
	var record_offset := EQUIPMENT_TABLE_OFFSET + (equipment_id - 1) * EQUIPMENT_RECORD_SIZE
	var weapon_ap: int = int(rom[record_offset + WEAPON_AP_OFFSET])
	var attack := resolve_attack(weapon_ap, stat_power, main_game_state)
	if not attack.ok:
		return attack
	return {
		"ok": true,
		"equipment_id": equipment_id,
		"weapon_ap": weapon_ap,
		"total_ap": attack.total_ap,
		"attack_power": attack.attack_power,
		"attack_elements": int(rom[record_offset + WEAPON_ELEMENTS_OFFSET]),
		"weapon_bonus_elements": int(rom[record_offset + WEAPON_BONUS_ELEMENTS_OFFSET]),
		"main_game_state": main_game_state,
	}

static func resolve_attack(weapon_ap: int, stat_power: int, main_game_state: int = 0) -> Dictionary:
	if not _is_u8(weapon_ap) or not _is_u8(stat_power) or not _is_u8(main_game_state):
		return {"ok": false, "error": "weapon AP, Power, and main game state must be unsigned bytes"}
	var total_ap := (stat_power + weapon_ap) & 0xFF
	return {"ok": true, "total_ap": total_ap,
		"attack_power": (total_ap * 3) >> 2 if main_game_state == 5 else total_ap}

static func resolve_defense(stat_stamina: int, helm_defense: int, armor_defense: int) -> Dictionary:
	if not _is_u8(stat_stamina) or not _is_u8(helm_defense) or not _is_u8(armor_defense):
		return {"ok": false, "error": "Stamina, helm defense, and armor defense must be unsigned bytes"}
	return {"ok": true, "total_dp": (stat_stamina + helm_defense + armor_defense) & 0xFF}

static func resolve_totals(weapon_ap: int, stat_power: int, stat_stamina: int,
		helm_defense: int, armor_defense: int, main_game_state: int = 0) -> Dictionary:
	var attack := resolve_attack(weapon_ap, stat_power, main_game_state)
	var defense := resolve_defense(stat_stamina, helm_defense, armor_defense)
	if not attack.ok:
		return attack
	if not defense.ok:
		return defense
	return {"ok": true, "total_ap": attack.total_ap,
		"attack_power": attack.attack_power, "total_dp": defense.total_dp}

## Refresh the session's cached AP/DP projection after its authoritative stats change.
static func refresh_state(weapon_inputs: Dictionary, stats: Dictionary,
		equipment_definitions: Dictionary, inventory: RefCounted, main_game_state: int) -> Dictionary:
	if not weapon_inputs.has("weapon_ap") or not stats.has_all(["power", "stamina"]) or inventory == null:
		return {"ok": false, "error": "combat-total refresh requires weapon, stat, and inventory state"}
	var helm: Dictionary = equipment_definitions.get(inventory.equipped_helm_id, {})
	var armor: Dictionary = equipment_definitions.get(inventory.equipped_armor_id, {})
	var totals := resolve_totals(int(weapon_inputs.weapon_ap), int(stats.power), int(stats.stamina),
		int(helm.get("power", 0)), int(armor.get("power", 0)), main_game_state)
	if not totals.ok:
		return totals
	weapon_inputs.merge({"total_ap": totals.total_ap, "attack_power": totals.attack_power}, true)
	return {"ok": true, "total_ap": totals.total_ap, "attack_power": totals.attack_power,
		"total_dp": totals.total_dp}

static func _validate_record(rom: PackedByteArray, equipment_id: int) -> String:
	if equipment_id < 1 or equipment_id > EQUIPMENT_RECORD_COUNT:
		return "equipment_id must be in the FFA one-based range 1..46"
	var record_end := EQUIPMENT_TABLE_OFFSET + equipment_id * EQUIPMENT_RECORD_SIZE
	if rom.size() < record_end:
		return "ROM is shorter than the selected equipment record"
	return ""

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

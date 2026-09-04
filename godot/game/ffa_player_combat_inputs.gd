class_name FfaPlayerCombatInputs
extends RefCounted

## Derive the combat inputs consumed by the native player/NPC damage paths from the copied
## equipment definitions and authoritative equipped IDs. ROM table decoding belongs only to
## FfaItemDecoder; this owner contains no second parser.

const SPELL_BOOK_DAMAGE_IDS: Array[int] = [0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C]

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

## Mirror getSpellOrBookPower, getCurrentMagicPower, and getTotalMagicPower. Damage spell books
## `$17..$1c` use their public ID as base power; ordinary spells use record byte +$0c. The source
## first adds the level-up temporary Wisdom byte with wrap, then adds current Wisdom with saturation.
static func resolve_magic_power(equipped_id: int, spell_definitions: Dictionary, wisdom: int,
		level_up_wisdom: int) -> Dictionary:
	if equipped_id < 1 or equipped_id > 0x41 or not _is_u8(wisdom) or not _is_u8(level_up_wisdom):
		return {"ok": false, "error": "magic selection and Wisdom inputs are outside source byte ranges"}
	var base_power: int
	if equipped_id in SPELL_BOOK_DAMAGE_IDS:
		base_power = equipped_id
	elif equipped_id <= 8:
		var spell: Dictionary = spell_definitions.get(equipped_id, {})
		if spell.is_empty() or not _is_u8(int(spell.get("power", -1))):
			return {"ok": false, "error": "spell ID %d has no decoded magic power" % equipped_id}
		base_power = int(spell.power)
	else:
		return {"ok": false, "error": "item ID %d has no source magic-power path" % equipped_id}
	if base_power == 0:
		return {"ok": true, "base_power": 0, "current_magic_power": 0, "total_magic_power": 0}
	var current_magic_power := (base_power + level_up_wisdom) & 0xFF
	return {"ok": true, "base_power": base_power, "current_magic_power": current_magic_power,
		"total_magic_power": mini(current_magic_power + wisdom, 0xFF)}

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

## Project the temporary Power/Stamina values used by level-up status dialog `$1a` without
## mutating the session's authoritative combat inputs. A status override such as Moogle remains
## effective when current total DP differs from the unmodified base DP.
static func project_level_up_preview(current: Dictionary, stats: Dictionary,
		preview_stats: Dictionary) -> Dictionary:
	if not current.has_all(["attack_power", "base_dp", "total_dp"]) or \
			not stats.has_all(["power", "stamina"]) or \
			not preview_stats.has_all(["power", "stamina"]):
		return {"ok": false, "error": "level-up combat preview requires current totals and stats"}
	var attack_power := (int(current.attack_power) + int(preview_stats.power) - int(stats.power)) & 0xFF
	var preview_base_dp := (int(current.base_dp) + int(preview_stats.stamina) - int(stats.stamina)) & 0xFF
	var total_dp := preview_base_dp if int(current.total_dp) == int(current.base_dp) else int(current.total_dp)
	return {"ok": true, "attack_power": attack_power, "base_dp": preview_base_dp,
		"total_dp": total_dp}

## Derive every cached combat projection from authoritative equipped IDs and current stats.
## FFA's getEquippedElementalResistances mistakenly reads armor twice, so helmets do not
## contribute even when their offset-$c field is nonzero.
static func refresh_state(stats: Dictionary,
		equipment_definitions: Dictionary, inventory: RefCounted, main_game_state: int) -> Dictionary:
	if not stats.has_all(["power", "stamina"]) or inventory == null:
		return {"ok": false, "error": "combat refresh requires stat and inventory state"}
	var weapon: Dictionary = equipment_definitions.get(inventory.equipped_weapon_id, {})
	var helm: Dictionary = equipment_definitions.get(inventory.equipped_helm_id, {})
	var armor: Dictionary = equipment_definitions.get(inventory.equipped_armor_id, {})
	var shield: Dictionary = equipment_definitions.get(inventory.equipped_shield_id, {})
	if weapon.is_empty() or helm.is_empty() or armor.is_empty() or shield.is_empty():
		return {"ok": false,
			"error": "combat refresh requires equipped weapon, helm, armor, and shield definitions"}
	var totals := resolve_totals(int(weapon.get("power", 0)), int(stats.power), int(stats.stamina),
		int(helm.get("power", 0)), int(armor.get("power", 0)), main_game_state)
	if not totals.ok:
		return totals
	return {"ok": true, "equipment_id": int(inventory.equipped_weapon_id),
		"weapon_ap": int(weapon.get("power", 0)), "total_ap": totals.total_ap,
		"attack_power": totals.attack_power, "attack_elements": int(weapon.get("element_mask", 0)),
		"weapon_bonus_elements": int(weapon.get("bonus_mask", 0)), "total_dp": totals.total_dp,
		"elemental_resistances": int(armor.get("bonus_mask", 0)),
		"shield_elements": int(shield.get("element_mask", 0)), "main_game_state": main_game_state}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

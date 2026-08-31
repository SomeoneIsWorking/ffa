class_name FfaMagicDamageResolver
extends RefCounted

## Resolve FFA's item/spell NPC damage arithmetic from bank03:$4777..$4799.
##
## The caller provides the source-selected total magic power and elements. This owner preserves
## the distinct source rules: immunity uses attack elements, vulnerability uses the equipped
## weapon's bonus mask even for magic, state $05 reduces AP to 75%, and a full Will gauge doubles
## the base before applying its ordinary charge and random additions.

const MAX_CHARGE: int = 0x40
const CHARGE_DENOMINATOR: int = 0x40
const RANDOM_DENOMINATOR: int = 0x400
const SPECIAL_ATTACK_STATE: int = 0x05

static func resolve(input: Dictionary) -> Dictionary:
	var validation_error := _validate_input(input)
	if not validation_error.is_empty():
		return _failure(validation_error)
	var attack_power: int = int(input.attack_power)
	var magic_defense: int = int(input.magic_defense)
	var attack_elements: int = int(input.attack_elements)
	var weapon_bonus_elements: int = int(input.weapon_bonus_elements)
	var weakness_mask: int = int(input.weakness_mask)
	var immunity_mask: int = int(input.immunity_mask)
	var charge: int = int(input.charge)
	var random_byte: int = int(input.random_byte)
	var main_game_state: int = int(input.main_game_state)

	if (attack_elements & immunity_mask) != 0:
		return _result(0, true, false, magic_defense, attack_power, 0, 0, 0)
	var weakness_applied := (weapon_bonus_elements & weakness_mask) != 0
	var adjusted_magic_defense := magic_defense >> 2 if weakness_applied else magic_defense
	var special_attack_power := (attack_power * 3) >> 2 if main_game_state == SPECIAL_ATTACK_STATE else attack_power
	var base_damage := maxi(special_attack_power - adjusted_magic_defense, 0)
	if base_damage == 0:
		return _result(0, false, weakness_applied, adjusted_magic_defense, special_attack_power, 0, 0, 0)
	var full_will_doubled := charge == MAX_CHARGE
	var charged_base := base_damage * 2 if full_will_doubled else base_damage
	var charge_contribution := floori(float(charged_base * charge) / CHARGE_DENOMINATOR)
	var random_contribution := floori(float(charged_base * random_byte) / RANDOM_DENOMINATOR)
	return _result(charged_base + charge_contribution + random_contribution, false, weakness_applied,
		adjusted_magic_defense, special_attack_power, charged_base, charge_contribution,
		random_contribution, full_will_doubled)

static func _result(queued_damage: int, elementally_immune: bool, weakness_applied: bool,
		adjusted_magic_defense: int, special_attack_power: int, base_damage: int,
		charge_contribution: int, random_contribution: int, full_will_doubled: bool = false) -> Dictionary:
	return {"ok": true, "queued_damage": queued_damage, "elementally_immune": elementally_immune,
		"weakness_applied": weakness_applied, "adjusted_magic_defense": adjusted_magic_defense,
		"special_attack_power": special_attack_power, "base_damage": base_damage,
		"full_will_doubled": full_will_doubled, "charge_contribution": charge_contribution,
		"random_contribution": random_contribution}

static func _validate_input(input: Dictionary) -> String:
	var required_keys := ["attack_power", "magic_defense", "attack_elements", "weapon_bonus_elements",
		"weakness_mask", "immunity_mask", "charge", "random_byte", "main_game_state"]
	for key in required_keys:
		if not input.has(key):
			return "magic damage input is missing '%s'" % key
		if typeof(input[key]) != TYPE_INT or not _is_u8(int(input[key])):
			return "%s must be an unsigned 8-bit integer" % key
	if int(input.charge) > MAX_CHARGE:
		return "charge must be in the evidenced range 0..$40"
	return ""

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

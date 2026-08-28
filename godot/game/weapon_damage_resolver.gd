class_name FfaWeaponDamageResolver
extends RefCounted

## Evidence-backed physical weapon damage arithmetic from FFA's NPC weapon path.
##
## This owner accepts the already-resolved AP operand and the target's physical defense.  The
## caller's AP selection (including specialAttack2Power75inHLNpc at bank 03:$4985) is outside this
## contract.  Every value that the ROM obtains from an omitted owner is therefore required here;
## this resolver never invents a default or calls a global RNG.

const MAX_CHARGE: int = 0x40
const CHARGE_DENOMINATOR: int = 0x40
const RANDOM_DENOMINATOR: int = 0x400

## Resolve one physical weapon hit into the scalar that a caller may queue.
##
## Required input keys, all integer-valued:
##   attack_power          effective AP in the HL operand (0..$ff)
##   physical_defense      target DP from its stat record (0..$ff)
##   attack_elements       result of getPlayerAttackElements
##   weapon_bonus_elements result of getEquippedWeaponBonusTypes_wrapped
##   weakness_mask         target stat-record weakness mask
##   immunity_mask         target stat-record immunity mask
##   charge                wCurrentPlayerAttackWillCharge (0..$40)
##   random_byte           injected result of getRandomByte (0..$ff)
##
## The return value is data only.  `queued_damage` is not applied to a target and this owner makes
## no statement about shields, facing/direction, hit timing, or deferred-damage scheduling.
static func resolve(input: Dictionary) -> Dictionary:
	var validation_error := _validate_input(input)
	if not validation_error.is_empty():
		return _failure(validation_error)

	var attack_power: int = int(input["attack_power"])
	var physical_defense: int = int(input["physical_defense"])
	var attack_elements: int = int(input["attack_elements"])
	var weapon_bonus_elements: int = int(input["weapon_bonus_elements"])
	var weakness_mask: int = int(input["weakness_mask"])
	var immunity_mask: int = int(input["immunity_mask"])
	var charge: int = int(input["charge"])
	var random_byte: int = int(input["random_byte"])

	# bank 03:$4702 calls testNpcElementalImmunity before reading DP.  Its implementation at
	# bank 03:$4955 reads the target stats pointer at runtime +$10, then tests attack elements
	# against stat-record byte +$04.  An overlap exits through the immune path, before damage math.
	if (attack_elements & immunity_mask) != 0:
		return {
			"ok": true,
			"queued_damage": 0,
			"elementally_immune": true,
			"weakness_applied": false,
			"adjusted_physical_defense": physical_defense,
			"base_damage": 0,
			"charge_contribution": 0,
			"random_contribution": 0,
		}

	# getEnemyDPIncludingVulnerability at bank 03:$496e reads DP at stat-record byte +$07 and
	# weakness at byte +$03.  When the weapon bonus mask overlaps weakness, the routine executes
	# `srl E` twice, so this is integer DP / 4.  The two masks remain separate because the ROM gets
	# them from two different owners/routines.
	var weakness_applied := (weapon_bonus_elements & weakness_mask) != 0
	var adjusted_physical_defense := physical_defense >> 2 if weakness_applied else physical_defense

	# calculateWeaponDamageToNPC at bank 03:$499b clears D, subtracts DE from HL with
	# sub_HL_DE, and returns zero for AP <= DP (the negative branch explicitly loads HL=$0000).
	var base_damage := maxi(attack_power - adjusted_physical_defense, 0)
	if base_damage == 0:
		return {
			"ok": true,
			"queued_damage": 0,
			"elementally_immune": false,
			"weakness_applied": weakness_applied,
			"adjusted_physical_defense": adjusted_physical_defense,
			"base_damage": 0,
			"charge_contribution": 0,
			"random_contribution": 0,
		}

	# At bank 03:$49a4 the ROM loads wCurrentPlayerAttackWillCharge from $cf63, multiplies the
	# base by it with MultiplyHL_by_A (bank 00:$2b7b), then shifts the 24-bit result left twice and
	# keeps the high byte.  For the documented $00..$40 charge range, that is floor(base*charge/64).
	var charge_contribution: int = floori(float(base_damage * charge) / CHARGE_DENOMINATOR)

	# add25rndDEtoHL_3 at bank 03:$49f6 calls getRandomByte at bank 00:$2b1e, multiplies the
	# original base by A at bank 00:$2b7b, shifts H right twice, and uses that byte as the added
	# amount.  With byte operands this is exactly floor(base*random_byte/1024), not a host RNG call.
	var random_contribution: int = floori(float(base_damage * random_byte) / RANDOM_DENOMINATOR)
	var queued_damage: int = base_damage + charge_contribution + random_contribution
	return {
		"ok": true,
		"queued_damage": queued_damage,
		"elementally_immune": false,
		"weakness_applied": weakness_applied,
		"adjusted_physical_defense": adjusted_physical_defense,
		"base_damage": base_damage,
		"charge_contribution": charge_contribution,
		"random_contribution": random_contribution,
	}

static func _validate_input(input: Dictionary) -> String:
	var required_keys := [
		"attack_power", "physical_defense", "attack_elements", "weapon_bonus_elements",
		"weakness_mask", "immunity_mask", "charge", "random_byte",
	]
	for key in required_keys:
		if not input.has(key):
			return "weapon damage input is missing '%s'" % key

	for key in [
		"attack_power", "physical_defense", "attack_elements", "weapon_bonus_elements",
		"weakness_mask", "immunity_mask", "charge", "random_byte",
	]:
		if typeof(input[key]) != TYPE_INT:
			return "%s must be an integer" % key
		if not _is_u8(int(input[key])):
			return "%s must be an unsigned 8-bit value" % key

	if int(input["charge"]) > MAX_CHARGE:
		return "charge must be in the evidenced range 0..$40"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

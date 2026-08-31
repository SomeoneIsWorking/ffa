class_name FfaNativeGameStatusText
extends RefCounted

## Formats the native session's presentation-only status text.

static func compose(context: Dictionary) -> String:
	var combat_status := ""
	var attack_runtime: RefCounted = context.attack_runtime
	if attack_runtime != null and attack_runtime.is_active():
		combat_status = "\n%s sword frame %d" % ["Special" if attack_runtime.last_attack_was_special else "Normal",
			attack_runtime.display_step()]
	if attack_runtime != null and attack_runtime.last_hit_target >= 0:
		combat_status += "\nHit NPC $%02X (queued %d)" % [attack_runtime.last_hit_target, attack_runtime.last_hit_damage]
	var player_damage: Dictionary = context.player_damage
	if not player_damage.is_empty():
		combat_status += "\nTouched for %d (timer %d)" % [int(player_damage.damage), int(context.damage_timer)]
	var projectile_damage: Dictionary = context.projectile_damage
	if not projectile_damage.is_empty():
		combat_status += "\nProjectile for %d (timer %d)" % [int(projectile_damage.damage), int(context.damage_timer)]
	combat_status += _item_status(context.item_use)
	combat_status += _spell_status(context.spell_cast)
	var status_tick: Dictionary = context.status_tick
	if int(status_tick.get("damage", 0)) != 0:
		combat_status += "\nPoison damage %d" % int(status_tick.damage)
	if int(status_tick.get("healing", 0)) != 0:
		combat_status += "\nFuji healing %d" % int(status_tick.healing)
	var npc_actor: RefCounted = context.npc_actor
	if npc_actor != null and npc_actor.blocked_on_opaque_action:
		combat_status += "\nNPC action $%02X needs object-jump port" % npc_actor.current_action
	var player: RefCounted = context.player
	var vitals: RefCounted = context.vitals
	var mana: RefCounted = context.mana
	var weapon_inputs: Dictionary = context.weapon_inputs
	return "FFA native\nHP: %d/%d · MP: %d/%d · DP: %d · AP: %d\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrows move · Z/X attack · C item · V spell · M menu%s" % [
		vitals.current_hp, vitals.max_hp, mana.current_mana, mana.max_mana, int(context.player_defense),
		int(weapon_inputs.attack_power), player.position.x, player.position.y, player.position.z,
		player.tick_count, combat_status]

static func _item_status(item_use: Dictionary) -> String:
	if item_use.is_empty():
		return ""
	if not bool(item_use.get("ok", false)):
		return "\nItem unavailable: %s" % String(item_use.get("error", "unknown"))
	var status := "\nItem $%02X restored %d HP/%d MP (%d left)" % [int(item_use.item_id),
		int(item_use.restored), int(item_use.mana_restored), int(item_use.remaining)]
	return status + ("\nCleared status $%02X" % int(item_use.status_cleared) if
		int(item_use.get("status_cleared", 0)) != 0 else "")

static func _spell_status(spell_cast: Dictionary) -> String:
	if spell_cast.is_empty():
		return ""
	if not bool(spell_cast.get("ok", false)):
		return "\nSpell unavailable: %s" % String(spell_cast.get("error", "unknown"))
	var status := "\nSpell $%02X restored %d HP (%d MP left)" % [int(spell_cast.spell_id),
		int(spell_cast.restored), int(spell_cast.mana_remaining)]
	return status + ("\nCleared status $%02X" % int(spell_cast.status_cleared) if
		int(spell_cast.get("status_cleared", 0)) != 0 else "")

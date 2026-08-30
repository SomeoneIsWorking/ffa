extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const ProjectileDecoder = preload("res://godot/assets/ffa_projectile_decoder.gd")
const ItemDecoder = preload("res://godot/assets/ffa_item_decoder.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
const DamageResolver = preload("res://godot/game/weapon_damage_resolver.gd")
const NewGameState = preload("res://godot/game/new_game_state.gd")
const PlayerVitals = preload("res://godot/game/player_vitals.gd")
const PlayerMana = preload("res://godot/game/player_mana.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const EnemyContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const EnemyProjectileDamage = preload("res://godot/game/enemy_projectile_damage.gd")
const NativeNpcRoster = preload("res://godot/app/native_npc_roster.gd")
const NativeProjectileRoster = preload("res://godot/app/native_npc_projectile_roster.gd")
const WillCharge = preload("res://godot/game/will_charge.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const PlayerCombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const ItemEffects = preload("res://godot/game/item_effects.gd")
const SpellEffects = preload("res://godot/game/spell_effects.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const ScriptEvents = preload("res://godot/game/native_script_events.gd")
const AuthoredEventRunner = preload("res://godot/game/native_authored_event_runner.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const SaveController = preload("res://godot/game/native_save_controller.gd")
const NativeMenuState = preload("res://godot/game/native_menu.gd")
const PhysicalInput = preload("res://godot/app/physical_input.gd")
const PlayerState = preload("res://godot/game/player_state.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")

@onready var world = $World
@onready var prop_collision = $PropCollision
@onready var player_marker: Sprite3D = $Player
@onready var rabite_marker: Sprite3D = $Rabite
@onready var npc_marker_parent: Node3D = $NpcActors
@onready var projectile_marker_parent: Node3D = $Projectiles
@onready var status_label: Label = $Hud/Status
@onready var menu_overlay: Control = $Hud/MenuOverlay

var _player: RefCounted
var _driver: RefCounted
var _floor_query: Callable
var _rom: PackedByteArray
var _rom_error := ""

# FFA's title path does not have one canonical RNG seed: save-integrity register results seed it,
# then every VBlank advances it before gameplay. The native product chooses one explicit stable
# seed so identical new games remain deterministic; loaded games restore their saved pair.
const NATIVE_NEW_GAME_RANDOM_STATE := Vector2i(0, 0)
var _sword_attack_frame: Dictionary = {}
var _sword_streams: Array = []
var _rabite_definition: Dictionary = {}
var _rabite_stats: Dictionary = {}
var _npc_definitions: Dictionary = {}
var _npc_stats_by_index: Dictionary = {}
var _npc_behavior_table: Dictionary = {}
var _projectile_definition: Dictionary = {}
var _item_definitions: Dictionary = {}
var _spell_definitions: Dictionary = {}
var _equipment_definitions: Dictionary = {}
var _inventory: RefCounted
var _menu: RefCounted
var _save_controller: RefCounted
var _player_vitals: RefCounted
var _player_mana: RefCounted
var _player_status: RefCounted
var _progression: RefCounted
var _script_events: RefCounted
var _event_runner: RefCounted
var _player_stats: Dictionary = {}
var _player_defense: int = 0
var _main_game_state: int = 0
var _player_damage_timer: int = 0
var _player_defeated: bool = false
var _will_charge: RefCounted
var _random_state: RefCounted
var _npc_roster: RefCounted
var _projectile_roster: RefCounted
var _weapon_inputs: Dictionary = {}
var _target_state: RefCounted
var _npc_actor: RefCounted
var _active_attack: RefCounted
var _targets: Array[Dictionary] = []
var _last_hit_target: int = -1
var _last_hit_damage: int = -1
var _last_random_byte: int = -1
var _last_attack_charge: int = 0
var _last_attack_was_special: bool = false
var _last_damage_application: Dictionary = {}
var _last_player_damage: Dictionary = {}
var _last_projectile_damage: Dictionary = {}
var _last_item_use: Dictionary = {}
var _last_spell_cast: Dictionary = {}
var _last_status_tick: Dictionary = {}
## Equipment elemental-resistance decoding is not yet ported; zero is the explicit native setup.
var _player_elemental_resistances: int = 0
var _physical_input: RefCounted = PhysicalInput.new()

func _ready() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_rom_error = loaded.error
		status_label.text = "FFA ROM required\n%s" % _rom_error
		set_process(false)
		return
	_rom = loaded.bytes
	_sword_attack_frame = AttackFrameDecoder.decode_sword_frame(_rom)
	if not _sword_attack_frame.ok:
		_rom_error = "sword attack frame failed: %s" % _sword_attack_frame.error
		status_label.text = _rom_error
		set_process(false)
		return
	_sword_streams.clear()
	for stream_offset in _sword_attack_frame.stream_offsets:
		var stream := AttackFrameDecoder.decode_stream(_rom, stream_offset)
		if not stream.ok:
			_rom_error = "sword attack stream failed: %s" % stream.error
			status_label.text = _rom_error
			set_process(false)
			return
		_sword_streams.append(stream.records)
	_rabite_definition = NpcDecoder.decode_rabite_definition(_rom)
	if not _rabite_definition.ok:
		_rom_error = "Rabite presentation failed: %s" % _rabite_definition.error
		status_label.text = _rom_error
		set_process(false)
		return
	_rabite_stats = NpcDecoder.decode_stats(_rom, int(_rabite_definition.stat_table_index))
	if not _rabite_stats.ok:
		_rom_error = "Rabite stats failed: %s" % _rabite_stats.error
		status_label.text = _rom_error
		set_process(false)
		return
	_projectile_definition = ProjectileDecoder.decode_definition(_rom, int(_rabite_stats.projectile_type))
	if not _projectile_definition.ok:
		_rom_error = "Rabite projectile failed: %s" % _projectile_definition.error
		status_label.text = _rom_error
		set_process(false)
		return
	var actor_source := NativeNpcRoster.load_from_file()
	if not actor_source.ok:
		_rom_error = "native actor source failed: %s" % actor_source.error
		status_label.text = _rom_error
		set_process(false)
		return
	var behavior_table := NpcDecoder.decode_behavior_table(_rom)
	if not behavior_table.ok:
		_rom_error = "NPC behavior table failed: %s" % behavior_table.error
		status_label.text = _rom_error
		set_process(false)
		return
	_npc_behavior_table = behavior_table.rows
	for entry in actor_source.entries:
		var actor_id: int = int(NativeNpcRoster.ACTOR_IDS[entry.kind])
		if not _npc_definitions.has(actor_id):
			var definition := NpcDecoder.decode_actor_definition(_rom, actor_id)
			if not definition.ok:
				_rom_error = "NPC %s definition failed: %s" % [entry.kind, definition.error]
				status_label.text = _rom_error
				set_process(false)
				return
			_npc_definitions[actor_id] = definition
		var selected_definition: Dictionary = _npc_definitions[actor_id]
		var stat_index: int = int(selected_definition.stat_table_index)
		if not _npc_stats_by_index.has(stat_index):
			var stats := NpcDecoder.decode_stats(_rom, stat_index)
			if not stats.ok:
				_rom_error = "NPC %s stats failed: %s" % [entry.kind, stats.error]
				status_label.text = _rom_error
				set_process(false)
				return
			_npc_stats_by_index[stat_index] = stats
	var item_tables := ItemDecoder.decode_tables(_rom)
	if not item_tables.ok:
		_rom_error = "FFA item tables failed: %s" % item_tables.error
		status_label.text = _rom_error
		set_process(false)
		return
	_item_definitions = item_tables.items
	_spell_definitions = item_tables.spells
	_equipment_definitions = item_tables.equipment
	var new_game_state := NewGameState.create(_equipment_definitions)
	if not new_game_state.ok:
		_rom_error = "FFA new-game state failed: %s" % new_game_state.error
		status_label.text = _rom_error
		set_process(false)
		return
	var inventory_result := Inventory.create(_item_definitions, _spell_definitions, _equipment_definitions)
	if not inventory_result.ok:
		_rom_error = "native inventory setup failed: %s" % inventory_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_inventory = inventory_result.inventory
	_menu = NativeMenuState.new(_inventory)
	_save_controller = SaveController.new(Callable(self, "native_snapshot"),
		Callable(self, "_restore_native_snapshot"))
	var loadout_result: Dictionary = _inventory.install_equipped_loadout(new_game_state.equipment)
	if not loadout_result.ok:
		_rom_error = "FFA new-game equipment failed: %s" % loadout_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_weapon_inputs = PlayerCombatInputs.decode_weapon(_rom, int(_inventory.equipped_weapon_id),
		int(new_game_state.stats.power), int(new_game_state.main_game_state))
	if not _weapon_inputs.ok:
		_rom_error = "weapon setup failed: %s" % _weapon_inputs.error
		status_label.text = _rom_error
		set_process(false)
		return
	var random_table := _rom.slice(RandomState.TABLE_OFFSET,
		RandomState.TABLE_OFFSET + RandomState.TABLE_SIZE)
	_random_state = RandomState.new(random_table, NATIVE_NEW_GAME_RANDOM_STATE.x,
		NATIVE_NEW_GAME_RANDOM_STATE.y)
	if not _random_state.is_valid():
		_rom_error = "native random setup is invalid"
		status_label.text = _rom_error
		set_process(false)
		return
	_player_vitals = PlayerVitals.new(int(new_game_state.vitals.current_hp),
		int(new_game_state.vitals.max_hp))
	_player_mana = PlayerMana.new(int(new_game_state.vitals.current_mana),
		int(new_game_state.vitals.max_mana))
	if not _player_mana.validation_error.is_empty():
		_rom_error = "native mana setup failed: %s" % _player_mana.validation_error
		status_label.text = _rom_error
		set_process(false)
		return
	_player_status = PlayerStatus.new()
	if not _player_status.validation_error.is_empty():
		_rom_error = "native status setup failed: %s" % _player_status.validation_error
		status_label.text = _rom_error
		set_process(false)
		return
	_progression = Progression.new(int(new_game_state.progression.level),
		int(new_game_state.progression.experience), int(new_game_state.progression.money))
	if not _progression.validation_error.is_empty():
		_rom_error = "native progression setup failed: %s" % _progression.validation_error
		status_label.text = _rom_error
		set_process(false)
		return
	_script_events = ScriptEvents.new(_progression, _inventory)
	_event_runner = AuthoredEventRunner.new(_script_events)
	_player_stats = new_game_state.stats.duplicate(true)
	_player_defense = int(new_game_state.total_dp)
	_main_game_state = int(new_game_state.main_game_state)
	_will_charge = WillCharge.new(int(new_game_state.will_charge), int(new_game_state.will_subpoint))
	var rabite_error: Error = rabite_marker.load_from_definition(_rabite_definition)
	if rabite_error != OK:
		_rom_error = "Rabite presentation failed: %s" % error_string(rabite_error)
		status_label.text = _rom_error
		set_process(false)
		return
	var billboard_error: Error = player_marker.load_from_rom(_rom)
	if billboard_error != OK:
		_rom_error = "player presentation failed: %s" % error_string(billboard_error)
		status_label.text = _rom_error
		set_process(false)
		return

	# Every presentation and attack definition is now owned by native Godot state.  Do not retain
	# the source image beyond initialization: gameplay must not become a hidden ROM reader.
	_rom = PackedByteArray()
	var authored_spawn: Variant = world.authored_spawn()
	if not authored_spawn is Vector3:
		_rom_error = "authored native spawn is missing from the world source"
		status_label.text = _rom_error
		set_process(false)
		return
	_player = PlayerState.new(authored_spawn)
	_floor_query = Callable(self, "_floor_for_step")
	var roster_result := NativeNpcRoster.create(actor_source.entries, _npc_definitions, _npc_stats_by_index,
		_npc_behavior_table, _random_state, _floor_query, npc_marker_parent, rabite_marker)
	if not roster_result.ok:
		_rom_error = "native actor roster failed: %s" % roster_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_npc_roster = roster_result.roster
	var projectile_roster_result := NativeProjectileRoster.create(_projectile_definition, _floor_query,
		projectile_marker_parent)
	if not projectile_roster_result.ok:
		_rom_error = "native projectile roster failed: %s" % projectile_roster_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_projectile_roster = projectile_roster_result.roster
	_npc_actor = _npc_roster.actors[0]
	_target_state = _npc_roster.records[0].target
	_targets = _npc_roster.targets
	_driver = FixedStepDriver.new()
	_sync_target_state()
	menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
	_update_presentation()

func _process(delta: float) -> void:
	if _player == null:
		return
	_driver.advance(delta, Callable(self, "_fixed_tick"))
	_update_presentation()

func _fixed_tick(injected_held_buttons: int = -1) -> void:
	if _player_defeated:
		return
	var held: int = _physical_input.sample_keyboard() if injected_held_buttons < 0 else injected_held_buttons
	var menu_result: Dictionary = _menu.handle_input(held)
	if bool(menu_result.blocks_gameplay):
		_player.synchronize_input(held)
		if menu_result.has("command"):
			var command_result: Dictionary = execute_native_save_command(menu_result.command)
			_menu.apply_command_result(command_result)
		menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
		return
	if _event_runner != null and _event_runner.is_running():
		var event_result: Dictionary = _event_runner.tick()
		if not event_result.ok:
			_rom_error = "native authored event failed: %s" % String(event_result.get("error", "unknown"))
			status_label.text = _rom_error
			set_process(false)
			return
		menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
		return
	if _player_damage_timer > 0:
		_player_damage_timer -= 1
	_will_charge.tick(int(_player_stats.will))
	var dispatch_requested: bool = _player.tick(held, _floor_query, _active_attack != null and _active_attack.active)
	if (_player.last_input.newly_pressed_buttons & InputFrame.ITEM) != 0:
		_use_equipped_item()
	if (_player.last_input.newly_pressed_buttons & InputFrame.SPELL) != 0:
		_cast_equipped_spell()
	_tick_npc_actor()
	_tick_projectiles()
	_sync_target_state()
	menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
	_try_enemy_contact_damage()
	_tick_player_status()
	if dispatch_requested:
		_start_sword_attack()
	if _active_attack != null and _active_attack.active:
		_active_attack.tick()
		_resolve_active_attack_hit()
		if not _active_attack.active:
			_player.finish_attack_dispatch(false)
	_sync_target_state()

func _tick_npc_actor() -> void:
	var player_source: Variant = world.source_pixel_position(_player.position)
	if not player_source is Vector2i:
		_rom_error = "native player source coordinate conversion failed"
		status_label.text = _rom_error
		set_process(false)
		return
	var result: Dictionary = _npc_roster.tick(Callable(world, "source_pixel_position"), player_source,
		_player_vitals.current_hp)
	if not result.ok:
		_rom_error = "native NPC roster failed: %s" % result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_last_damage_application = {}
	for request in result.spawn_requests:
		var spawned: Dictionary = _projectile_roster.spawn(request.position, int(request.direction),
			int(request.owner_object_id), int(request.projectile_type))
		if not spawned.ok:
			_rom_error = "native projectile spawn failed: %s" % spawned.error
			status_label.text = _rom_error
			set_process(false)
			return
	for actor_result in result.results:
		if actor_result.has("damage_application"):
			_last_damage_application = actor_result.damage_application
			break

func _tick_projectiles() -> void:
	if _projectile_roster == null:
		return
	var result: Dictionary = _projectile_roster.tick(_player.position)
	if not result.ok:
		_rom_error = "native projectile roster failed: %s" % result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_last_projectile_damage = {}
	if _player_damage_timer != 0:
		return
	for hit in result.hits:
		_apply_enemy_projectile_damage(hit)
		break

func _apply_enemy_projectile_damage(hit: Dictionary) -> void:
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		_rom_error = "native random state failed during projectile damage: %s" % random_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	var damage := EnemyProjectileDamage.resolve(int(hit.power), int(hit.element),
		int(hit.status_effect), _player_defense, _player_elemental_resistances,
		int(random_result.value))
	if not damage.ok:
		_rom_error = "native projectile damage resolution failed: %s" % damage.error
		status_label.text = _rom_error
		set_process(false)
		return
	var applied: Dictionary = _player_vitals.subtract_damage(int(damage.damage))
	if not applied.ok:
		_rom_error = "native player projectile damage application failed: %s" % applied.error
		status_label.text = _rom_error
		set_process(false)
		return
	_player_damage_timer = int(damage.damage_timer)
	_last_projectile_damage = damage.duplicate()
	_last_projectile_damage["random_byte"] = int(random_result.value)
	_last_projectile_damage["remaining_hp"] = int(applied.remaining_hp)
	var status_result := _resolve_status_after_hit(int(hit.status_effect), int(damage.damage))
	if not status_result.ok:
		_rom_error = "native projectile status resolution failed: %s" % status_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_last_projectile_damage["status_inflicted"] = int(status_result.inflicted)
	if status_result.has("random_byte"):
		_last_projectile_damage["status_random_byte"] = int(status_result.random_byte)
	if applied.defeated:
		_player_defeated = true
		player_marker.visible = false

func _use_equipped_item() -> void:
	_last_item_use = {}
	if _inventory == null or _inventory.equipped_item_id == Inventory.EMPTY_ID:
		_last_item_use = {"ok": false, "error": "no item equipped"}
		return
	var item_id: int = _inventory.equipped_item_id & 0x7F
	var effect: Dictionary = ItemEffects.resolve_consumable(item_id, _item_definitions)
	if not effect.ok:
		_last_item_use = effect
		return
	var consumed: Dictionary = _inventory.consume_equipped_item()
	if not consumed.ok:
		_last_item_use = consumed
		return
	var restored: Dictionary = _player_vitals.restore_health(int(effect.restore_hp))
	if not restored.ok:
		_last_item_use = restored
		return
	var mana_restored: Dictionary = _player_mana.restore(int(effect.restore_mana))
	if not mana_restored.ok:
		_last_item_use = mana_restored
		return
	var status_cleared: Dictionary = _player_status.clear(int(effect.clear_status_mask))
	if not status_cleared.ok:
		_last_item_use = status_cleared
		return
	_last_item_use = {
		"ok": true,
		"item_id": item_id,
		"restored": restored.restored,
		"mana_restored": mana_restored.restored,
		"remaining": consumed.remaining,
		"removed": consumed.removed,
		"status_cleared": status_cleared.removed,
	}

func _cast_equipped_spell() -> void:
	_last_spell_cast = {}
	if _inventory == null or _inventory.equipped_magic_id == Inventory.EMPTY_ID:
		_last_spell_cast = {"ok": false, "error": "no spell equipped"}
		return
	var spell_id: int = _inventory.equipped_magic_id & 0x7F
	var definition: Dictionary = _spell_definitions.get(spell_id, {})
	if definition.is_empty():
		_last_spell_cast = {"ok": false, "error": "spell ID %d is not decoded" % spell_id}
		return
	if spell_id != SpellEffects.CURE_SPELL_ID and spell_id != SpellEffects.HEAL_SPELL_ID:
		_last_spell_cast = {"ok": false, "error": "spell ID %d has no ported native effect" % spell_id}
		return
	var cost: int = int(definition.get("mana_cost", 0))
	if not _player_mana.can_spend(cost):
		_last_spell_cast = {"ok": false, "error": "not enough mana"}
		return
	var random_byte := 0
	if spell_id == SpellEffects.CURE_SPELL_ID:
		var random_result: Dictionary = _random_state.next_byte()
		if not random_result.ok:
			_last_spell_cast = random_result
			return
		random_byte = int(random_result.value)
	var effect: Dictionary = SpellEffects.resolve(spell_id, _spell_definitions,
		int(_player_stats.wisdom), _will_charge.charge, random_byte)
	if not effect.ok:
		_last_spell_cast = effect
		return
	if not _player_mana.spend(cost):
		_last_spell_cast = {"ok": false, "error": "mana changed before spell cast"}
		return
	var charge_used: int = _will_charge.consume() if bool(effect.consume_will) else 0
	var restored: Dictionary = _player_vitals.restore_health(int(effect.restore_hp))
	if not restored.ok:
		_last_spell_cast = restored
		return
	var status_cleared: Dictionary = _player_status.clear(int(effect.clear_status_mask))
	if not status_cleared.ok:
		_last_spell_cast = status_cleared
		return
	_last_spell_cast = {
		"ok": true,
		"spell_id": spell_id,
		"mana_cost": cost,
		"mana_remaining": _player_mana.current_mana,
		"will_used": charge_used,
		"restored": restored.restored,
		"random_byte": random_byte if spell_id == SpellEffects.CURE_SPELL_ID else -1,
		"status_cleared": status_cleared.removed,
	}

func _sync_target_state() -> void:
	if _npc_roster == null:
		return
	_npc_roster.sync(Callable(self, "_project_for_presentation"))

func _start_sword_attack() -> void:
	_last_hit_target = -1
	_last_hit_damage = -1
	_last_random_byte = -1
	_last_attack_was_special = _will_charge.charge == WillCharge.MAX_CHARGE
	_last_attack_charge = _will_charge.consume()
	var holding_direction: bool = _player.last_input.direction_by_priority() != InputFrame.Direction.NONE
	var stream_index: int = ActiveAttack.stream_index(_player.facing, holding_direction,
		_last_attack_was_special)
	if stream_index < 0 or stream_index >= _sword_streams.size():
		_rom_error = "sword attack stream index %d is not initialized" % stream_index
		status_label.text = _rom_error
		set_process(false)
		return
	var attack := ActiveAttack.new()
	var stream_records: Array[Dictionary] = _sword_streams[stream_index]
	if not attack.begin(_sword_attack_frame, stream_records, _player.facing, _player.position):
		_rom_error = "sword attack timeline could not start"
		status_label.text = _rom_error
		set_process(false)
		return
	_active_attack = attack
	_resolve_active_attack_hit()

func _resolve_active_attack_hit() -> void:
	if _active_attack == null or not _active_attack.active or _last_hit_target >= 0:
		return
	var hit := CombatResolver.first_player_attack_hit(_active_attack.attack_probe(), _targets)
	if hit.hit:
		_last_hit_target = int(hit.target_id)
		var random_result: Dictionary = _random_state.next_byte()
		if not random_result.ok:
			_rom_error = "native random state failed: %s" % random_result.error
			status_label.text = _rom_error
			set_process(false)
			return
		_last_random_byte = int(random_result.value)
		var target_index := _target_index(_last_hit_target)
		if target_index < 0:
			_rom_error = "native attack resolved an unknown NPC object"
			status_label.text = _rom_error
			set_process(false)
			return
		var target: Dictionary = _targets[target_index]
		var damage := DamageResolver.resolve({
			"attack_power": int(_weapon_inputs.attack_power),
			"physical_defense": int(target.physical_defense),
			"attack_elements": int(_weapon_inputs.attack_elements),
			"weapon_bonus_elements": int(_weapon_inputs.weapon_bonus_elements),
			"weakness_mask": int(target.weakness_mask),
			"immunity_mask": int(target.immunity_mask),
			"charge": _last_attack_charge,
			"random_byte": _last_random_byte,
		})
		if not damage.ok:
			_rom_error = "native damage resolution failed: %s" % damage.error
			status_label.text = _rom_error
			set_process(false)
			return
		_last_hit_damage = int(damage.queued_damage)
		var target_state: RefCounted = _npc_roster.records[target_index].target
		if not target_state.queue_damage(_last_hit_damage):
			_rom_error = "native target pending-damage update failed: %s" % target_state.validation_error
			status_label.text = _rom_error
			set_process(false)
			return
		target["pending_damage"] = target_state.pending_damage

func _try_enemy_contact_damage() -> void:
	if _player_damage_timer != 0 or _targets.is_empty():
		return
	for target in _targets:
		if not bool(target.get("active", true)) or int(target.get("current_hp", 0)) <= 0:
			continue
		if not EnemyContactDamage.overlaps(_player.position, target.get("position", null)):
			continue
		_apply_enemy_contact_damage(target)
		return

func _apply_enemy_contact_damage(target: Dictionary) -> void:
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		_rom_error = "native random state failed during contact damage: %s" % random_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	var damage := EnemyContactDamage.resolve(int(target.get("touch_damage", 0)), _player_defense,
		int(random_result.value))
	if not damage.ok:
		_rom_error = "native contact damage resolution failed: %s" % damage.error
		status_label.text = _rom_error
		set_process(false)
		return
	var applied: Dictionary = _player_vitals.subtract_damage(int(damage.damage))
	if not applied.ok:
		_rom_error = "native player damage application failed: %s" % applied.error
		status_label.text = _rom_error
		set_process(false)
		return
	_player_damage_timer = int(damage.damage_timer)
	_last_player_damage = damage.duplicate()
	_last_player_damage["random_byte"] = int(random_result.value)
	_last_player_damage["remaining_hp"] = int(applied.remaining_hp)
	var status_result := _resolve_status_after_hit(int(target.get("touch_status_effect", 0)),
		int(damage.damage))
	if not status_result.ok:
		_rom_error = "native contact status resolution failed: %s" % status_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_last_player_damage["status_inflicted"] = int(status_result.inflicted)
	if status_result.has("random_byte"):
		_last_player_damage["status_random_byte"] = int(status_result.random_byte)
	if applied.defeated:
		_player_defeated = true
		player_marker.visible = false

func _resolve_status_after_hit(status_mask: int, damage: int) -> Dictionary:
	if damage <= 0 or status_mask & PlayerStatus.CLEARABLE_MASK == 0:
		return {"ok": true, "inflicted": 0}
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		return random_result
	var roll: Dictionary = PlayerStatus.resolve_infliction(status_mask, int(random_result.value))
	if not roll.ok:
		return roll
	var inflicted := int(roll.inflicted)
	if inflicted != 0:
		var status_result: Dictionary = _player_status.inflict(inflicted)
		if not status_result.ok:
			return status_result
	return {"ok": true, "inflicted": inflicted, "random_byte": int(random_result.value)}

func _tick_player_status() -> void:
	_last_status_tick = {}
	if _player_status == null or _player_vitals == null:
		return
	var tick_result: Dictionary = _player_status.tick(_player_vitals.max_hp,
		_player_vitals.current_hp)
	if not tick_result.ok:
		_rom_error = "native status tick failed: %s" % tick_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	if int(tick_result.damage) > 0:
		var damaged: Dictionary = _player_vitals.subtract_damage(int(tick_result.damage))
		if not damaged.ok:
			_rom_error = "native status damage application failed: %s" % damaged.error
			status_label.text = _rom_error
			set_process(false)
			return
	if int(tick_result.healing) > 0:
		var healed: Dictionary = _player_vitals.restore_health(int(tick_result.healing))
		if not healed.ok:
			_rom_error = "native status healing application failed: %s" % healed.error
			status_label.text = _rom_error
			set_process(false)
			return
	_last_status_tick = tick_result
	if _player_vitals.is_defeated():
		_player_defeated = true
		player_marker.visible = false

func _update_presentation() -> void:
	if _player == null:
		return
	player_marker.position = _project_for_presentation(_player.position) + Vector3(0.0, 0.55, 0.0)
	var combat_status := ""
	if _active_attack != null and _active_attack.active:
		combat_status = "\n%s sword frame %d" % ["Special" if _last_attack_was_special else "Normal",
			_active_attack.current_step]
	if _last_hit_target >= 0:
		combat_status += "\nHit NPC $%02X (queued %d)" % [_last_hit_target, _last_hit_damage]
	if not _last_player_damage.is_empty():
		combat_status += "\nTouched for %d (timer %d)" % [
			int(_last_player_damage.damage), _player_damage_timer]
	if not _last_projectile_damage.is_empty():
		combat_status += "\nProjectile for %d (timer %d)" % [
			int(_last_projectile_damage.damage), _player_damage_timer]
	if not _last_item_use.is_empty():
		if bool(_last_item_use.get("ok", false)):
			combat_status += "\nItem $%02X restored %d HP/%d MP (%d left)" % [
				int(_last_item_use.item_id), int(_last_item_use.restored),
				int(_last_item_use.mana_restored), int(_last_item_use.remaining)]
			if int(_last_item_use.get("status_cleared", 0)) != 0:
				combat_status += "\nCleared status $%02X" % int(_last_item_use.status_cleared)
		else:
			combat_status += "\nItem unavailable: %s" % String(_last_item_use.get("error", "unknown"))
	if not _last_spell_cast.is_empty():
		if bool(_last_spell_cast.get("ok", false)):
			combat_status += "\nSpell $%02X restored %d HP (%d MP left)" % [
				int(_last_spell_cast.spell_id), int(_last_spell_cast.restored),
				int(_last_spell_cast.mana_remaining)]
			if int(_last_spell_cast.get("status_cleared", 0)) != 0:
				combat_status += "\nCleared status $%02X" % int(_last_spell_cast.status_cleared)
		else:
			combat_status += "\nSpell unavailable: %s" % String(_last_spell_cast.get("error", "unknown"))
	if not _last_status_tick.is_empty():
		if int(_last_status_tick.get("damage", 0)) != 0:
			combat_status += "\nPoison damage %d" % int(_last_status_tick.damage)
		if int(_last_status_tick.get("healing", 0)) != 0:
			combat_status += "\nFuji healing %d" % int(_last_status_tick.healing)
	if _npc_actor != null and _npc_actor.blocked_on_opaque_action:
		combat_status += "\nNPC action $%02X needs object-jump port" % _npc_actor.current_action
	status_label.text = "FFA native\nHP: %d/%d · MP: %d/%d · DP: %d · AP: %d · Will: %d\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrows move · Z/X attack · C item · V spell · M menu%s" % [
		_player_vitals.current_hp, _player_vitals.max_hp, _player_mana.current_mana,
		_player_mana.max_mana, _player_defense, _weapon_inputs.attack_power,
	_will_charge.charge,
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count, combat_status]

func _target_index(object_id: int) -> int:
	for index in range(_targets.size()):
		if int(_targets[index].get("object_id", -1)) == object_id:
			return index
	return -1


func _project_for_presentation(source_position: Vector3) -> Vector3:
	var projected: Variant = world.project_authored_position(source_position)
	return projected if projected is Vector3 else source_position


func _floor_for_step(from: Vector3, destination: Vector3):
	var floor_level: Variant = world.floor_for_step(from, destination)
	if floor_level == null:
		return null
	if prop_collision != null and prop_collision.blocks_step(destination, floor_level):
		return null
	return floor_level

func native_snapshot() -> Dictionary:
	if _player == null or _inventory == null or _progression == null:
		return {"ok": false, "error": "native session is not initialized"}
	return {"ok": true, "version": SaveStore.VERSION, "progression": _progression.snapshot(),
		"player": {"position": [_player.position.x, _player.position.y, _player.position.z],
			"facing": _player.facing},
		"vitals": {"current_hp": _player_vitals.current_hp, "max_hp": _player_vitals.max_hp},
		"mana": {"current_mana": _player_mana.current_mana, "max_mana": _player_mana.max_mana},
		"status": _player_status.snapshot(), "inventory": _inventory.snapshot(),
		"random": {"state0": _random_state.state0, "state1": _random_state.state1},
		"will": {"charge": _will_charge.charge, "subpoint": _will_charge.subpoint},
		"player_stats": _player_stats.duplicate(), "player_defense": _player_defense,
		"main_game_state": _main_game_state}
func startup_status() -> Dictionary:
	return {"ok": _rom_error.is_empty() and _player != null,
		"error": _rom_error if not _rom_error.is_empty() else "native session is not initialized"}

func execute_native_save_command(command: Dictionary, path_format: String = "") -> Dictionary:
	var controller: RefCounted = _save_controller if path_format.is_empty() else SaveController.new(
		Callable(self, "native_snapshot"), Callable(self, "_restore_native_snapshot"), path_format)
	if controller == null:
		return {"ok": false, "error": "native save controller is not initialized"}
	return controller.execute(command)

func apply_native_script_event(command: Dictionary) -> Dictionary:
	if _script_events == null:
		return {"ok": false, "error": "native script effects are not initialized"}
	return _script_events.execute(command)

func start_native_authored_event(event_id: Variant, steps: Variant) -> Dictionary:
	if _event_runner == null:
		return {"ok": false, "error": "native authored events are not initialized"}
	return _event_runner.start(event_id, steps)

func native_authored_event_state() -> Dictionary:
	if _event_runner == null:
		return {"ok": false, "error": "native authored events are not initialized"}
	return _event_runner.completion()

func _restore_native_snapshot(snapshot_data: Dictionary) -> Dictionary:
	if int(snapshot_data.get("version", -1)) != SaveStore.VERSION:
		return {"ok": false, "error": "native snapshot version is unsupported"}
	for key in ["progression", "player", "vitals", "mana", "status", "inventory", "random", "will",
			"player_stats", "player_defense", "main_game_state"]:
		if not snapshot_data.has(key):
			return {"ok": false, "error": "native snapshot is missing '%s'" % key}
	var player_data: Dictionary = snapshot_data.player
	var position_data: Array = player_data.get("position", [])
	if position_data.size() != 3:
		return {"ok": false, "error": "native snapshot position must have three values"}
	var position := Vector3(float(position_data[0]), float(position_data[1]), float(position_data[2]))
	if not position.is_finite() or _floor_query.call(position, position) == null:
		return {"ok": false, "error": "native snapshot location is outside authored world"}
	var facing := int(player_data.get("facing", -1))
	if facing < PlayerState.Facing.EAST or facing > PlayerState.Facing.SOUTH:
		return {"ok": false, "error": "native snapshot facing is invalid"}
	var progression_result: Dictionary = _progression.restore(snapshot_data.progression)
	if not progression_result.ok:
		return progression_result
	var inventory_result: Dictionary = _inventory.restore(snapshot_data.inventory)
	if not inventory_result.ok:
		return inventory_result
	var vitals_data: Dictionary = snapshot_data.vitals
	if not _player_vitals.set_max_hp(int(vitals_data.max_hp)) or \
			not _player_vitals.set_current_hp(int(vitals_data.current_hp)):
		return {"ok": false, "error": "native snapshot vitals are invalid"}
	var mana_data: Dictionary = snapshot_data.mana
	if not _player_mana.set_max_mana(int(mana_data.max_mana)) or \
			not _player_mana.set_current_mana(int(mana_data.current_mana)):
		return {"ok": false, "error": "native snapshot mana is invalid"}
	var status_result: Dictionary = _player_status.restore(snapshot_data.status)
	if not status_result.ok:
		return status_result
	var random_data: Dictionary = snapshot_data.random
	if not _is_u8(int(random_data.get("state0", -1))) or not _is_u8(int(random_data.get("state1", -1))):
		return {"ok": false, "error": "native snapshot random state is invalid"}
	var will_data: Dictionary = snapshot_data.will
	if not _is_u8(int(will_data.get("charge", -1))) or int(will_data.get("charge", -1)) > 0x40 or \
			not _is_u8(int(will_data.get("subpoint", -1))):
		return {"ok": false, "error": "native snapshot Will state is invalid"}
	var stats_data: Dictionary = snapshot_data.player_stats
	for key in ["stamina", "power", "wisdom", "will"]:
		if not stats_data.has(key) or not _is_u8(int(stats_data[key])):
			return {"ok": false, "error": "native snapshot player stats are invalid"}
	if not _is_u8(int(snapshot_data.player_defense)) or not _is_u8(int(snapshot_data.main_game_state)):
		return {"ok": false, "error": "native snapshot combat state is invalid"}
	_player.position = position
	_player.facing = facing
	_random_state.state0 = int(random_data.state0)
	_random_state.state1 = int(random_data.state1)
	_will_charge.charge = int(will_data.charge)
	_will_charge.subpoint = int(will_data.subpoint)
	_player_stats = stats_data.duplicate()
	_player_defense = int(snapshot_data.player_defense)
	_main_game_state = int(snapshot_data.main_game_state)
	_player_damage_timer = 0
	_active_attack = null
	_player_defeated = _player_vitals.is_defeated()
	_last_player_damage = {}
	_last_projectile_damage = {}
	_last_item_use = {}
	_last_spell_cast = {}
	_last_status_tick = {}
	_sync_target_state()
	return {"ok": true, "snapshot": native_snapshot()}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

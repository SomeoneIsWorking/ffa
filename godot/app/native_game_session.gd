extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AssetCache = preload("res://godot/assets/ffa_asset_cache.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const PlayerAttackObjects = preload("res://godot/game/player_attack_objects.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
const DamageResolver = preload("res://godot/game/weapon_damage_resolver.gd")
const NewGameState = preload("res://godot/game/new_game_state.gd")
const PlayerVitals = preload("res://godot/game/player_vitals.gd")
const PlayerMana = preload("res://godot/game/player_mana.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const PlayerStatusRuntime = preload("res://godot/game/player_status_runtime.gd")
const EnemyContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const EnemyProjectileDamage = preload("res://godot/game/enemy_projectile_damage.gd")
const PlayerShieldBlock = preload("res://godot/game/player_shield_block.gd")
const NativeNpcRoster = preload("res://godot/app/native_npc_roster.gd")
const NativeRoomNpcLifecycle = preload("res://godot/app/native_room_npc_lifecycle.gd")
const NativeProjectileRoster = preload("res://godot/app/native_npc_projectile_roster.gd")
const WillCharge = preload("res://godot/game/will_charge.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const PlayerCombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const PlayerEffects = preload("res://godot/game/native_player_effects.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const LevelUpState = preload("res://godot/game/level_up_state.gd")
const ScriptEvents = preload("res://godot/game/native_script_events.gd")
const AuthoredEventRunner = preload("res://godot/game/native_authored_event_runner.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const SaveController = preload("res://godot/game/native_save_controller.gd")
const NativeMenuState = preload("res://godot/game/native_menu.gd")
const PhysicalInput = preload("res://godot/app/physical_input.gd")
const DarkWorldPresentation = preload("res://godot/app/dark_world_presentation.gd")
const NativeStatusInflictionController = preload("res://godot/app/native_status_infliction_controller.gd")
const NativeMessageController = preload("res://godot/app/native_message_controller.gd")
const ChestScriptRunner = preload("res://godot/game/native_npc_chest_script_runner.gd")
const RoomObjectCollision = preload("res://godot/game/room_object_collision.gd")
const PlayerScriptTouch = preload("res://godot/game/player_script_touch.gd")
const SpawnCoordinates = preload("res://godot/game/native_room_spawn_coordinates.gd")
const PlayerState = preload("res://godot/game/player_state.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
@onready var world = $World
@onready var prop_collision = $PropCollision
@onready var dark_world_presentation: DarkWorldPresentation = $WorldEnvironment
@onready var player_marker: Sprite3D = $Player
@onready var rabite_marker: Sprite3D = $Rabite
@onready var npc_marker_parent: Node3D = $NpcActors
@onready var projectile_marker_parent: Node3D = $Projectiles
@onready var status_label: Label = $Hud/Status
@onready var will_bar: FfaNativeWillBar = $Hud/WillBar
@onready var menu_overlay: Control = $Hud/MenuOverlay
@onready var level_up_overlay: Control = $Hud/LevelUpOverlay
@onready var status_infliction_overlay: Control = $Hud/StatusInflictionOverlay
@onready var message_overlay: Control = $Hud/MessageOverlay

var _player: RefCounted
var _driver: RefCounted
var _floor_query: Callable
var _rom_error := ""
# FFA seeds RNG from save integrity/VBlank; native loads keep the current pair for room reconstruction.
const NATIVE_NEW_GAME_RANDOM_STATE := Vector2i(0, 0)
var _sword_attack_frame: Dictionary = {}
var _sword_attack_programs: Array = []
var _rabite_definition: Dictionary = {}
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
var _status_infliction: RefCounted
var _message_controller: RefCounted
var _chest_script_runner: RefCounted
var _active_chest_object_id := -1
var _progression: RefCounted
var _level_up: RefCounted
var _player_effects: RefCounted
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
var _room_npc_lifecycle: RefCounted
var _projectile_roster: RefCounted
var _weapon_inputs: Dictionary = {}
var _npc_actor: RefCounted
var _active_attack: RefCounted
var _player_attack_objects: RefCounted
var _attack_frames: Dictionary = {}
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
var _player_elemental_resistances: int = 0
var _physical_input: RefCounted = PhysicalInput.new()

func _ready() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_rom_error = loaded.error
		status_label.text = "FFA ROM required\n%s" % _rom_error
		set_process(false)
		return
	var cached := AssetCache.load_or_build(loaded.bytes, [])
	loaded.erase("bytes")
	if not cached.ok:
		_fail_session("FFA asset provisioning failed: %s" % cached.error)
		return
	var bundle: Dictionary = cached.bundle
	_sword_attack_frame = bundle.sword_attack_frame
	_sword_attack_programs = bundle.sword_attack_programs
	_attack_frames = bundle.item_attack_frames.frames.duplicate()
	var sword_frame_with_programs := _sword_attack_frame.duplicate()
	sword_frame_with_programs["programs"] = _sword_attack_programs
	_attack_frames[1] = sword_frame_with_programs
	_player_attack_objects = PlayerAttackObjects.new()
	_npc_definitions = bundle.npc_definitions
	_npc_stats_by_index = bundle.npc_stats_by_index
	_npc_behavior_table = bundle.npc_behavior_table
	_projectile_definition = bundle.projectile_definition
	_item_definitions = bundle.item_definitions
	_spell_definitions = bundle.spell_definitions
	_equipment_definitions = bundle.equipment_definitions
	var rabite_id: int = int(NativeNpcRoster.ACTOR_IDS.rabite)
	_rabite_definition = _npc_definitions[rabite_id]
	var progression_tables: Dictionary = bundle.progression_tables
	var new_game_state := NewGameState.create(_equipment_definitions)
	if not new_game_state.ok:
		_fail_session("FFA new-game state failed: %s" % new_game_state.error)
		return
	var inventory_result := Inventory.create(_item_definitions, _spell_definitions, _equipment_definitions)
	if not inventory_result.ok:
		_fail_session("native inventory setup failed: %s" % inventory_result.error)
		return
	_inventory = inventory_result.inventory
	_menu = NativeMenuState.new(_inventory, Callable(self, "_refresh_player_combat_totals"))
	_save_controller = SaveController.new(Callable(self, "native_snapshot"),
		Callable(self, "_restore_native_snapshot"), SaveStore.DEFAULT_PATH_FORMAT,
		Callable(self, "_restore_native_rollback_snapshot"))
	var loadout_result: Dictionary = _inventory.install_equipped_loadout(new_game_state.equipment)
	if not loadout_result.ok:
		_fail_session("FFA new-game equipment failed: %s" % loadout_result.error)
		return
	_player_stats = new_game_state.stats.duplicate(true)
	_main_game_state = int(new_game_state.main_game_state)
	var combat_setup := _refresh_player_combat_totals()
	if not combat_setup.ok:
		_fail_session("combat setup failed: %s" % combat_setup.error)
		return
	_random_state = RandomState.new(bundle.random_table, NATIVE_NEW_GAME_RANDOM_STATE.x,
		NATIVE_NEW_GAME_RANDOM_STATE.y)
	if not _random_state.is_valid():
		_fail_session("native random setup is invalid")
		return
	_player_vitals = PlayerVitals.new(int(new_game_state.vitals.current_hp),
		int(new_game_state.vitals.max_hp))
	_player_mana = PlayerMana.new(int(new_game_state.vitals.current_mana),
		int(new_game_state.vitals.max_mana))
	if not _player_mana.validation_error.is_empty():
		_fail_session("native mana setup failed: %s" % _player_mana.validation_error)
		return
	_player_status = PlayerStatus.new()
	if not _player_status.validation_error.is_empty():
		_fail_session("native status setup failed: %s" % _player_status.validation_error)
		return
	_status_infliction = NativeStatusInflictionController.new(_player_status,
		Callable(self, "_refresh_player_combat_totals"), status_infliction_overlay)
	if not _status_infliction.validation_error.is_empty():
		_fail_session("native status-infliction setup failed: %s" % _status_infliction.validation_error)
		return
	_message_controller = NativeMessageController.new(message_overlay)
	if not _message_controller.validation_error.is_empty():
		_fail_session("native message setup failed: %s" % _message_controller.validation_error)
		return
	_progression = Progression.new(int(new_game_state.progression.level),
		int(new_game_state.progression.experience), int(new_game_state.progression.money), new_game_state.script_flags)
	if not _progression.validation_error.is_empty():
		_fail_session("native progression setup failed: %s" % _progression.validation_error)
		return
	var level_up_result := LevelUpState.create(_progression, progression_tables)
	if not level_up_result.ok:
		_fail_session("native level-up setup failed: %s" % level_up_result.error)
		return
	_level_up = level_up_result.state
	_script_events = ScriptEvents.new(_progression, _inventory)
	_chest_script_runner = ChestScriptRunner.new(bundle.npc_chest_programs, _script_events, _random_state)
	if not _chest_script_runner.validation_error.is_empty():
		_fail_session("native chest-script setup failed: %s" % _chest_script_runner.validation_error)
		return
	_event_runner = AuthoredEventRunner.new(_script_events)
	_will_charge = WillCharge.new(int(new_game_state.will_charge), int(new_game_state.will_subpoint))
	_player_effects = PlayerEffects.new(_inventory, _item_definitions, _spell_definitions,
		_player_vitals, _player_mana, _player_status, _random_state, _will_charge)
	var rabite_error: Error = rabite_marker.load_from_definition(_rabite_definition)
	if rabite_error != OK:
		_fail_session("Rabite presentation failed: %s" % error_string(rabite_error))
		return
	var billboard_error: Error = player_marker.load_from_pose_set(bundle.player_poses)
	if billboard_error != OK:
		_fail_session("player presentation failed: %s" % error_string(billboard_error))
		return
	var authored_spawn: Variant = world.authored_spawn()
	if not authored_spawn is Vector3:
		_fail_session("authored native spawn is missing from the world source")
		return
	_player = PlayerState.new(authored_spawn)
	_floor_query = Callable(self, "_floor_for_step")
	_room_npc_lifecycle = NativeRoomNpcLifecycle.new(bundle.map00_room_scripts, bundle.npc_spawn_table,
		bundle.map00_collision, _npc_definitions, _npc_stats_by_index, _npc_behavior_table, _progression,
		_random_state, _floor_query, npc_marker_parent, rabite_marker)
	var room_result := _activate_room_npcs(true)
	if not room_result.ok:
		_fail_session("native room NPC activation failed: %s" % room_result.error)
		return
	var projectile_roster_result := NativeProjectileRoster.create(_projectile_definition, _floor_query,
		projectile_marker_parent)
	if not projectile_roster_result.ok:
		_fail_session("native projectile roster failed: %s" % projectile_roster_result.error)
		return
	_projectile_roster = projectile_roster_result.roster
	_driver = FixedStepDriver.new()
	_sync_target_state()
	menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
	level_up_overlay.present(_level_up, _player_stats)
	_update_presentation()

func _process(delta: float) -> void:
	if _player == null:
		return
	_driver.advance(delta, Callable(self, "_fixed_tick"))
	_update_presentation()

func _fixed_tick(injected_held_buttons: int = -1) -> void:
	var held: int = _physical_input.sample_keyboard() if injected_held_buttons < 0 else injected_held_buttons
	var status_window: Dictionary = _status_infliction.tick(held)
	if not status_window.ok:
		_fail_session("native status-infliction window failed: %s" % status_window.error)
		return
	if bool(status_window.blocks_gameplay):
		_player.synchronize_input(held)
		return
	var chest_tick := _tick_chest_script(held)
	if not chest_tick.ok:
		_fail_session("native chest script failed: %s" % chest_tick.error)
		return
	if bool(chest_tick.blocks_gameplay):
		_player.synchronize_input(held)
		return
	if _player_defeated:
		return
	_player_effects.advance_stat_buff()
	var level_result: Dictionary = _level_up.handle_input(held, _main_game_state, _player_stats,
		_player_vitals, _player_mana, _player_effects.stat_buff,
		Callable(self, "_refresh_player_combat_totals"))
	if not level_result.ok:
		_fail_session("native level-up failed: %s" % level_result.error)
		return
	if bool(level_result.blocks_gameplay):
		_player.synchronize_input(held)
		if bool(level_result.get("completed", false)):
			_player_stats = level_result.stats
			var combat_totals := _refresh_player_combat_totals()
			if not combat_totals.ok:
				_fail_session("native combat-total refresh failed: %s" % combat_totals.error)
				return
		level_up_overlay.present(_level_up, _player_stats)
		return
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
			_fail_session("native authored event failed: %s" %
				String(event_result.get("error", "unknown")))
			return
		menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
		return
	if _player_damage_timer > 0:
		_player_damage_timer -= 1
	_player_effects.advance_normal_timers(int(_player_stats.will))
	var buff_tick: Dictionary = _player_effects.expire_stat_buff(
		_player_stats, Callable(self, "_refresh_player_combat_totals"))
	if not buff_tick.ok:
		_fail_session("native stat-buff tick failed: %s" % buff_tick.error)
		return
	var dispatch_requested: bool = _player.tick(held, _floor_query,
		_has_active_player_attack(), int(_player_status.flags))
	if (_player.last_input.newly_pressed_buttons & InputFrame.ITEM) != 0:
		_last_item_use = _player_effects.use_equipped_item(
		_player_stats, Callable(self, "_refresh_player_combat_totals"),
		[] if _npc_roster == null else _npc_roster.target_states())
		if not _refresh_cleared_status(_last_item_use, "item"):
			return
	if (_player.last_input.newly_pressed_buttons & InputFrame.SPELL) != 0:
		_last_spell_cast = _player_effects.cast_equipped_spell(_player_stats,
			[] if _npc_roster == null else _npc_roster.target_states())
		if not _refresh_cleared_status(_last_spell_cast, "spell"):
			return
	_tick_npc_actor()
	if _try_script_on_touch():
		_player.synchronize_input(held)
		return
	_tick_projectiles()
	if _status_infliction.is_active():
		_player.synchronize_input(held)
		return
	_sync_target_state()
	menu_overlay.present(_menu, _inventory, _item_definitions, _spell_definitions, _equipment_definitions)
	_try_enemy_contact_damage()
	if _status_infliction.is_active():
		_player.synchronize_input(held)
		return
	_tick_player_status()
	if dispatch_requested:
		_start_sword_attack()
	if _active_attack != null and _active_attack.active:
		_active_attack.tick()
		_resolve_active_attack_hit()
		if not _active_attack.active:
			_player.finish_attack_dispatch(false)
	elif _player_attack_objects != null and not _player_attack_objects.active_slots().is_empty():
		if not _player_attack_objects.tick(_attack_frames, _player.position,
				ActiveAttack.FACING_DIRECTION_MASKS[_player.facing]):
			_fail_session("native attack object update failed: %s" % _player_attack_objects.last_error)
			return
		for probe in _player_attack_objects.attack_probes():
			_resolve_active_attack_hit(probe)
		if _player_attack_objects.active_slots().is_empty():
			_player.finish_attack_dispatch(false)
	_sync_target_state()

func _tick_npc_actor() -> void:
	var activated := _activate_room_npcs(false)
	if not activated.ok:
		_fail_session("native room NPC activation failed: %s" % activated.error)
		return
	if _npc_roster == null:
		_last_damage_application = {}
		return
	var player_source: Variant = world.source_pixel_position(_player.position)
	if not player_source is Vector2i:
		_fail_session("native player source coordinate conversion failed")
		return
	var result: Dictionary = _npc_roster.tick(Callable(world, "source_pixel_position"), player_source,
		_player_vitals.current_hp, _player_effects.npc_status_effects)
	if not result.ok:
		_fail_session("native NPC roster failed: %s" % result.error)
		return
	_last_damage_application = {}
	for request in result.spawn_requests:
		var spawned: Dictionary = _projectile_roster.spawn(request.position, int(request.direction),
			int(request.owner_object_id), int(request.projectile_type))
		if not spawned.ok:
			_fail_session("native projectile spawn failed: %s" % spawned.error)
			return
	for actor_result in result.results:
			if actor_result.has("damage_application"):
				_last_damage_application = actor_result.damage_application
				break

func _try_script_on_touch() -> bool:
	if _npc_roster == null or _chest_script_runner == null or _chest_script_runner.is_active():
		return false
	var collision := RoomObjectCollision.first_overlap(0x04, _player.position,
		_npc_roster.room_object_collision_targets())
	if not collision.ok:
		_fail_session("native source object collision failed: %s" % collision.error)
		return true
	if not bool(collision.overlaps):
		return false
	var target: Dictionary = collision.target
	if (int(target.collision_flags) & 0xF0) != 0x80:
		return false
	var script_index := int(target.get("open_script_index", -1))
	if script_index < 0:
		return false
	var player_source: Variant = world.source_pixel_position(_player.position)
	var target_source: Variant = world.source_pixel_position(target.position)
	if not player_source is Vector2i or not target_source is Vector2i:
		_fail_session("native script-on-touch source projection failed")
		return true
	var touch := PlayerScriptTouch.resolve(player_source, target_source, int(target.direction))
	if not touch.ok:
		_fail_session("native script-on-touch resolution failed: %s" % touch.error)
		return true
	var room: Variant = world.authored_room_for_position(_player.position)
	var position := SpawnCoordinates.runtime_pixels_to_authored_xz(room, touch.player_source)
	if not position.ok:
		_fail_session("native script-on-touch projection failed: %s" % position.error)
		return true
	var flat_position := Vector3(position.position_xz.x, 0.0, position.position_xz.y)
	var floor_value: Variant = _floor_query.call(flat_position, flat_position)
	if floor_value == null or not _player.apply_script_touch(
		Vector3(flat_position.x, float(floor_value), flat_position.z), int(touch.player_direction)):
		_fail_session("native script-on-touch player update failed")
		return true
	var started: Dictionary = _chest_script_runner.start(script_index)
	if not started.ok:
		_fail_session("native chest script start failed: %s" % started.error)
		return true
	_active_chest_object_id = int(target.object_id)
	return true

func _tick_chest_script(held_buttons: int) -> Dictionary:
	if _chest_script_runner == null or not _chest_script_runner.is_active():
		return {"ok": true, "blocks_gameplay": false}
	if _message_controller != null and _message_controller.is_active():
		var message_tick: Dictionary = _message_controller.tick(held_buttons)
		if not message_tick.ok:
			return message_tick
		if bool(message_tick.get("acknowledged", false)):
			var acknowledged: Dictionary = _chest_script_runner.acknowledge_message()
			if not acknowledged.ok:
				return acknowledged
		return {"ok": true, "blocks_gameplay": true}
	var step: Dictionary = _chest_script_runner.tick()
	if not step.ok:
		return step
	if step.state == ChestScriptRunner.STATE_WAITING_MESSAGE:
		var pending: Dictionary = step.pending
		var began: Dictionary = _message_controller.begin(pending.get("bytes", null))
		if not began.ok:
			return began
	elif step.state == ChestScriptRunner.STATE_WAITING_CONVERSION:
		if _npc_roster == null or _active_chest_object_id < 0:
			return {"ok": false, "error": "native chest conversion has no active source chest"}
		var replaced: Dictionary = _npc_roster.replace_dynamic_death_chest(_active_chest_object_id,
			Callable(world, "source_pixel_position"))
		if not replaced.ok:
			return replaced
		var confirmed: Dictionary = _chest_script_runner.confirm_chest_conversion()
		if not confirmed.ok:
			return confirmed
	if not _chest_script_runner.is_active():
		_active_chest_object_id = -1
	return {"ok": true, "blocks_gameplay": true}
func _tick_projectiles() -> void:
	if _projectile_roster == null:
		return
	var result: Dictionary = _projectile_roster.tick(_player.position)
	if not result.ok:
		_fail_session("native projectile roster failed: %s" % result.error)
		return
	_last_projectile_damage = {}
	if _player_damage_timer != 0:
		return
	for hit in result.hits:
		_apply_enemy_projectile_damage(hit)
		break

func _apply_enemy_projectile_damage(hit: Dictionary) -> void:
	var shield := PlayerShieldBlock.projectile(_player.position, _player.facing,
		hit.get("position", null), hit.get("direction", null), int(_weapon_inputs.get("shield_elements", 0)),
		hit.get("element", null), _main_game_state)
	if not shield.ok:
		_fail_session("native projectile shield resolution failed: %s" % shield.error)
		return
	if bool(shield.shielded):
		_last_projectile_damage = shield
		return
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		_fail_session("native random state failed during projectile damage: %s" % random_result.error)
		return
	var damage := EnemyProjectileDamage.resolve(int(hit.power), int(hit.element),
		int(hit.status_effect), _player_defense, _player_elemental_resistances,
		int(random_result.value))
	if not damage.ok:
		_fail_session("native projectile damage resolution failed: %s" % damage.error)
		return
	var applied: Dictionary = _player_vitals.subtract_damage(int(damage.damage))
	if not applied.ok:
		_fail_session("native player projectile damage application failed: %s" % applied.error)
		return
	_player_damage_timer = int(damage.damage_timer)
	_last_projectile_damage = damage.duplicate()
	_last_projectile_damage["random_byte"] = int(random_result.value)
	_last_projectile_damage["remaining_hp"] = int(applied.remaining_hp)
	var status_result := _resolve_status_after_hit(int(hit.status_effect), int(damage.damage))
	if not status_result.ok:
		_fail_session("native projectile status resolution failed: %s" % status_result.error)
		return
	_last_projectile_damage["status_inflicted"] = int(status_result.inflicted)
	if status_result.has("random_byte"):
		_last_projectile_damage["status_random_byte"] = int(status_result.random_byte)
	if applied.defeated:
		_player_defeated = true
		player_marker.visible = false
func _refresh_player_combat_totals() -> Dictionary:
	var totals := PlayerCombatInputs.refresh_state(_player_stats,
		_equipment_definitions, _inventory, _main_game_state)
	if totals.ok:
		var status_flags := 0 if _player_status == null else int(_player_status.flags)
		var defense := PlayerStatusRuntime.resolve_effective_defense(int(totals.total_dp), status_flags)
		if not defense.ok:
			return defense
		totals["base_dp"] = int(defense.base_defense)
		totals["total_dp"] = int(defense.effective_defense)
		_weapon_inputs = totals
		_player_defense = int(defense.effective_defense)
		_player_elemental_resistances = int(totals.elemental_resistances)
	return totals
func _refresh_cleared_status(result: Dictionary, source: String) -> bool:
	var refreshed := PlayerStatusRuntime.refresh_after_clear(
		result, Callable(self, "_refresh_player_combat_totals"))
	if not refreshed.ok:
		_fail_session("native %s status refresh failed: %s" % [source, refreshed.error])
	return bool(refreshed.ok)
func _sync_target_state() -> void:
	if _npc_roster != null: _npc_roster.sync(Callable(self, "_project_for_presentation"),
		_player_effects.npc_status_effects if _player_effects != null else null)

func _activate_room_npcs(force: bool) -> Dictionary:
	if _room_npc_lifecycle == null or _player == null: return {"ok": false, "error": "native room NPC lifecycle is not initialized"}
	var result: Dictionary = _room_npc_lifecycle.activate_at(_player.position,
		Callable(world, "authored_room_for_position"), Callable(world, "source_pixel_position"), force)
	if not result.ok: return result
	_npc_roster = _room_npc_lifecycle.roster
	_npc_actor = null if _npc_roster == null or _npc_roster.actors.is_empty() else _npc_roster.actors[0]
	_targets = _room_npc_lifecycle.current_targets()
	return result

func _start_sword_attack() -> void:
	_last_hit_target = -1
	_last_hit_damage = -1
	_last_random_byte = -1
	_last_attack_was_special = _will_charge.charge == WillCharge.MAX_CHARGE
	_last_attack_charge = _will_charge.consume()
	var holding_direction: bool = _player.last_input.direction_by_priority() != InputFrame.Direction.NONE
	var stream_index: int = ActiveAttack.stream_index(_player.facing, holding_direction,
		_last_attack_was_special)
	if stream_index < 0 or stream_index >= _sword_attack_programs.size():
		_rom_error = "sword attack program index %d is not initialized" % stream_index
		status_label.text = _rom_error
		set_process(false)
		return
	var attack_program: Dictionary = _sword_attack_programs[stream_index]
	if not _last_attack_was_special:
		if not _player_attack_objects.begin(1, _attack_frames, stream_index, _player.position):
			_fail_session("native normal sword attack could not start: %s" % _player_attack_objects.last_error)
			return
		for probe in _player_attack_objects.attack_probes():
			_resolve_active_attack_hit(probe)
		return
	var attack := ActiveAttack.new()
	if not attack.begin(_sword_attack_frame, attack_program, _player.facing, _player.position):
		_rom_error = "sword attack timeline could not start"
		status_label.text = _rom_error
		set_process(false)
		return
	_active_attack = attack
	_resolve_active_attack_hit()

func _has_active_player_attack() -> bool:
	return (_active_attack != null and _active_attack.active) or \
		(_player_attack_objects != null and not _player_attack_objects.active_slots().is_empty())

func _resolve_active_attack_hit(attack_probe: Dictionary = {}) -> void:
	if _last_hit_target >= 0:
		return
	if attack_probe.is_empty():
		if _active_attack == null or not _active_attack.active:
			return
		attack_probe = _active_attack.attack_probe()
	var hit := CombatResolver.first_player_attack_hit(attack_probe, _targets)
	if hit.hit:
		_last_hit_target = int(hit.target_id)
		var target_index: int = _npc_roster.target_index(_last_hit_target)
		if target_index < 0:
			_fail_session("native attack resolved an unknown NPC object")
			return
		var target: Dictionary = _targets[target_index]
		var target_state: RefCounted = _npc_roster.records[target_index].target
		if bool(hit.shielded):
			_last_hit_damage = 0
			if not target_state.set_pending_damage(0):
				_fail_session("native shielded-hit clear failed: %s" % target_state.validation_error)
				return
			target["pending_damage"] = 0
			return
		var random_result: Dictionary = _random_state.next_byte()
		if not random_result.ok:
			_fail_session("native random state failed: %s" % random_result.error)
			return
		_last_random_byte = int(random_result.value)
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
			_fail_session("native damage resolution failed: %s" % damage.error)
			return
		_last_hit_damage = int(damage.queued_damage)
		if not target_state.queue_damage(_last_hit_damage):
			_fail_session("native target pending-damage update failed: %s" % target_state.validation_error)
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
	var shield := PlayerShieldBlock.contact(_player.position, _player.facing, target.get("position", null), target.get("direction", null),
		int(_weapon_inputs.get("shield_elements", 0)), target.get("touch_damage_elements", null), _main_game_state)
	if not shield.ok:
		_fail_session("native contact shield resolution failed: %s" % shield.error)
		return
	if bool(shield.shielded):
		var reaction: Dictionary = _npc_roster.apply_player_shield_contact(int(target.object_id), _player)
		if not reaction.ok:
			_fail_session("native contact shield reaction failed: %s" % reaction.error)
			return
		_last_player_damage = shield.merged(reaction, true)
		return
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		_fail_session("native random state failed during contact damage: %s" % random_result.error)
		return
	var damage := EnemyContactDamage.resolve(int(target.get("touch_damage", 0)), _player_defense,
		int(random_result.value))
	if not damage.ok:
		_fail_session("native contact damage resolution failed: %s" % damage.error)
		return
	var applied: Dictionary = _player_vitals.subtract_damage(int(damage.damage))
	if not applied.ok:
		_fail_session("native player damage application failed: %s" % applied.error)
		return
	_player_damage_timer = int(damage.damage_timer)
	_last_player_damage = damage.duplicate()
	_last_player_damage["random_byte"] = int(random_result.value)
	_last_player_damage["remaining_hp"] = int(applied.remaining_hp)
	var status_result := _resolve_status_after_hit(int(target.get("touch_status_effect", 0)), int(damage.damage))
	if not status_result.ok:
		_fail_session("native contact status resolution failed: %s" % status_result.error)
		return
	_last_player_damage["status_inflicted"] = int(status_result.inflicted)
	if status_result.has("random_byte"):
		_last_player_damage["status_random_byte"] = int(status_result.random_byte)
	if applied.defeated:
		_player_defeated = true
		player_marker.visible = false

func _resolve_status_after_hit(status_mask: int, damage: int) -> Dictionary:
	var result := PlayerStatusRuntime.roll_after_hit(_random_state, status_mask, damage)
	if result.ok and int(result.inflicted) != 0:
		var held_buttons := 0 if _player == null else int(_player.last_input.held_buttons)
		var queued: Dictionary = _status_infliction.queue(int(result.inflicted), held_buttons)
		if not queued.ok:
			return queued
		result["deferred"] = bool(queued.started)
		result["sfx_id"] = int(queued.sfx_id)
	return result

func _tick_player_status() -> void:
	_last_status_tick = {}
	if _player_status == null or _player_vitals == null:
		return
	var tick_result := PlayerStatusRuntime.tick(_player_status, _player_vitals, _main_game_state)
	if not tick_result.ok:
		_fail_session("native status tick failed: %s" % tick_result.error)
		return
	if int(tick_result.expired) != 0:
		var combat_refresh := _refresh_player_combat_totals()
		if not combat_refresh.ok:
			_fail_session("native status combat refresh failed: %s" % combat_refresh.error)
			return
	_last_status_tick = tick_result
	if bool(tick_result.defeated):
		_player_defeated = true
		player_marker.visible = false

func _update_presentation() -> void:
	if _player == null:
		return
	var status_flags := int(_player_status.flags)
	player_marker.present(_project_for_presentation(_player.position), _player, status_flags)
	var world_error: Error = dark_world_presentation.present(status_flags)
	if world_error != OK:
		_fail_session("Dark world presentation failed: %s" % error_string(world_error))
		return
	var combat_status := ""
	if _has_active_player_attack():
		combat_status = "\n%s sword frame %d" % ["Special" if _last_attack_was_special else "Normal",
			_active_attack.current_step if _active_attack != null and _active_attack.active else
			int(_player_attack_objects.active_slots()[0].step)]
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
	will_bar.present(_will_charge.charge)
	status_label.text = "FFA native\nHP: %d/%d · MP: %d/%d · DP: %d · AP: %d\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrows move · Z/X attack · C item · V spell · M menu%s" % [
		_player_vitals.current_hp, _player_vitals.max_hp, _player_mana.current_mana,
		_player_mana.max_mana, _player_defense, _weapon_inputs.attack_power,
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count, combat_status]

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
		"player_stats": _player_stats.duplicate()}
func startup_status() -> Dictionary:
	return {"ok": _rom_error.is_empty() and _player != null,
		"error": _rom_error if not _rom_error.is_empty() else "native session is not initialized"}

func execute_native_save_command(command: Dictionary, path_format: String = "") -> Dictionary:
	var controller: RefCounted = _save_controller if path_format.is_empty() else SaveController.new(
		Callable(self, "native_snapshot"), Callable(self, "_restore_native_snapshot"), path_format,
		Callable(self, "_restore_native_rollback_snapshot"))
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
	return _apply_native_snapshot(snapshot_data, true)

func _restore_native_rollback_snapshot(snapshot_data: Dictionary) -> Dictionary:
	return _apply_native_snapshot(snapshot_data, false)

func _apply_native_snapshot(snapshot_data: Dictionary, rebuild_transients: bool) -> Dictionary:
	if int(snapshot_data.get("version", -1)) != SaveStore.VERSION:
		return {"ok": false, "error": "native snapshot version is unsupported"}
	for key in ["progression", "player", "vitals", "mana", "status", "inventory",
			"player_stats"]:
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
	_status_infliction.reset()
	var stats_data: Dictionary = snapshot_data.player_stats
	for key in ["stamina", "power", "wisdom", "will"]:
		if not stats_data.has(key) or not _is_u8(int(stats_data[key])):
			return {"ok": false, "error": "native snapshot player stats are invalid"}
	_player.position = position
	_player.set_facing(facing)
	_player_stats = stats_data.duplicate()
	var combat_restore := _refresh_player_combat_totals()
	if not combat_restore.ok:
		return combat_restore
	_level_up.reset()
	_player_defeated = _player_vitals.is_defeated()
	if rebuild_transients:
		var roster_reset := _activate_room_npcs(true)
		if not roster_reset.ok:
			return roster_reset
		_player_effects.reset_transient_effects()
		_projectile_roster.clear()
		_main_game_state = 0
		_will_charge.charge = 1
		_player_damage_timer = 0
		_active_attack = null
		_player_attack_objects = PlayerAttackObjects.new()
		_last_player_damage = {}
		_last_projectile_damage = {}
		_last_item_use = {}
		_last_spell_cast = {}
		_last_status_tick = {}
		_last_hit_target = -1
		_last_hit_damage = -1
		_last_random_byte = -1
		_last_attack_charge = 0
		_last_attack_was_special = false
		_last_damage_application = {}
	_sync_target_state()
	return {"ok": true, "snapshot": native_snapshot()}

func _fail_session(message: String) -> void:
	_rom_error = message
	status_label.text = _rom_error
	set_process(false)

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

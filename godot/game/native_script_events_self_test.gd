extends SceneTree

const Events = preload("res://godot/game/native_script_events.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const Inventory = preload("res://godot/game/inventory.gd")

var _checks := 0
var _failures := 0
var _music_request := -1

func _init() -> void:
	var inventory_result := Inventory.create({
		9: {"multi_use": false, "default_amount": 0},
		10: {"multi_use": false, "default_amount": 0},
	}, {1: {}, 2: {}}, {1: {"power": 4}, 2: {"power": 5}})
	_check(inventory_result.ok, "script event fixture creates decoded table-shaped inventory")
	if not inventory_result.ok:
		quit(1)
		return
	var progression: RefCounted = Progression.new()
	var events: RefCounted = Events.new(progression, inventory_result.inventory,
		Callable(self, "_request_music"))
	_check(events.execute({"op": "set_flag", "index": 5}).ok,
		"script event sets a generic story flag")
	_check(not events.execute({"op": "if_flags", "conditions": [0x85]}).matched and
		events.execute({"op": "if_flags", "conditions": [0x05]}).matched,
		"IfFlags preserves FFA's high-bit clear and low-bit set condition convention")
	_check(events.execute({"op": "give_xp", "amount": 40}).gained == 40 and
		events.execute({"op": "give_money", "amount": 12}).money == 12,
		"script rewards update progression through its owner")
	var spent: Dictionary = events.execute({"op": "take_money", "amount": 7})
	var insufficient: Dictionary = events.execute({"op": "take_money", "amount": 99})
	_check(spent.ok and not spent.insufficient_money and progression.money == 5 and
		insufficient.ok and insufficient.insufficient_money and progression.money == 5 and
		progression.get_script_flag(6).set,
		"take-money effects preserve FFA insufficient-funds flag behavior")
	var item: Dictionary = events.execute({"op": "give_item", "table_index": 0})
	var magic: Dictionary = events.execute({"op": "give_magic", "table_index": 1})
	var equipment: Dictionary = events.execute({"op": "give_equipment", "table_index": 1})
	_check(item.ok and item.added and item.stored_id == 9 and magic.ok and magic.added and
		magic.slot == 0 and equipment.ok and equipment.added and equipment.slot == 0,
		"script rewards increment FFA table indexes at the native boundary")
	var removed_item: Dictionary = events.execute({"op": "remove_item", "table_index": 0})
	var removed_magic: Dictionary = events.execute({"op": "remove_magic", "table_index": 1})
	var removed_equipment: Dictionary = events.execute({"op": "remove_equipment", "table_index": 1})
	_check(removed_item.ok and removed_item.removed and removed_magic.ok and removed_magic.removed and
		removed_equipment.ok and removed_equipment.removed,
		"script removal effects use the same FFA table-index boundary")
	var full_inventory := Inventory.create({9: {"multi_use": false, "default_amount": 0}}, {1: {}},
		{1: {"power": 1}})
	var full_events: RefCounted = Events.new(progression, full_inventory.inventory)
	for _slot in full_events._inventory.item_slots.size():
		full_events._inventory.give_item(9)
	var capacity_result: Dictionary = full_events.execute({"op": "give_item", "table_index": 0})
	_check(capacity_result.ok and not capacity_result.added and
		progression.get_script_flag(5).set, "full inventory sets FFA's cannot-carry flag")
	_check(events.execute({"op": "clear_flag", "index": 5}).ok and
		events.execute({"op": "if_flags", "conditions": [0x85]}).matched,
		"script event clears a generic story flag")
	var random_bits: Dictionary = events.execute({"op": "set_rng_bits", "value": 2})
	_check(random_bits.ok and not progression.get_script_flag(126).set and progression.get_script_flag(127).set and
		not events.execute({"op": "set_rng_bits", "value": 4}).ok,
		"sRNG overwrites only the source random flag bits and rejects values outside two bits")
	_check(not events.execute({"op": "give_item", "table_index": 99}).ok,
		"unknown script reward IDs fail through decoded inventory validation")
	var music: Dictionary = events.execute({"op": "set_music", "request": 7})
	_check(music.ok and music.music_request == 7 and _music_request == 7 and
		not events.execute({"op": "set_music", "request": 31}).ok,
		"sSET_MUSIC delegates its bounded request, including rejection, to the audio owner")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

func _request_music(request: int) -> Dictionary:
	if request < 0 or request > 30:
		return {"ok": false, "error": "fixture music request is outside 0..30"}
	_music_request = request
	return {"ok": true, "request_id": request}

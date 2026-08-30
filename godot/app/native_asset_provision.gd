extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AssetCache = preload("res://godot/assets/ffa_asset_cache.gd")
const NativeNpcRoster = preload("res://godot/app/native_npc_roster.gd")

func _init() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_finish_with_error("FFA ROM provisioning failed: %s" % loaded.error)
		return
	var actor_source := NativeNpcRoster.load_from_file()
	if not actor_source.ok:
		_finish_with_error("native actor source failed: %s" % actor_source.error)
		return
	var actor_ids := NativeNpcRoster.required_actor_ids(actor_source.entries)
	if not actor_ids.ok:
		_finish_with_error("native actor source failed: %s" % actor_ids.error)
		return
	var provisioned := AssetCache.provision(loaded.bytes, actor_ids.actor_ids)
	loaded.erase("bytes")
	if not provisioned.ok:
		_finish_with_error("FFA asset provisioning failed: %s" % provisioned.error)
		return
	print("FFA native asset cache: provisioned %d actor definition(s) at %s" %
		[provisioned.actor_ids.size(), ProjectSettings.globalize_path(provisioned.path)])
	quit(0)

func _finish_with_error(message: String) -> void:
	push_error(message)
	quit(1)

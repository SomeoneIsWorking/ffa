extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

const ROOT := "user://ffa-rom-setup-selftest"
const SELECTION := ROOT + "/selection.json"
const IMPORT := ROOT + "/install/rom.gb"
const ARCHIVE := ROOT + "/nested.zip"
const DOTENV := ROOT + "/.env"

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_cleanup()
	var discovered := RomSource.load_base_rom()
	if not discovered.ok:
		_failures.append("the configured real FFA ROM is required for setup integration: %s" % discovered.error)
		_finish()
		return
	var source_path := String(discovered.path)
	var source_bytes: PackedByteArray = discovered.bytes
	var previous_primary := OS.get_environment(RomSource.ENV_KEY)
	var previous_legacy := OS.get_environment(RomSource.LEGACY_ENV_KEY)
	OS.set_environment(RomSource.ENV_KEY, "")
	OS.set_environment(RomSource.LEGACY_ENV_KEY, "")

	var direct := RomSource.accept_selection(source_path, SELECTION, IMPORT)
	var dotenv_file := FileAccess.open(DOTENV, FileAccess.WRITE)
	if dotenv_file != null:
		dotenv_file.store_line("GODOT_FFA_ROM=user://ffa-rom-setup-selftest/missing.gb")
		dotenv_file.close()
	var persisted := RomSource.load_base_rom(ROOT, SELECTION)
	_check(direct.ok and persisted.ok and persisted.sha1 == RomSource.BASE_ROM_SHA1 and
		persisted.source == "saved selection",
		"a validated in-product selection is persisted and outranks stale project dotenv policy")

	OS.set_environment(RomSource.LEGACY_ENV_KEY, source_path)
	var legacy_override := RomSource.load_base_rom(ROOT, SELECTION)
	_check(legacy_override.ok and legacy_override.source == RomSource.LEGACY_ENV_KEY,
		"an explicit legacy process variable remains a higher-priority automation override")
	OS.set_environment(RomSource.LEGACY_ENV_KEY, "")

	var packed := _write_zip(ARCHIVE, {"Install/Game/ffa.gb": source_bytes})
	var nested := RomSource.accept_selection(ARCHIVE, SELECTION, IMPORT)
	var imported := FileAccess.get_file_as_bytes(IMPORT)
	_check(packed and nested.ok and imported == source_bytes,
		"a nested ZIP with exactly one content-matched ROM is imported into user storage")

	var invalid := source_bytes.duplicate()
	invalid[0] = invalid[0] ^ 0xff
	_write_zip(ARCHIVE, {"Changed/Game/ffa.gb": invalid})
	var refused := RomSource.accept_selection(ARCHIVE, SELECTION, IMPORT)
	_check(not refused.ok and FileAccess.get_file_as_bytes(IMPORT) == source_bytes and
			not FileAccess.file_exists(IMPORT + ".preparing") and
			not FileAccess.file_exists(IMPORT + ".previous"),
		"an invalid replacement preserves the accepted import and leaves no transaction residue")

	_write_zip(ARCHIVE, {"one/ffa.gb": source_bytes, "two/rom.gb": source_bytes})
	var ambiguous := RomSource.accept_selection(ARCHIVE, SELECTION, IMPORT)
	_check(not ambiguous.ok and "found 2 exact" in String(ambiguous.error),
		"a ZIP with two valid ROM images is refused by exact match count")

	OS.set_environment(RomSource.ENV_KEY, previous_primary)
	OS.set_environment(RomSource.LEGACY_ENV_KEY, previous_legacy)
	_cleanup()
	_finish()

func _write_zip(path: String, files: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var packer := ZIPPacker.new()
	if packer.open(ProjectSettings.globalize_path(path)) != OK:
		return false
	for member in files:
		if packer.start_file(String(member)) != OK:
			packer.close()
			return false
		if packer.write_file(files[member]) != OK:
			packer.close_file()
			packer.close()
			return false
		packer.close_file()
	return packer.close() == OK

func _cleanup() -> void:
	for path in [SELECTION, SELECTION + ".preparing", SELECTION + ".previous", IMPORT,
			IMPORT + ".preparing", IMPORT + ".previous", ARCHIVE, DOTENV]:
		var absolute := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(absolute):
			DirAccess.remove_absolute(absolute)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	for failure in _failures:
		push_error("FFA ROM-setup self-test: " + failure)
	if _failures.is_empty():
		print("FFA ROM-setup self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

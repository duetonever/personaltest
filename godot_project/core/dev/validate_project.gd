extends SceneTree

## Headless project validator invoked by scripts/verify.ps1 (Gate 3).
## Loads every project-owned script, scene, shader, and resource to guarantee
## zero broken preloads, missing UIDs, or GDScript parse errors.

const SCAN_DIRS: PackedStringArray = [
	"res://core",
	"res://scenes",
	"res://shaders",
	"res://data",
	"res://tests",
]
const VALID_EXTS: PackedStringArray = ["gd", "tscn", "tres", "gdshader"]


func _initialize() -> void:
	var checked: int = 0
	var failures: Array[String] = []
	for dir_path in SCAN_DIRS:
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir_path)):
			_scan_recursive(dir_path, failures, checked)
			checked += _count_files(dir_path)

	if failures.is_empty():
		print("VALIDATION_OK: Loaded and verified %d project resources." % checked)
		quit(0)
	else:
		for f in failures:
			push_error("VALIDATION_FAILED: %s" % f)
		printerr("VALIDATION_FAILED: %d resource(s) failed to load." % failures.size())
		quit(1)


func _scan_recursive(dir_path: String, failures: Array[String], _checked: int) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full_path := dir_path.path_join(name)
			if dir.current_is_dir():
				_scan_recursive(full_path, failures, _checked)
			elif VALID_EXTS.has(name.get_extension()):
				if full_path != "res://core/dev/validate_project.gd":
					var res: Resource = ResourceLoader.load(full_path)
					if res == null:
						failures.append(full_path)
		name = dir.get_next()
	dir.list_dir_end()


func _count_files(dir_path: String) -> int:
	var total: int = 0
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return 0
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full_path := dir_path.path_join(name)
			if dir.current_is_dir():
				total += _count_files(full_path)
			elif VALID_EXTS.has(name.get_extension()) and full_path != "res://core/dev/validate_project.gd":
				total += 1
		name = dir.get_next()
	dir.list_dir_end()
	return total

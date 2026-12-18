extends SceneTree
## T-329: a portable Object is authorized by its exact, validated binary bytes.

const TRANSFER: Script = preload("res://addons/drawing/asset_browser_transfer.gd")
const SOURCE_ID: String = "shared-source"
const SOURCE_NAME: String = "Snowman ☃ and café / cafe\u0301"

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("T110_BINARY_FAILED: " + label)


func write_source(path: String, source_id: String) -> bool:
	var document: DrawingDocument = DrawingDocument.new(source_id, 16)
	var layer: DrawingResult = document.create_layer(DrawingLayerNode.RASTER, "Ink", "root", "ink")
	if not layer.ok:
		return false
	var started: DrawingResult = document.begin_edit("ink", document.revision)
	if not started.ok:
		return false
	var edit: DrawingEditSession = started.value
	return edit.fill_rect(Rect2i(-17, 9, 1, 1), 0x00345678).ok and edit.commit().ok and \
		DrawingObjectEditorFile.save(document, path, SOURCE_NAME,
			Vector2i(-17, 9), Rect2i(-33, -7, 20, 20), 2).ok


func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return FileAccess.get_file_as_bytes(path) == bytes


func remove_tree(path: String) -> bool:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return false
	for file: String in directory.get_files():
		if DirAccess.remove_absolute(path.path_join(file)) != OK:
			return false
	for child: String in directory.get_directories():
		if not remove_tree(path.path_join(child)):
			return false
	return DirAccess.remove_absolute(path) == OK


func exercise(base: String) -> void:
	var objects: String = base.path_join("Objects")
	var incoming_dir: String = base.path_join("Incoming")
	var prepared: bool = DirAccess.make_dir_recursive_absolute(objects) == OK and \
		DirAccess.make_dir_recursive_absolute(incoming_dir) == OK
	check(prepared, "create isolated source and import directories")
	if not prepared:
		return
	var bad: String = objects.path_join("a-earliest.drawing")
	var good: String = objects.path_join("b-valid.drawing")
	var incoming: String = incoming_dir.path_join("incoming.drawing")
	var sources_saved: bool = write_source(bad, SOURCE_ID) and write_source(incoming, "fresh-source")
	check(sources_saved, "save binary sources with Unicode name and signed hidden RGB")
	if not sources_saved:
		return
	var original: PackedByteArray = FileAccess.get_file_as_bytes(bad)
	var incoming_bytes: PackedByteArray = FileAccess.get_file_as_bytes(incoming)
	var index: DrawingAssetBrowserIndex = DrawingAssetBrowserIndex.new()
	var indexed: bool = index.scan(objects).ok and index.entries.size() == 1
	check(indexed, "initial valid source is indexed")
	if not indexed:
		return
	var stale: Dictionary = index.entries[0].duplicate(true)
	var blocked_export: String = incoming_dir.path_join("stale-export.drawing")
	var damaged: PackedByteArray = original.duplicate()
	damaged[24] ^= 0xff
	check(write_bytes(bad, damaged), "substitute bytes after selection")
	check(not index.safe_to_open(stale) and
		TRANSFER.export_file(index, stale, blocked_export).code == "STALE_SOURCE" and
		not FileAccess.file_exists(blocked_export), "stale selection cannot authorize Open or Export before refresh")
	check(write_bytes(good, original), "place valid source with the same embedded identity")
	for field: Dictionary in [
		{"label": "magic", "offset": 0, "code": "FORMAT"},
		{"label": "version", "offset": 8, "code": "SCHEMA"},
		{"label": "stored length", "offset": 20, "code": "FILE_LIMIT"},
		{"label": "checksum", "offset": 24, "code": "CORRUPT_FILE"},
	]:
		var offset: int = field["offset"]
		damaged = original.duplicate()
		damaged[offset] ^= 0xff
		check(write_bytes(bad, damaged), "mutate duplicate " + field["label"])
		check(index.scan(objects).ok and index.entries.size() == 1 and
			index.entries[0]["path"] == good and index.warnings.size() == 1,
			"bad %s cannot shadow a valid identity" % field["label"])
		check(DirAccess.remove_absolute(bad) == OK and index.scan(objects).ok and
			index.warnings.is_empty(), "clean snapshot before testing Import")

		var snapshot: Array[Dictionary] = index.entries.duplicate(true)
		damaged = incoming_bytes.duplicate()
		damaged[offset] ^= 0xff
		check(write_bytes(incoming, damaged), "mutate incoming " + field["label"])
		var imported: DrawingResult = TRANSFER.import_file(index, incoming)
		check(not imported.ok and imported.code == field["code"], "Import rejects invalid " + field["label"])
		check(DirAccess.get_files_at(objects) == PackedStringArray(["b-valid.drawing"]) and
			index.entries == snapshot and FileAccess.get_file_as_bytes(good) == original and
			FileAccess.get_file_as_bytes(incoming) == damaged,
			"failed Import leaves the input, authorized snapshot and destination unchanged")
	var entry: Dictionary = index.entries[0] if index.entries.size() == 1 else {}
	check(index.safe_to_open(entry) and entry.get("id") == SOURCE_ID and entry.get("name") == SOURCE_NAME and
		entry.get("revision") == 2 and entry.get("sha256") == FileAccess.get_sha256(good),
		"valid Unicode identity and exact file digest remain authorized")
	var exported: String = incoming_dir.path_join("unicode-export.drawing")
	check(TRANSFER.export_file(index, entry, exported).ok and FileAccess.get_file_as_bytes(exported) == original,
		"Export copies the exact selected binary bytes")
	check(write_bytes(incoming, incoming_bytes), "restore valid Import input")
	var imported: DrawingResult = TRANSFER.import_file(index, incoming)
	var target: String = objects.path_join("fresh-source.drawing")
	check(imported.ok and imported.value == target and FileAccess.get_file_as_bytes(target) == incoming_bytes and
		DirAccess.get_files_at(objects) == PackedStringArray(["b-valid.drawing", "fresh-source.drawing"]),
		"valid retry publishes exactly one complete file without staging leftovers")
	var opened: DrawingResult = DrawingObjectEditorFile.open(target)
	check(opened.ok and opened.value["name"] == SOURCE_NAME and
		opened.value["document"].read_pixel("ink", -17, 9).value == 0x00345678,
		"imported file reopens with exact metadata and signed RGBA8")
	check(DrawingObjectEditorFile.open(target, entry.get("sha256", "")).code == "STALE_SOURCE",
		"another valid binary source cannot satisfy the selected digest")


func run() -> void:
	var base: String = ProjectSettings.globalize_path("user://t110-binary-" + DrawingDocument.new_id())
	check(ClassDB.class_exists("DrawingNativeTiles"), "native extension loaded")
	exercise(base)
	check(remove_tree(base), "isolated fixtures cleaned")
	if failures > 0:
		printerr("T110_BINARY_FAILED: %d/%d checks" % [failures, checks])
		quit(1)
		return
	print("T110_BINARY_PASSED (%d checks, 0 failures)" % checks)
	quit(0)

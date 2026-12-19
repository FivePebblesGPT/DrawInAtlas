class_name DrawingObjectRootHistory
extends RefCounted
## Last explicitly chosen portable Objects/ folder, never an Atlas binding.
## Remembering a path does not scan, open or register anything on next launch.

const SCHEMA: int = 1
const MAGIC: String = "DIAROOT1"
const MAX_BYTES: int = 4096
const MAX_PATH: int = 2048


static func valid_path(path: String) -> bool:
	return not path.is_empty() and path.length() <= MAX_PATH and \
		path == path.simplify_path() and path.is_absolute_path() and \
		path.get_file() == "Objects" and not path.to_utf8_buffer().has(0)


static func read_file(path: String) -> String:
	return DrawingPreferenceFile.read_file(path, MAGIC, MAX_BYTES, _decode).get("root", "")


static func _decode(record: Dictionary) -> Dictionary:
	if not record.get("schema") is int or record["schema"] != SCHEMA \
			or not record.get("root") is String or not valid_path(record["root"]):
		return {}
	return record


static func save_file(path: String, root: String) -> bool:
	return DrawingPreferenceFile.save_file(path, {"schema": SCHEMA, "root": root}, MAGIC, MAX_BYTES, _decode)

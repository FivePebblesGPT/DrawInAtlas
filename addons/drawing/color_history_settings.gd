class_name DrawingColorHistorySettings
extends RefCounted
## Bounded application-only pigment state; independent of DrawingDocument history.
## Strict canonical RGBA8 strings preserve RGB under zero alpha.

const VERSION: int = 1
const MAGIC: String = "DIACOLR1"
const MAX_BYTES: int = 512
const MAX_RECENTS: int = 6


static func _parse_rgba(value: Variant) -> Dictionary:
	if not value is String or value.length() != 9 or not value.begins_with("#"):
		return {}
	for index: int in range(1, value.length()):
		if "0123456789ABCDEF".find(value.substr(index, 1)) < 0:
			return {}
	return {"color": Color.html(value)}


static func decode(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not raw.get("schema") is int or raw["schema"] != VERSION \
			or not raw.get("editing_background") is bool:
		return {}
	var foreground: Dictionary = _parse_rgba(raw.get("foreground"))
	var background: Dictionary = _parse_rgba(raw.get("background"))
	if foreground.is_empty() or background.is_empty() or not raw.get("recent") is Array:
		return {}
	var entries: Array = raw["recent"]
	if entries.size() > MAX_RECENTS:
		return {}
	var recent: Array[Color] = []
	var keys: Dictionary = {}
	for entry: Variant in entries:
		var parsed: Dictionary = _parse_rgba(entry)
		if parsed.is_empty():
			return {}
		var key: String = entry
		if keys.has(key):
			return {}
		keys[key] = true
		recent.append(parsed["color"])
	return {"foreground": foreground["color"], "background": background["color"],
		"editing_background": raw["editing_background"], "recent": recent}


static func read_file(path: String) -> Dictionary:
	return DrawingPreferenceFile.read_file(path, MAGIC, MAX_BYTES, decode)


static func save_file(path: String, foreground: Color, background: Color,
		editing_background: bool, recent: Array[Color]) -> bool:
	if recent.size() > MAX_RECENTS:
		return false
	var encoded: Array[String] = []
	for item: Color in recent:
		encoded.append("#" + item.to_html(true).to_upper())
	var raw: Dictionary = {"schema": VERSION, "foreground": "#" + foreground.to_html(true).to_upper(),
		"background": "#" + background.to_html(true).to_upper(),
		"editing_background": editing_background, "recent": encoded}
	return DrawingPreferenceFile.save_file(path, raw, MAGIC, MAX_BYTES, decode)

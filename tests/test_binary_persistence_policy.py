"""Flag new JSON entry points in application code for persistence review."""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP_SOURCES = ("addons/drawing", "scripts", "prefab", "util")
GODOT_SOURCES = {".gd", ".tscn", ".tres"}
JSON_EXTENSION = re.compile(r"\.jsonl?\b", re.IGNORECASE)
TOKENS = re.compile(
    r"""(?P<comment>\#.*|//.*)|(?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')"""
    r"""|(?P<api>\b(?:JSON|serde_json)\s*(?:\.|::))"""
)

# Pin individual uses rather than exempting a whole file. See the persistence
# inventory for the reason each is outside the save/restore path.
AUDITED = {
    "addons/drawing/asset_browser_index.gd": {
        'const RETIRED_ATLAS_INDEX_SUFFIX: String = ".atlas-object-index.json"',
    },
    "addons/drawing/brush_settings.gd": {
        "var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))",
        "return JSON.stringify(data)",
    },
    "addons/drawing/canvas.gd": {
        r'var encoded: String = JSON.stringify(record) + "\n"',
    },
    "scripts/editing/clipboard.gd": {
        "var json: JSON = JSON.new()",
        'var text: String = JSON.stringify(data, "", true, true)',
    },
    "scripts/interface/drawing_composition.gd": {
        "return JSON.stringify([map_id, floor_id, level])",
        "return JSON.stringify([map_id, floor_id, level, view.position.x, view.position.y,",
    },
    "scripts/interface/raster_importer.gd": {
        'var installed: Variant = _bridge.call("eval", WEB_PICKER_SCRIPT % JSON.stringify(_web_key))',
        '_bridge.call("eval", "delete window[%s]" % JSON.stringify(_web_key))',
    },
    "scripts/navigation/preview_cache.gd": {
        "return JSON.stringify([map_id, floor_id, size.x, size.y, audience])",
    },
    "scripts/persistence/campaign_bundle.gd": {
        'for name: String in [root_path(path).get_file() + ".json", backup_path(path).get_file() + ".json"]:',
    },
    "scripts/persistence/native_scene.gd": {
        'var normalized: Variant = JSON.parse_string(JSON.stringify(canonical, "", true, true))',
        'return JSON.stringify(normalized, "", true, true).sha256_text()',
    },
    "scripts/presentation/player_output_session.gd": {
        'return JSON.stringify({"document_instance": document.get_instance_id(),',
    },
}


def json_references(source: str) -> list[tuple[int, str]]:
    references = []
    for number, line in enumerate(source.splitlines(), start=1):
        for token in TOKENS.finditer(line):
            if token.lastgroup == "comment":
                break
            if token.lastgroup == "api" or (token.lastgroup == "string" and JSON_EXTENSION.search(token[0])):
                references.append((number, line.strip()))
                break
    return references


class BinaryPersistencePolicyTests(unittest.TestCase):
    def test_application_json_references_are_reviewed(self) -> None:
        paths = {
            path
            for directory in APP_SOURCES
            for path in (ROOT / directory).rglob("*")
            if path.suffix in GODOT_SOURCES and path.is_file()
        }
        paths.update((ROOT / "native/drawing_brush/src").rglob("*.rs"))
        for project in (ROOT, ROOT / "drawing"):
            paths.update(path for path in project.iterdir() if path.suffix in GODOT_SOURCES and path.is_file())
        actual = {}
        unexpected = []
        for path in sorted(paths):
            relative = path.relative_to(ROOT).as_posix()
            for number, line in json_references(path.read_text(encoding="utf-8")):
                # Count repeated lines as new uses too.
                allowed = AUDITED.get(relative, set())
                seen = actual.setdefault(relative, set())
                if line not in allowed or line in seen:
                    unexpected.append(f"{relative}:{number}: {line}")
                seen.add(line)
        self.assertFalse(unexpected, "\nUnaudited JSON references:\n" + "\n".join(unexpected))
        self.assertEqual(actual, AUDITED, "Keep the audit list aligned with the actual code")

    def test_guard_detects_serializers_and_paths_but_ignores_comments(self) -> None:
        source = "\n".join((
            "# Historical JSON.parse_string(text)",
            'var data = JSON.parse_string(FileAccess.get_file_as_string(slot))',
            'const SETTINGS = "user://legacy.json.bak"',
            'const EXPLANATION = "JSON is unsupported"',
            'let data = serde_json::from_slice(bytes);',
        ))
        self.assertEqual([number for number, _ in json_references(source)], [2, 3, 5])

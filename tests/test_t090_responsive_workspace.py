"""T-090 bounded responsive chrome, keyboard/wheel and MIT tool-icon contracts.

The native counterpart verifies resize behavior and tab-glyph pointer dispatch,
menu items and hovered SpinBox wheel behavior with pinned Godot/Xvfb.
"""

from __future__ import annotations

import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from check_native_t090_log import verify  # noqa: E402


class ResponsiveDrawingWorkspaceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workspace = (ROOT / "addons/drawing/workspace.gd").read_text()
        self.topbar = (ROOT / "addons/drawing/editor_top_bar.gd").read_text()

    def test_desktop_resize_preserves_logical_ui_pixels(self) -> None:
        project = (ROOT / "drawing/project.godot").read_text()
        for property_ in (
            'window/stretch/mode="disabled"',
            'window/size/min_width=800',
            'window/size/min_height=600',
        ):
            self.assertIn(property_, project)
        self.assertNotIn('window/stretch/mode="canvas_items"', project)
        self.assertIn("Control.PRESET_FULL_RECT", self.workspace)
        self.assertIn("Control.SIZE_EXPAND_FILL", self.workspace)
        self.assertIn("editor_column.add_child(tabs_line)", self.workspace)
        self.assertIn("editor_column.add_child(canvas)", self.workspace)
        self.assertNotIn("root.add_child(tabs_line)", self.workspace)
        canvas = (ROOT / "addons/drawing/canvas.gd").read_text()
        self.assertIn("texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST", canvas)
        self.assertIn("_draw_pixel_grid_overlay()", canvas)
        self.assertIn("var show_pixel_grid: bool = true", canvas)
        self.assertIn("func _raster_screen_rect(area: Rect2i)", canvas)
        self.assertIn("_raster_screen_rect(area), false", canvas)
        self.assertIn("Pixel grid at high zoom", self.workspace)
        self.assertIn("func _toggle_pixel_grid()", self.workspace)

    def test_file_and_object_commands_are_outside_window(self) -> None:
        file_section = self.workspace.split('top_bar.add_menu_spec("File"', 1)[1].split(
            'top_bar.add_menu_spec("Object"', 1)[0]
        window_section = self.workspace.split('top_bar.add_menu_spec("Window"', 1)[1].split(
            'top_bar.set_menu_checked("Window"', 1)[0]
        object_section = self.workspace.split('top_bar.add_menu_spec("Object"', 1)[1].split(
            'top_bar.add_menu_spec("Edit"', 1)[0]
        for label in ("Close Tab", "Open…", "4: KEY_MASK_CTRL | KEY_W", "1: KEY_MASK_CTRL | KEY_O"):
            self.assertIn(label, file_section)
        for label in ("New Source", "Open Source…", "Rename Source…", "Save Source As…"):
            self.assertIn(label, object_section)
            self.assertNotIn(label, file_section)
            self.assertNotIn(label, window_section)
        for label in ("Reset workspace layout", "Show document tabs"):
            self.assertIn(label, window_section)
        # T-309 registers panel commands dynamically, including the lazy
        # Asset Browser; the native witness exercises actual popup recovery.
        self.assertIn('set_checkable_menu_section("Window", "Panels"', self.workspace)
        self.assertIn('ids.append("asset_browser")', self.workspace)
        self.assertIn('handlers.append(_reveal_workspace_panel.bind(panel_id))', self.workspace)
        self.assertNotIn("Float selected dock group", window_section)
        self.assertIn("KEY_N: new_drawing()", self.workspace)

    def test_per_tab_close_keeps_unsaved_guard(self) -> None:
        self.assertIn("tab_bar.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ALWAYS", self.workspace)
        self.assertIn("tab_bar.tab_close_pressed.connect(_request_close_tab)", self.workspace)
        self.assertIn("_tab_close_hit(click.position)", self.workspace)
        self.assertIn("close_dialog.popup_centered()", self.workspace)
        self.assertIn("_request_close_tab(active_tab)", self.workspace)

    def test_brush_wheel_and_keys_are_field_actions(self) -> None:
        self.assertIn("if mouse.shift_pressed", self.topbar)
        self.assertIn("elif source is SpinBox:", self.topbar)
        self.assertIn("spin.value = clampf", self.topbar)
        self.assertIn("source.accept_event()", self.topbar)
        self.assertIn("KEY_BRACKETLEFT, KEY_BRACKETRIGHT", self.workspace)
        self.assertIn('active_tool not in ["Brush", "Eraser"]', self.workspace)
        self.assertIn("focused is LineEdit", self.workspace)

    def test_at_icons_license_and_standalone_staging(self) -> None:
        license_file = ROOT / "addons/drawing/icons/LICENSE.at-icons.txt"
        self.assertEqual(license_file.read_bytes(), (ROOT / "addons/at-icons/LICENSE.txt").read_bytes())
        self.assertIn("MIT License", license_file.read_text())
        for target, source in {
            "brush": "brush", "eraser": "eraser", "select": "selection_square",
            "move": "move", "text": "text", "pan": "hand",
        }.items():
            actual = (ROOT / f"addons/drawing/icons/{target}.svg").read_bytes()
            original = (ROOT / f"addons/at-icons/control/{source}.svg").read_bytes()
            with self.subTest(icon=target):
                self.assertEqual(actual, original)
                self.assertIn(b"<svg", actual)
        for builder in ("build_drawing_app.py", "build_drawing_contract_consumer.py"):
            staged = (ROOT / "tools" / builder).read_text()
            self.assertIn('license_file = icons / "LICENSE.at-icons.txt"', staged)
            self.assertIn('shutil.copy2(license_file', staged)

    def test_tool_rail_pointer_dispatch_and_focus(self) -> None:
        native = (ROOT / "drawing/tests/responsive_workspace_native.gd").read_text()
        self.assertIn("await click_at(button.get_global_rect().get_center())", native)
        self.assertIn("app.active_tool == name and button.button_pressed", native)
        self.assertIn('app.tool_buttons["Brush"].focus_mode == Control.FOCUS_ALL', native)
        self.assertNotIn("check_tool_glyph_centers", native)

    def test_native_witness_covers_pointer_resize_and_scaling(self) -> None:
        source = (ROOT / "drawing/tests/responsive_workspace_native.gd").read_text()
        for term in ("T090_NATIVE_PASSED", "root.push_input", "get_texture().get_image()",
                     "Vector2i(800, 600)", "Vector2i(1920, 1080)", "1.5, 2.0",
                     "click_at(close_point)", "wheel_at(hover, 1)", "KEY_BRACKETRIGHT"):
            self.assertIn(term, source)

    def test_overflow_checkmarks_and_ci_oracle(self) -> None:
        self.assertIn("var _more_item_ids: Dictionary", self.topbar)
        self.assertIn("_more_item_ids[Vector2i(index, command)] = item_id", self.topbar)
        self.assertIn("more.set_item_checked(item_id, original.is_item_checked(command))", self.topbar)
        self.assertIn("more_popup.set_item_checked(more_id, enabled)", self.topbar)
        model = (ROOT / "drawing/tests/topbar_overflow_smoke.gd").read_text()
        for term in (
            "T090_OVERFLOW_PASSED", "View › Show grid",
            "View › Pixel grid at high zoom", "Window › Show document tabs",
            "_more_selected(tabs_id)", "view_popup.set_item_disabled(0, true)",
        ):
            self.assertIn(term, model)
        native = (ROOT / "drawing/tests/responsive_workspace_native.gd").read_text()
        self.assertIn('await pointer_at(more_target, true)', native)
        self.assertIn('await pointer_at(more_target, false)', native)
        workflow = (ROOT / ".github/workflows/godot-check.yml").read_text()
        self.assertIn("res://tests/topbar_overflow_smoke.gd", workflow)
        self.assertIn("--marker T090_OVERFLOW_PASSED", workflow)

    def test_cold_native_workflow_builds_required_extension_before_import(self) -> None:
        workflow = (ROOT / ".github/workflows/godot-native-t090-workspace.yml").read_text()
        self.assertIn("make build TOOLCHAIN=system", workflow)
        self.assertIn("./.github/actions/setup-godot-ci", workflow)
        self.assertNotIn("python3 tools/build_drawing_app.py --in-place", workflow)
        self.assertLess(workflow.index("make build TOOLCHAIN=system"),
                        workflow.index("res://tests/responsive_workspace_native.gd"))
        self.assertIn("--audio-driver Dummy", workflow)
        self.assertIn("tools/check_native_t090_log.py", workflow)

    def test_individual_panel_native_witness_is_required(self) -> None:
        makefile = (ROOT / "Makefile").read_text()
        workflow = (ROOT / ".github/workflows/godot-native-t090-workspace.yml").read_text()
        target = "test-window-panels: import-drawing import-atlas"
        block = makefile.split(target + "\n", 1)[1].split("\n# ", 1)[0]
        self.assertEqual(block.count("set -euo pipefail"), 2)
        for term in ("t309_window_panels_native.gd", "t309_atlas_window_panels_native.gd",
                     "--marker T309_NATIVE_PASSED", "--marker T309_ATLAS_PASSED"):
            self.assertIn(term, block)
        self.assertIn("make test-window-panels TOOLCHAIN=system", workflow)
        self.assertIn("/tmp/t309-native.log", workflow)

    def test_native_log_verifier_fails_closed(self) -> None:
        good = "T090_NATIVE: 36 checks; 0 failed\nT090_NATIVE_PASSED: 36 checks\n"
        self.assertTrue(verify(good)[0])
        self.assertTrue(verify(good + "ERROR: Texture with GL ID of 24: leaked 1364 bytes.\n")[0])
        for bad in (
            good.replace("36 checks", "35 checks"),
            good.replace("0 failed", "1 failed"),
            good + "SCRIPT ERROR: broken\n",
            "ERROR: runtime fail\n" + good,
            good + "ERROR: unknown fatal\n",
            "T090_NATIVE_PASSED: 36 checks\n",
        ):
            with self.subTest(bad=bad[:40]):
                self.assertFalse(verify(bad)[0])


if __name__ == "__main__":
    unittest.main()

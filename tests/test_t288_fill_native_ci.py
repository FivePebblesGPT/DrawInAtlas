"""T-288: the optional fill-to-frame runner must build real native tile authority."""

from __future__ import annotations

import re
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/godot-native-t068-fill.yml"
LOCK = ROOT / "toolchain.lock.toml"
MAKEFILE = ROOT / "Makefile"


def validate_fill_workflow(text: str) -> None:
    """Reject a runner that would profile an unregistered or wrong native engine."""
    lock = tomllib.loads(LOCK.read_text(encoding="utf-8"))
    godot_tag = lock["godot"]["version"].removesuffix(".stable")
    if not re.search(rf"(?m)^    container: barichello/godot-ci:{re.escape(godot_tag)}@sha256:[a-f0-9]{{64}}$", text):
        raise ValueError("fill runner must use a pinned upstream Godot CI image")
    steps = re.split(r"(?m)^      - (?=name:|uses:)", text)
    setup = [i for i, step in enumerate(steps) if "uses: ./.github/actions/setup-godot-ci\n" in step]
    build = [i for i, step in enumerate(steps) if "make build TOOLCHAIN=system" in step]
    profiling = [i for i, step in enumerate(steps) if "tools/benchmarks/t068_fill_process_profile.py" in step]
    if len(setup) != 1 or len(build) != 1 or len(profiling) != 1 or not setup[0] < build[0] < profiling[0]:
        raise ValueError("fill runner must prepare its toolchain and build before sampling the native framebuffer")
    if "set -euo pipefail" not in steps[build[0]]:
        raise ValueError("native build must fail closed")
    if not re.search(r"(?m)^\s+run: \|\s*$", steps[build[0]]):
        raise ValueError("native build must be an executable CI step")
    if "NATIVE_EXTENSION_READY" not in (ROOT / "addons/drawing/native_extension_probe.gd").read_text():
        raise ValueError("native startup probe was removed")
    make = MAKEFILE.read_text(encoding="utf-8")
    for required in ("build: import-drawing import-atlas", "stage-drawing: native",
                     "import-atlas: native", "tools/prepare_native_project.py",
                     "res://tests/native_extension_ready.gd", "bash tools/build_native_brush.sh"):
        if required not in make:
            raise ValueError(f"native build contract changed: {required}")


class FillNativeCiTests(unittest.TestCase):
    def test_real_on_demand_workflow_builds_registered_native_engine(self) -> None:
        validate_fill_workflow(WORKFLOW.read_text(encoding="utf-8"))

    def test_missing_or_reordered_native_preflight_is_rejected(self) -> None:
        source = WORKFLOW.read_text(encoding="utf-8")
        build_step = re.search(r"(?ms)^      - name: Build mandatory native.*?(?=^      - name:|\Z)", source)
        self.assertIsNotNone(build_step)
        assert build_step is not None
        for mutation in (
            source.replace("make build TOOLCHAIN=system", "true"),
            source.replace("make build TOOLCHAIN=system", "make stage-drawing TOOLCHAIN=system"),
            source.replace("set -euo pipefail", "set -e", 1),
            re.sub(r"container: .*", "container: barichello/godot-ci:latest", source),
            source.replace("uses: ./.github/actions/setup-godot-ci", "uses: actions/checkout@v7.0.1"),
            source.replace(build_step.group(), "").replace("      - name: Upload measured evidence", build_step.group() + "      - name: Upload measured evidence"),
        ):
            with self.subTest(mutation=mutation[:80]), self.assertRaises(ValueError):
                validate_fill_workflow(mutation)


if __name__ == "__main__":
    unittest.main()

# T-330: binary campaign generations and sparse manifests

Linux x86_64, Godot `4.8.stable.official.6b1d9928d`, Rust `1.100.1`.
Baseline: `02f3bbc8` (T-329).

Campaign roots, recovery roots, generation indexes, frozen Drawing/Object
indexes and sparse manifests now use bounded object-free binary envelopes.
Canonical dictionary ordering makes metadata bytes independent of insertion
order. Native `.scn` generation metadata and `.zst` chunk files retain
their established physical layout.

The root digest is attached to the bytes verified by Open. A short native
file lease serializes backup and root publication; a second writer in the
publication window cannot alter either pointer. Reused manifests retain
their originally authorized compressed chunk digests. Verification checks
those bytes without inflating the tiles, and first demand still authorizes
the exact RGBA8 bytes with the native store.

See the [physical contract](../DRAWING_STORAGE_CONTRACT.md).

## Verification

| Witness | Local result |
| --- | --- |
| Native campaign Save/Open | 144/144: envelopes, empty and missing-head recovery, lease conflicts, signed tiles, typed Objects, fonts, clean-manifest reuse and no JSON migration |
| Whole-project Copy | 48/48, including partial copy rollback and rejection of a substituted valid backup |
| Editor Save/Load | 23/23, headless and X11/Mesa |
| Atlas native layer/history Save/Open | 27/27, X11/Mesa |
| World mapping | 125/125, including typed registry, sparse pixels and stable IDs |
| `make check TOOLCHAIN=system` | Pass: both native imports, standalone `.drawing` and asset authorization, native sparse admission/eviction, Atlas history, Python/Ruff/ty and 48 Rust tests; `/tmp/opencode/t330-make-final.log` |
| `tools/check_offline_toolchain.py` | 7/7 stages, including cold network-isolated `make bundle-check`, repeated lint and bundle verification; logs in `/tmp/opencode/t330-cold-verified` |
| `tools/replay_godot_ci.py --allow-dirty` | 46/46 local desktop workflow steps, including Linux export; `/tmp/opencode/t330-fast-ci/report.json`. GitHub-hosted exact-head verification remains T-333. |
| Native file lease (two Godot processes) | Second process returned `ERR_BUSY` while held, then acquired the same marker after release |
| In-flight Open fail-first | On `02f3bbc8`, Save returned success and replaced the concurrently published root (probe exit 1). The candidate returns `STALE_ROOT` and retains the winning generation (exit 0). |
| Standalone `.drawing` wire control | Baseline and candidate produced the same `DIADRAW2` SHA-256 for a fixed document with signed hidden-RGB pixels (`519788a9…802d64f`), and both reopened it exactly |

The optional legacy layer UI smoke still reports the two pre-existing
wrapped-label width assertions. The optional world/projection documentation
suites retain two unrelated historical Kanban assertions that expect
T-009/T-039 at Manual Review; both fail identically on the baseline. The
affected persistence documentation checks pass.

## Sparse fixture measurements

Three alternating JSON/binary runs used the same two distant authored tiles
and incremental retry after injected failure. See `T066_BENCHMARK` /
`T330_METADATA_BYTES` in `/tmp/opencode/t330-bench-{json,binary}-{1,2,3}.log`.

| Measure | JSON baseline | Binary |
| --- | ---: | ---: |
| Root + generation + manifest + registry + Object snapshot | 3,191 B | 2,159–2,161 B (about 32% smaller) |
| Median initial Save | 21.97 ms | 22.76 ms |
| Median incremental retry | 18.75 ms | 22.11 ms |
| Median warm Open (seven opens per process, median of three process medians) | 3.54 ms | 4.46 ms |
| Initial / retry instrumented file writes | 8 / 6 | 8 / 6 |

The binary root and empty Object snapshot are both slightly larger than
their JSON equivalents; compression saves most bytes in the larger records.
This small synchronous storage fixture is diagnostic and does not establish
latency for large campaigns, other filesystems or physical power-loss behavior.

# T-329: binary-only `.drawing` files

Linux x86_64; Godot `4.8.stable.official.6b1d9928d`, Rust `1.100.1`.
Implemented on `sprint/2026-12-18` from `56c500b95cec727a9721300e7369838f8f03cce3`.

- `DrawingFileIO` writes and reads `DIADRAW2` only. In-memory clone payloads
  contain raw RGBA8, signed integer tile coordinates, typed semantic records
  and raw font bytes. Portable sources and immutable Atlas revisions use the
  same envelope. There is no old-file migration.
- Object operations that have an authorized digest verify the captured bytes
  before decoding. Standalone Object Import/Export still stage the exact
  selected bytes. Atlas registry Export writes a portable envelope with the
  authoritative registry name, local frame and revision.
- The first `make check` after switching the registry writer exposed the
  campaign font collector trying to parse an Object revision as JSON:
  T-066 failed at generation Save (`Invalid Object source font data`).
  Campaign verification now parses the already digest-checked Object buffer,
  collects font identities and leaves Object documents and native owners
  unloaded. The campaign test copies and reloads a generation with a font
  used only by an Object, then rejects a copy missing that font. A
  digest-matching retired Object is refused before campaign Save stages
  any file or marks a savepoint.

## Local validation

Fail-first: staged the previous `56c500b9` Drawing build with the updated
T-310 fixture. It failed 2/307 checks (exit 1): both Open paths and the
in-memory decoder still accepted the retired JSON schema. The binary-only
build passes 307/307.

| Command or witness | Result |
| --- | --- |
| `make check TOOLCHAIN=system` | Pass: Python, Ruff/ty, 48 Rust tests, both native consumers and full Make test target |
| T-310 / T-110 / T-315 | 307/307 typed file, 38/38 binary authorization, 45/45 native source admission checks |
| T-148 native Object draft / T-066 | 38/38 Object draft, 110/110 campaign bundle and 23/23 campaign editor checks |
| T-065 disk-backed benchmark | 49/49 checks on a 264,591-byte four-tile binary source; timings diagnostic only |
| Atlas registry and portable transfers | 96/96 asset-registry and 34/34 portable registry checks |
| `make test-object-sources` after both imports | T-093 56/56 model and 27/27 X11; T-120 21/21 X11; T-271 Atlas 24/24 X11 |
| `make test-object-drop` after both imports | T-308 40/40 standalone and 12/12 hosted X11 |
| Pending Save and Save As target identity | T-125 29/29 and T-132 34/34 using byte comparisons |
| `python3 tools/replay_godot_ci.py --allow-dirty --output /tmp/opencode/t329-fast-ci` | 46/46 local workflow steps, including the packaged Linux font witness; no commit attestation |
| `python3 tools/check_offline_toolchain.py --bundle .build/bundles/drawing-toolchain-linux-x86_64.tar.zst --output /tmp/opencode/t329-cold-offline` | 7/7 stages, including network isolation, cold `make bundle-check`, repeated lint and bundle verification |
| `python3 tests/check_explicit_types.py` | Pass |

The maintained T-310 benchmark modes all passed: sparse 138/138 (6,088
bytes), dense 138/138 (4,206,021 bytes), and layered 282/282 (344,641 bytes).
The local full Make log is `/tmp/opencode/t329-make-check-verified.log`.

This evidence is local. Hosted exact-head validation remains T-333. No
owner UX approval is inferred.

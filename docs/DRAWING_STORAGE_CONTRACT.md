# Portable Drawing and Atlas campaign storage — T-066 / T-330–T-332

T-330 converts T-066's generation records to binary. The existing per-document stride and sparse per-tile `.zst` layout remain in use. T-067's recommendation of 512×512 tiles for new documents and segmented packs has not been deployed.

The [persistence audit](PERSISTENCE_AUDIT.md) inventories the application
entry points and explains the remaining JSON interoperability and tooling uses.

## Authority, paths, and portable identity

The application accepts an absolute logical `Campaign.scn` path. Atlas writes a sibling `Campaign.atlas` atomic root pointer and `Campaign.atlas.bak` recovery pointer. Those point to immutable generation files:

```text
Project/
  Campaign.atlas                 # current atomic generation pointer
  Campaign.atlas.bak             # previous independently recoverable pointer
  Drawings/
    generations/<generation-id>/
      generation.bin             # checksummed file/object/font/document refs
      campaign.scn               # legacy native scene metadata (not pixels)
      registry.bin               # stable map/floor/detail -> DrawingDocument IDs
      objects.bin                # immutable Object Asset/instance index snapshot
    manifests/<document-id>/<manifest-sha256>.bin
    chunks/<prefix>/<canonical-tile-digest>.zst
  Objects/Campaign.scn.atlas-object-index.bin  # working Object registry, when published
  Objects/<asset-id>/vNNNNNN.drawing           # independently published source versions
  Fonts/OFL-1.1.txt
  Fonts/<licensed-font-id>.ttf
```

All generation references are project-relative, validated against symlinks, `..` and noncanonical paths, then SHA-256 verified before publication or acceptance. Root and generation schemas are `atlas-campaign-root-v3` and `atlas-campaign-generation-v3`; generic document metadata is `drawing-sparse-manifest-v2`. Atlas owns campaign membership and the `(map_id, floor_id, detail_id)` registry; the sparse codec has no Atlas dependency.

`DIACAMP2` (root, generation and Drawing index), `DIAOBJ02` (working and
frozen Object indexes) and `DIASPRS2` (sparse
document manifests) use the version-1, 56-byte [binary envelope](DRAWING_FILE_FORMAT.md#physical-envelope): eight-byte magic, little-endian version, compression, raw/stored lengths, stored SHA-256, then exactly one object-free Godot Variant dictionary (raw or Zstandard). The root is capped at 4 KiB; the other records at 16 MiB, both stored and decoded. Writers canonically order dictionary keys and preserve ordered sequences and typed values; the exact file bytes are hashed for immutable paths and cross-references. The retired JSON records are not read or migrated.

Every active authored detail has exactly one stable internal document ID and a recorded rational pixel density and explicit **per-document tile stride**. A detail never painted has a logical identity but no raster manifest or chunk data. No D0 artwork is synthesized beneath an empty higher-detail level. Grid/entrance overlays remain Atlas-owned.

## Sparse tile and exact-byte contract

Each populated tile is a canonical straight-RGBA8 byte array, including hidden RGB where alpha is zero. The canonical tile ID includes dimensions and bytes; its on-disk payload is lossless Zstandard (`.zst`). The generation index contains both this canonical digest and the compressed-file digest; the first load verifies the physical digest without decoding every raster. A viewport request decompresses only referenced tiles and checks the **canonical** digest again. A bounded LRU (`32 MiB`, at most `64` decoded entries) replaces unlimited image retention; load errors fail closed instead of fabricating transparent pixels.

The binary manifest stores signed chunk coordinates as integer pairs. Native raster projection still limits valid pixel coordinates to ±2⁵²; the binary record also preserves full-width integer metadata such as `9007199254740993` and `-9007199254740993`. Tile width is stored in each document manifest. Semantic dictionaries, editable text, source asset IDs, independently movable instance IDs and licensed font data remain portable.

## Application preferences

Drawing and the Atlas-hosted Object Editor use their respective Godot
`user://` directories. They store these versioned binary records separately
from artwork and Undo history:

| File in `user://` | Magic | Schema | Stored and decoded limit |
| --- | --- | --- | ---: |
| `drawing-workspace-dock-v1.bin` | `DIADOCK1` | 1 | 256 KiB |
| `drawing-workspace-preferences-v1.bin` | `DIAPREF1` | 3 | 2 KiB |
| `drawing-recent-colors-v1.bin` | `DIACOLR1` | 1 | 512 B |
| `drawing-recent-objects-root-v1.bin` | `DIAROOT1` | 1 | 4 KiB |

Writers hold a per-file lease while staging and verifying the replacement.
An identical record leaves the committed bytes in place. Readers can use a
valid binary `.bak` if replacement was interrupted; absent or invalid
preferences start from safe defaults. Retired preference JSON is ignored
without migration. Remembering an Objects folder does not authorize or scan
it on launch; the user must choose **Use last folder**. MyPaint `.myb` preset
interchange continues to use MyPaint's external protocol.

## Atomic generation publication and recovery

1. Atlas checks the last observed head digest and validates the map/floor/detail registry against the live campaign. Open grants the digest of the bytes it captured, even if another editor publishes during validation.
2. Only modified populated tiles become new compressed content-addressed blobs. Reused tiles and never-opened documents retain their previously verified manifest references. Removed maps/floors are excluded from the new index, but retained data is not immediately deleted (undo/old-generation safety).
3. Publish immutable, verified manifests, Object source references, font and OFL license files, and generation-scoped scene, registry, object index and generation index. Loading or publication fails on a missing/corrupt/tampered path, blob, licensed font or source asset.
4. Take a short OS lock on `Campaign.atlas.lock` and recheck the head digest before publishing either pointer. Preserve the verified old head as backup, then commit with one root-pointer rename. Process exit releases the lock; the empty marker may remain and is not project data. A failed write/rename never advances in-memory document savepoints.
5. On open, verify the head generation; on failure independently verify and recover the backup. Non-current data is retained for undo/recovery and can also be republished. A rejected concurrent writer retains its dirty document for manual resolution.

Object version files are independently immutable. Object operations publish
to the single working registry under its own lease. Campaign Save snapshots
that registry into `objects.bin` and rechecks the working lease before root
publication. Campaign Open and recovery use the chosen generation's frozen
rows and capture the working digest for later writes; they never overwrite
or adopt newer working rows as part of Open. A malformed working index cannot
grant a write lease. Whole-project Copy refuses an uncheckpointed working
index and checks the exact copied registry bytes. Undo retains a saved
variant after unbinding it. **Automatic orphan/dead-generation garbage
collection is deliberately disabled.**

Copy or rename the **entire enclosing project directory**. A partial copy cannot be treated as a complete project. Recovery covers tested interrupted writes and atomic renames; it is not a universal guarantee of power-loss durability. The old native `.scn` codec remains a historical test path. There is no migration.

## Loading and memory boundary

Project startup validates the indexes, briefly checks each referenced layer
tree and hashes the compressed tile files. It does not inflate raster tiles
or keep those documents resident. `AtlasDrawingRegistry` opens each authored
detail lazily; the layer panel uses verified blank/authored metadata.
Since T-316, every verified tile read from a sparse manifest is admitted to
the per-document Rust owner before publishing its Godot projection.
Read-only admissions consume the native 256 MiB aggregate tile/transaction/history budget, independently of the chunk decoder LRU. T-317 trims pristine reloadable sources on quiescent renderer misses (192 MiB high-water, 128 MiB target, up to 256 candidates), preserving original refs, native history, dirty bytes and logical manifest. Active edits and other non-render reads do not evict; insufficient eligible residency still fails closed at 256 MiB. I/O is synchronous during save and integrity preflight; large-map memory profiling remains open (T-148/T-149).

## Repeatable local evidence / bounded performance sample

Run the reproducible sparse-save and failure-injection witness:

```bash
godot --headless --path . --script res://tests/campaign_bundle_smoke.gd
godot --headless --path . --script res://tests/campaign_bundle_editor_smoke.gd
```

`campaign_bundle_smoke` checks exact signed pixels and hidden RGB, typed
semantic-only documents, data relocation, sparse reuse, stale and contending
writers, checked binary envelopes, and incomplete or damaged generations.
`campaign_bundle_editor_smoke` drives the editor Save/Load path, including
confirmation before discarding dirty Drawing documents on Load or Sample.
Sample reset preserves the observed root lease so intentional replacement
remains concurrency-safe. See [T-330 evidence](evidence/T-330-2026-12-18-binary-campaign-records.md).

A single local Linux headless run (2026-11-02, test run from current checkout; **not a controlled cross-device benchmark**) reported:

| Sparse save case | Wall-clock time | File writes (including staged files) | Renames | New compressed tile files |
| --- | ---: | ---: | ---: | ---: |
| First publish of two distant tiles | 13.5 ms | 8 | 8 | 2 |
| Incremental retry, one changed tile already safely staged by failed save | 11.5 ms | 6 | 6 | 0 |

The test measures `Time.get_ticks_usec()` and instrumented `AtlasStoreIO` operations on the same run; these numbers are **illustrative**, hardware/cache dependent, and should not be treated as a performance target. Total content-addressed tile blobs after the aborted save/retry: **3**, not billions for the huge sparse coordinate range. One small edit changes only its touched tile, not the entire document or map. Startup preflight hashes compressed files and uses additional proportional I/O; no CPU, peak RAM/VRAM or large-file-count measurements are claimed yet. **T-067** has now completed the [reproducible size/packing benchmark](DRAWING_CHUNK_GEOMETRY_BENCHMARK.md): 512 is the recommended *future new-document* stride and immutable segmented shared packs the candidate physical layout. **Neither is deployed by this v1 writer**; the versioned per-document stride and verified single-blob `.zst` paths remain unchanged pending tested adoption. The current per-tile `.zst` layout is `v1`, explicitly extensible rather than a preapproved permanent geometry.

## Reproducible portability and failure acceptance — T-071

These are **current implemented behaviors** verified by `tests/campaign_bundle_smoke.gd` and `tests/campaign_bundle_editor_smoke.gd`, not just an unimplemented design proposal. Run the fixtures on a **temporary test project** (the scripts create their own temporary folders), never delete files from a real user campaign:

```bash
# Run from the Atlas repository root with Godot 4.8 beta 2.
godot --headless --path . --script res://tests/campaign_bundle_smoke.gd
# Exercise the actual editor Save/Load UI and dirty-document protection.
xvfb-run -a godot --display-driver x11 --audio-driver Dummy \
  --rendering-method gl_compatibility --path . \
  --script res://tests/campaign_bundle_editor_smoke.gd
```

| Acceptance case / fixture operation | Expected result and source check |
| --- | --- |
| **Whole-directory relocation:** save a campaign with D0/D1, linked Object Assets and editable text, copy the enclosing project directory to a different name/location, reopen there and save again. | The new `Atlas.scn` *logical path* resolves relative `Drawings/`, `Objects/`, `Fonts/` references; stable IDs, pixels (including transparent hidden RGB), object links and licensed fonts survive. `campaign_bundle_smoke.gd::_portable_assets_and_fonts`. |
| **Partial copy:** omit `Fonts/lato-italic-v1.ttf` after copying the project directory. | Load fails validation. `_portable_assets_and_fonts` uses this font only in an Object source. The root pointer or generation's `campaign.scn` alone is not a complete backup. |
| **Missing or damaged referenced chunk:** corrupt the compressed `.zst` blob in a one-generation fixture, then remove the file entirely. | Load returns `ERR_FILE_CORRUPT` when there is no independently valid backup; the image is not silently replaced with transparency. `_corruption_and_precision`. In multi-generation projects, fallback is allowed **only** if the backup generation independently validates every reference. |
| **Interrupted new generation:** after saving two generations, remove the active `generation.bin` while the backup and its files remain. | `AtlasCampaignBundle.load()` returns `recovered = true`, with the **previous complete generation** and its exact old pixels; `_run`. |
| **Failed write or root-pointer rename:** inject a generation-file write failure or a `.atlas` root rename failure after a valid first save. | Save fails without advancing the authoritative root or the dirty document savepoint. The prior generation still loads; a later complete retry can succeed. `_failures_and_sparse`. |
| **Concurrent editors:** open two writers at the same root digest, publish from one, then try to publish from the stale other. | The stale writer receives `STALE_ROOT` and retains its changes rather than replacing the other writer's root. `_failures_and_sparse`. |
| **Large signed coordinates:** save and reload a pixel near both ends of the ±2⁵² projection bound. | Integer chunk addresses preserve exact pixel bytes; out-of-projection writes are rejected. `_corruption_and_precision`. |
| **Unpainted authored detail:** create a logical D1 without raster pixels and save. | D1 remains blank/unallocated rather than borrowing D0 artwork; opening it does not hydrate every document. `_run`. |

**What recovery does not guarantee:** arbitrary power-loss/directory-durability semantics, backups made by copying only selected files, an automatic repair of corrupted user data, or migration of historical native-only `.scn` campaigns. The implementation intentionally retains old generations and unreferenced saved assets; no production garbage collector/Optimize Project is implemented. Partial copies may be rejected even if a subset of art looks readable: do **not** normalize failure by inventing blank tiles.

**Versioned geometry remains independent of buffering:** each document's persisted `tile_stride` is part of `drawing-sparse-manifest-v2`; signed coordinate interpretation must never change silently. The `DrawingRasterImport.import_image()` edit-region default is **128**, legacy `AtlasRasterChunk.SIZE = 256` is a historical baseline, and a renderer's GPU upload tile is a separate choice. [[T-067]] measured 256/512/1024/2048; **512** is a future default recommendation, not a migration or deployed switch. Production physical packing uses individual verified Zstandard blobs; there is no deployed shared pack. A future pack writer/retiling pass must pass the same complete-generation publication, exact RGBA8, signed-coordinate, interrupted-write and backup-fallback tests before adoption.

**Authority references:** [[DECISIONS_DRAWING_ATLAS_2026-11-01]] (approved architecture), [[T-066]] (shipped format), [[T-067]] (measured but undeployed recommendations), [T-029 dictionary audit](DICTIONARY_CONVERSION_AUDIT.md), [T-030 raster import](RASTER_CHUNK_IMPORT.md), and [chunk geometry benchmark](DRAWING_CHUNK_GEOMETRY_BENCHMARK.md). This T-071 documentation-only change does not alter save bytes, create a new UI workflow or approve any manual-review gate.

## Test commands and separate review gates

```bash
python3 -m unittest discover -s tests -p 'test_drawing*.py'
python3 tests/check_explicit_types.py
python3 tools/validate_ticket_store.py
godot --headless --editor --path . --import --quit
godot --headless --path . --script res://tests/storage_smoke.gd
godot --headless --path . --script res://tests/drawing_world_mapping_smoke.gd
godot --headless --path . --script res://tests/drawing_composition_smoke.gd
```

T-066 is storage-engineering work and has **no owner-review gate**. It does not close T-056/T-059 (hands-on UX), T-064 (nested assets), T-065 (Asset Browser/NULL prompts), T-067 (future stride/pack deployment), nor T-071 (this broader documentation sync). Windows runtime and literal power-loss resilience remain unverified; CI workflow success on GitHub cannot be claimed without a remote run.

**Validation note:** one combined regression attempt encountered a process abort in the legacy `storage_smoke.gd` test without a diagnostic assertion. An isolated rerun passed all 77 checks. The new bundle tests passed in the same verification period; this intermittent failure remains unexplained. The standalone Drawing clean Linux x86_64 release export and packaged font/license probe also passed, demonstrating that the shared generic package still exports independently of Atlas.

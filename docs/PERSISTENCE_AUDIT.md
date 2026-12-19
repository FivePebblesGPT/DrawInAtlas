# Application persistence audit — T-333

The [binary storage contract](DRAWING_STORAGE_CONTRACT.md) is authoritative
for current application-owned records. The projects share one Drawing
implementation; standalone and hosted settings use separate Godot user
directories. Old JSON files have no migration or load path.

## Files and publication boundaries

| User or host path | Owner and on-disk representation |
| --- | --- |
| Drawing Save, Save As, Open and portable source exchange | `addons/drawing/file_io.gd` writes `DIADRAW2` `.drawing` files through verified same-directory staging. `asset_browser_index.gd`, `asset_browser_transfer.gd` and `linked_objects.gd` use the same binary reader and verify identities and observed file bytes. Atlas Object revisions use this codec too. |
| Atlas Save, Load, and recovery | `scripts/interface/editor.gd` calls `AtlasCampaignStore.save_portable` / `load_portable_result`. `scripts/persistence/campaign_bundle.gd` publishes the `DIACAMP2` `.atlas` pointer and `.atlas.bak` recovery pointer; a generation references binary `generation.bin`, Drawing `registry.bin`, Object `objects.bin`, and native Godot `campaign.scn`. Pending roots are not load candidates. |
| Sparse campaign artwork and redistributable fonts | `addons/drawing/bundle_manifest.gd` and `chunk_store.gd` write typed `DIASPRS2` manifests and per-tile `.zst` payloads. Tile identity covers dimensions and exact RGBA8 bytes, including RGB under zero alpha. The generation checks physical bytes and references; the authored detail remains lazy. Font bytes and the OFL license are validated external assets. |
| Atlas Object library operations, Object-only copy and whole-project copy | `scripts/objects/object_library.gd` publishes immutable `.drawing` revisions and one leased `DIAOBJ02` working index. `objects.bin` is its frozen generation checkpoint. `scripts/persistence/campaign_copy.gd` copies the verified project components, including retained recovery, and checks that the working index exactly matches the current checkpoint. Files copied as opaque user assets acquire no persistence authority or parser. |
| Dock, workspace, palette and last Objects folder | `addons/drawing/preference_file.gd` publishes bounded typed Variant records and reads a validated binary `.bak` after a failed or interrupted replacement. Each preference has its own magic, schema and limits. Source roots are remembered without scanning or authorization until the user acts. |
| Native single-scene storage adapter and scene staging | `scripts/persistence/campaign_store.gd`, `store_io.gd` and `native_scene.gd` also retain the direct native `.scn` and `.bak.scn` path used by storage-contract tests. The editor uses portable generations. PackedScenes use Godot's binary resource codec. The `user://drawinatlas_native_io/` scene files are scratch staging, not recovery candidates. |

File leases reserve a path; they do not contain saved state. Legacy `.json`
campaign pointer and Object-index names survive only for rejection and to
prevent standalone writes into a managed folder. An old preference sibling
is ignored, and JSON at a current binary path fails format validation.

The native scene `semantic_digest` is part of the PackedScene seal:
`AtlasNativeScene._digest()` normalizes a sorted semantic dictionary in
memory before computing the existing digest. No JSON is written, read as
scene data, or used to recover a generation. Changing this normalization
would change the seal, so the audit retains it and the independent native
scene roundtrip/corruption tests.

## JSON outside application persistence

- `addons/drawing/brush_settings.gd`: reads bundled `.myb` preset documents
  and sends configured MyPaint protocol text to the Hokusai brush. The user
  brush overrides themselves are in the binary workspace preferences.
- `scripts/editing/clipboard.gd`: versioned clipboard interchange.
  Collaboration's primitive dictionaries can also cross an external JSON
  transport in tests, but are not persisted by the application.
- `scripts/interface/drawing_composition.gd`,
  `scripts/navigation/preview_cache.gd`, and
  `scripts/presentation/player_output_session.gd`: transient, in-memory keys.
  `scripts/interface/raster_importer.gd` quotes strings for the browser;
  image import/export is external PNG, JPEG or WebP interchange.
- `addons/drawing/canvas.gd`: opt-in T-095 JSONL diagnostics written only
  for an explicitly selected local trace. No live application state is
  loaded from it. Toolchain manifests, benchmark or CI reports, test fixtures,
  archived examples, and third-party `godot_ai`, `gdUnit4` and `at-icons`
  resources belong to development tooling or external protocols.

`tests/test_binary_persistence_policy.py` runs in `make test`: it scans the
owned Godot and native application sources for new JSON API references and
JSON paths. Exceptions are tied to the exact audited source lines. This
guard supplements the executable Open, Save, backup, copy and preference
rejection tests; it is not a general-purpose code parser or proof of behavior.

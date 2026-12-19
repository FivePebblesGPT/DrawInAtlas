# Native canonical tile store — ABI v1 (T-148, incremental)

**Scope and status (2026-11-15):** `DrawingNativeTiles` and the paired `DrawingNativeBrush.apply_tile_batch` → `commit_tiles` path are used by production `DrawingCanvas` for Hokusai presets and Eraser. **The Rust store is now retained by each `DrawingDocument` across native gestures**, and its Undo/Redo tokens are replayed on the real document history timeline. The Godot document still publishes full RGBA8 consumer snapshots for rendering, save and other editing tools. Ordinary non-brush `_publish_edit` / `_publish_tile_edit` operations now join this same history through one checked external whole-tile adoption call when the native store is current. Metadata-only document revisions now use a checked native revision advance, preserving both canonical tiles and native history tokens. T-148 **remains In Progress**: bounded direct subtree retirement now preserves unaffected native raster history, but rejected retirement, previously owned text rasterization, detached/global replay and other unbridged producers can still require a checked rebase. Universal native authority is not established. T-149 owns subsequent display/Atlas/persistence consumer conversion. See [mixed-raster checkpoint](evidence/T-148-2026-11-15-mixed-raster.md), [metadata checkpoint](evidence/T-148-2026-11-15-metadata-revisions.md), [never-authorized raster subtree evidence](evidence/T-148-2026-11-15-unreferenced-raster.md), and [native-owned subtree evidence](evidence/T-148-2026-11-15-parked-subtrees.md).

**T-153 update (2026-11-16):** Production Brush and Eraser use one
Hokusai/libmypaint rasterizer. `begin_stroke` accepts a **preset text instead
of a renderer mode**. On Eraser, Rust applies the Hokusai dab alpha to reduce
original source alpha and preserves source RGB. Other generic native
selection/tile/history mechanisms remain unchanged. Historical NativeHard
benchmarks are not current correctness or timing oracles.

**Semantic-only subtree removal (T-179, 2026-11-16):**
`DrawingDocument.remove_subtree()` checks the exact native metadata revision
*before* deleting any semantic-only subtree, for recorded local, unrecorded
and host-owned history modes. An active native edit returns `NATIVE_METADATA`,
and native-ahead revisions return `STALE_REVISION`; both leave the hierarchy,
local history cursor, dirty state and canonical RGBA8/native Undo tokens
unchanged. A successful deletion advances both revisions exactly once and
never evicts the native store; local recorded structural Undo/Redo uses the
T-176 checked replay boundary. The T-168 raster-bearing park/retire path and
native-absent operations are unchanged. This does not confer universal
T-148 host-history authority. See [T-179 evidence](evidence/T-179-2026-11-16-semantic-removal.md).

**Bounded native-history transport (T-229, 2026-11-22):** A
`DrawingDocument` whole-tile Undo/Redo envelope is rejected with
`HISTORY_TARGET` if `tile_count * stride * stride * 4 * 3` exceeds 256 MiB
(the same conservative source/before/after span budget as the native store).
This check precedes lazy source callbacks, detached tile construction and
native token consumption. The `DrawingNativeTiles.replay_detached_history`
and `replay_history_token` GDExtension entries independently enforce the
same stride-dependent cap **before** converting `PackedByteArray` payloads
into Rust `Vec<u8>`. The 128-tile identity limit is retained; at stride 2048,
at most five tiles fit this envelope. This is a conservative transfer bound,
not a claim about process RSS, fully resident mixed-document history, or
completion of universal T-148 authority. [Execution evidence](evidence/T-229-2026-11-22-history-budget.md).

**Stride-dependent direct-edit transfer bound (T-231, 2026-11-22):**
With an attached store, `_publish_edit` (pixel maps) counts unique storage
tile IDs and `_publish_tile_edit` checks patch tile count **before** lazy
source reads. `_install_prepared_edit` rechecks the three-span envelope,
`tile_count * stride² * 4 * 3 <= 256 MiB`, with at most 128 tiles before
constructing full RGBA8 adoption descriptors. Both
`DrawingNativeTiles.adopt_external_edit` and `adopt_untracked_edit` check
the same bound **before** converting `PackedByteArray` into Rust `Vec`.
Six 2048px tiles reject, 64px signed small edits still commit and retain
byte-exact history/Save/Open. Non-native historical edit production is
unchanged; aggregate resident memory and general native ownership are not
claimed. [Execution evidence](evidence/T-231-2026-11-22-direct-budget.md).

**First direct tile-local edit bootstrap (T-232, 2026-11-22):** When the
Rust class is available but the document has no attached native store,
`_publish_tile_edit` preflights the same bound and safe signed projection
*before* resolving pending sources. After the source-identity validation,
`_install_prepared_edit` configures a **provisional** `DrawingNativeTiles`
store at the live document revision and imports only touched original tile
bytes. Its `adopt_external_edit` (or `adopt_untracked_edit`) must succeed before
the store is attached to the `DrawingDocument`. A failed preflight, source
import or Rust adoption cannot install a partial native owner or any Godot
projection. Successful recorded edits produce the same full-tile
`DrawingDelta` with native token as existing attached edits; untracked
edits never invent an Undo token. Public `request_chunk` produces a *copy*,
not a valid session-owned source identity. The older global-pixel
`_publish_edit` path still deliberately retains native-absent production;
T-148 and T-149 remain open. [T-232 evidence](evidence/T-232-2026-11-22-tile-bootstrap.md).

## Native Brush publication input preflight (T-234)

Before `_publish_native_tile_edit` calls any lazy source provider, the
Godot document validates a complete native output descriptor set: one to 128
signed, canonical in-projection tiles, a conservative three-span transfer
envelope no larger than 256 MiB, matching expected source identities and
in-tile dirty rectangles, and exactly `stride * stride * 4` RGBA8 bytes for
each tile. It freezes the incoming RGBA8 buffers and metadata, then checks
that no lazy callback modified the caller-owned inputs before yielding a
prepared document edit. Rejection publishes neither pixels nor document
revision. This applies to the native Brush projection only; the separate
Rust transaction's own authorization and memory limits still apply.
[T-234 evidence](evidence/T-234-2026-11-22-publication-preflight.md).

## Direct pixel-map input preflight (T-236)

`DrawingDocument._publish_edit` validates *all* changed signed, canonical
coordinates and their original/replacement RGBA8 values, and applies the
128-tile/256 MiB native transfer envelope, **before** invoking any pending
source callbacks. It stages immutable copies of caller-owned pixel maps and
retains a SHA-256 fingerprint of each resolved source tile. Before Rust
adoption it rechecks both input maps and original tile bytes; an in-place
reentrant mutation cannot pass using only an unchanged `DrawingRasterTile`
identity or document revision. Invalid edits publish no new document pixels,
history, revision or native owner. A callback's unauthorized changes to its
own source object are not rolled back. Historical synthetic strides outside
Rust's 16–2048 ABI retain their existing non-native signed-coordinate oracle.
[T-236 evidence](evidence/T-236-2026-11-22-pixel-map-preflight.md).

## Pending native edit and history ownership (T-243, 2026-11-22)

`DrawingNativeTiles.has_active_edit()` reports whether Rust currently retains
an unfinished tile transaction. It is read-only and does not alter native FFI
counters, revision, source, or Undo/Redo tokens. `DrawingDocument` uses it in
`set_external_history()` to reject a non-idempotent local/host owner handoff
before a pending edit commits. Idempotent calls stay allowed, and a cancelled
edit frees the pristine history owner to transition. The document fails
closed if an attached store lacks the expected probe. This fence covers
attached native tile transactions, not arbitrary unrelated Atlas commands or
GDScript-only sessions. [T-243 evidence](evidence/T-243-2026-11-22-active-history-handoff.md).

## Structural source publication (T-313, 2026-11-25)

`publish_structural_source_revision(layer, expected_revision, tiles)` accepts
an array of `{tile_x: int, tile_y: int, bytes: PackedByteArray}` descriptors.
A source is either unreferenced by any native tile/history or previously
parked. The entire signed descriptor set is validated before buffer copies:
no duplicate keys, full `stride² * 4` byte spans, no active edit or divergent
revision, at most 8,192 descriptors, and a conservative resident-plus-new
256 MiB ceiling. Publication advances one revision and adds no pixel-history
token; the semantic tree event is the caller's reversible structural record.
A parked replacement discards only the obsolete layer's resident source and
Undo tokens plus branched Redo, preserving other layers. An empty source is
legal and needs no new native tombstone. `rasterize_text` prebuilds its glyph
projection and uses this entrypoint before installing the raster node; a first
conversion configures a provisional store and attaches it only after success.
Signed Godot projection bounds are checked by the caller. Stale stores and
pending edits reject. Native-owned glyphs park/unpark without reimport on
structural replay; a parked raster at a semantic text ID is excluded from the
live Save/Copy projection. Godot continues shaping glyphs and owns the
structural timeline; detached subtree source publication is addressed separately below.
The model-only sub-native stride path is retained. See [T-313 evidence](evidence/T-313-2026-11-25-native-text-source.md).

## Detached subtree source publication (T-314, 2026-11-25)

`publish_subtree_revision(expected_revision, layers, tiles)` adopts new raster
layers together, with `layers: PackedStringArray` and descriptors
`{layer: String, tile_x: int, tile_y: int, bytes: PackedByteArray}`. It admits
1–128 distinct previously unreferenced raster layer IDs, up to 8,192 distinct
(layer, x, y) keys and 256 MiB resident-plus-incoming RGBA8/history bytes.
Before buffer cloning, Rust checks the expected revision, transaction state,
all identities, membership, signed coordinates and exact byte spans. A single
revision publishes the entire batch, preserving unrelated Undo and clearing
branched Redo. It creates no additional pixel-history token. Empty layers
may be listed without creating source tiles or parked IDs at import.

`DrawingDocument.import_subtree` additionally validates canonical storage and
projection coordinates, matching strides and pending detached edit sessions
before preparing detached copies. When the native class is available and the
stride is supported, first use configures a provisional owner; neither it
nor the tree is installed on rejection. A model-only/sub-native-stride path
remains available. Native-owned imported bytes participate in the existing
save/export guards and park/restore/retire paths without first paint. Existing
untracked local import and Atlas Move/Copy command ownership are unchanged;
this is not a two-document Rust transaction or a universal host-history bridge.

## Ownership, byte format and source identity

- `DrawingNativeTiles` is a Godot `RefCounted` holding one Rust-authoritative `TileStore`; production constructs it once per `DrawingDocument` and retains it across gestures, with a checked external-revision rebase. Call `configure(storage_stride, initial_revision)` exactly once (`16 <= stride <= 2048`, `revision >= 0`). **Storage** tiles are not the Hokusai internal 64px tiles or the 128px display tile size; normal planned stride is **256**.
- `TileId = (layer: String, tile_x: i64, tile_y: i64)` uses signed world coordinates, `div_euclid` floor division for tile ID and `rem_euclid` for local pixels. World coordinate absolute value must not exceed `2^60`; overflow fails before any draft changes. Layers are independent namespaces, including identical `(tile_x,tile_y)`.
- **Godot persistence/projection bound (T-158):** Although the Rust stroke
  input ABI accepts anchors through `±2^60`, the Godot consumer's existing
  whole-tile publication/history projection uses an inclusive signed tile
  coordinate bound of `floor(2^52 / storage_stride)` on **each axis**.
  `register_lazy_chunk` now rejects larger coordinates with `COORD_RANGE`
  **before** recording a pending source or changing its display epoch;
  `export_manifest` checks resident and lazy tile keys likewise. Logical
  manifest opening and `.drawing` decoding inherit this registration gate.
  Comparisons are sign-safe even for `INT64_MIN`; valid signed boundary
  coordinates and alpha-zero hidden RGB still roundtrip. This does **not**
  expand the supported Godot display coordinate range or change native
  stroke/history semantics. See [T-158 regression](evidence/T-158-2026-11-16-tile-bounds.md).
- **Signed native replay/publication guard (T-159):** In addition to T-158's
  lazy/manifest boundary, `_publish_native_tile_edit` and
  `_replay_native_tile_delta` now validate both tile axes against the same
  signed `floor(2^52 / storage_stride)` limit **before** source resolution or
  dirty rectangle construction. `_replay_pixel_delta_native` validates both
  historical pixel axes against inclusive `±2^52` **before** tile grouping.
  Every comparison is sign-safe for `INT64_MIN` (where Godot's `abs()` returns
  an overflowing negative value); rejection leaves native history and the
  document revision untouched. These checks do not expand Rust coordinate
  limits, modify tile encoding, or complete T-148's universal ownership gate.
  See [T-159 regression](evidence/T-159-2026-11-16-replay-bounds.md).
- **Native-attached direct publication guard (T-160):** Once a persistent
  `DrawingNativeTiles` store is attached, `_publish_edit` (global pixel maps)
  requires canonical decimal signed coordinates within `±2^52`, and
  `_publish_tile_edit` (tile-local dictionaries) requires canonical signed
  tile IDs within `±floor(2^52 / storage_stride)`. These guards run before
  lazy source resolution or global tile-offset multiplication and reject
  without changing Rust's revision/history token or Godot's dirty tiles.
  Before native attachment the historical direct-session signed-64-bit
  coordinate contract is intentionally left unchanged until T-150 removes
  Legacy; a legacy-only out-of-projection document cannot claim native
  authority or a valid portable manifest. The current guard is not a claim
  that every non-Brush raster producer is universally native-owned.

- **Nonhistorical direct source ownership (T-162):** With an in-sync Rust
  store, `DrawingDocument._publish_edit` and `_publish_tile_edit` publish full
  before/after RGBA8 even when `record_history=false` using
  `DrawingNativeTiles.adopt_untracked_edit`. This accepts the same checked
  tile descriptors and source identities as `adopt_external_edit`, but returns
  `history_token=0`; Rust atomically advances the revision and retains all
  unrelated resident sources while clearing invalidated native Undo/Redo
  tokens. Godot installs its detached display/save tiles only after Rust
  succeeds; no local or Atlas history event is synthesized. New untracked
  content still updates Godot's unsaved-change state and invalidates local
  Redo, while detached historical `_publish_edit` replay explicitly skips
  re-marking content dirty so it can preserve the preexisting history cursor.
  With no attached
  store, historical nonnative publishing remains unchanged. Rejected native
  transactions do not modify either source or revision. A divergent attached
  store is now rejected by T-165 before an external publisher can commit;
  behind-store rebase remains a distinct checked recovery action.

- **Attached native revision publication fence (T-165):** For both
  `_publish_edit` and `_publish_tile_edit`, an already attached native store
  **must** have exactly the expected document revision before source
  resolution. `_install_prepared_edit` rechecks that stamp after every lazy
  callback and before Rust adoption. Native-ahead/behind state returns
  `STALE_REVISION` with no Godot-only source, history or dirty publication;
  there is no implicit fallback to GDScript. A deliberate checked
  `_native_store_for_edit` rebase can recover a behind store on a later
  transaction (invalidating old native source/tokens), but cannot roll back
  a native-ahead store. A genuinely uninitialized native store still follows
  the pre-T-150 historical direct path. No ABI shape or Rust kernel changes.
  See [T-165](evidence/T-165-2026-11-16-attached-revision-fence.md).

- **Save/export authority fence (T-166):** Before `export_manifest()` or
  `mark_published()` can issue/acknowledge a document snapshot, an attached
  native store must have exactly the current document revision and all live,
  Rust-authorized projected tiles must match the original source object and
  complete canonical native RGBA8. This includes hidden RGB in alpha-zero
  pixels; a same-object Godot tile mutation is not authorized by unchanged
  document revision. `STALE_SOURCE` rejects the operation without consuming
  native history or clearing save dirty state. This cold path uses existing
  native tile reads, without resolving previously unreferenced lazy sources.
  The low-level dirty snapshot was subsequently fenced by T-167; arbitrary
  host-owned detached timeline snapshots still require universal native history
  authority. See [T-166 evidence](evidence/T-166-2026-11-16-native-save-fence.md).

- **Checked dirty snapshot (T-167):** `DrawingDocument.snapshot_for_save()`
  now returns `DrawingResult` (success carries the existing `id`, `revision`,
  `stride`, `density`, `tree`, `dirty_rgba8`, `removed_tile_ids` dictionary;
  failure carries `STALE_SOURCE`). Before reading or returning any dirty RGBA8
  bytes it applies the same no-lazy-load native revision, source identity, and
  full-tile byte parity fence as manifest export. No dictionary fallback is
  provided: callers must check `.ok` before consuming `.value`. A successful
  snapshot is detached, and a rejected snapshot changes neither Rust authority
  nor document dirty/history state. This is a checked export seam only, not a
  migration of external Atlas/host-owned history snapshots. See
  [T-167 evidence](evidence/T-167-2026-11-16-checked-dirty-snapshot.md).

- **Public signed anchor guard (T-161):** The legacy-compatible
  `DrawingDocument.begin_edit`, `DrawingRenderer.render` and
  `DrawingRasterImport.import_image` entry points reject anchors outside
  inclusive `±2^60` with one sign-safe `SignedTiles.document_anchor_in_range`
  helper. The renderer checks the supplied 64-bit origin *before* adding the
  signed 32-bit `Rect2i` offset and checks the translated result too;
  `INT64_MAX + 1` must never wrap to an `INT64_MIN` falsely accepted by
  `abs()`. The import and gesture guards run before source mutation or
  creation of a transaction. The historical ±2^60 non-native endpoints
  remain permitted; this is **not** a wider Rust native import bound nor
  approval of any T-095 hardware latency gate. See [T-161 evidence](evidence/T-161-2026-11-16-public-anchors.md).

- **Image import extent preflight (T-164):** `DrawingRasterImport.import_image`
  checks the inclusive last source pixel `(left + width - 1, top + height - 1)`
  against the same signed `±2^60` public document limit **after** bounding the
  first anchor and decoded image dimensions, but **before** copying/decoding
  pixels or opening an edit session. These additions cannot overflow i64
  after the preceding pixel-budget check. Invalid rectangles fail
  `COORD_RANGE` without resolving lazy sources, changing revisions or Rust
  history. Exactly-in-bound positive/negative endpoints remain valid for
  non-native documents; native-attached publication still obeys its stricter
  `±2^52` projection. This is a narrow import preflight, not universal
  native source/history authority. See [T-164](evidence/T-164-2026-11-16-image-extents.md).

- **Read-only clipboard address guard (T-163):** `DrawingClipboard.capture`
  uses the same inclusive signed `±2^60` public-anchor limit as gesture,
  viewport and image import. It validates the caller-provided 64-bit origin
  **before** adding the signed `Rect2i` offset, checks the first and last
  included world pixels, and rejects rectangles crossing the local signed
  32-bit `Vector2i` boundary with `COORD_RANGE`. Rejection happens before
  sparse/lazy chunk resolution and never advances document/native revision,
  imports or invalidates a Rust history token. This is a read-only source
  guard, not an extension of Rust's tile projection ABI or universal T-148
  ownership. See [T-163](evidence/T-163-2026-11-16-clipboard-bounds.md).

- A tile contains exactly `stride * stride * 4` bytes in **straight** `[R,G,B,A]` order, row-major with row stride `stride*4`; data are **not premultiplied**. Alpha-zero pixels can retain RGB, including through masks, Undo, Redo, read and reimport. A full transparent black tile may be imported with an **empty** byte array, but still counts as an **explicitly authorized** source identity. An absent tile is an error, never implied blank. Imported source identities cannot be replaced in place *within one document revision*. An externally changed document revision not covered by an atomic native transaction requires `rebase_external_revision`; this invalidates all prior source authorizations and native history, then source imports must match the new revision. `has_source` plus the Godot document's verified source-object identity prevents redundant tile imports across native gestures without accepting silent source replacement. The buffer length must remain exact.
- `set_layer_editable(layer, editable)` authorizes non-raster layer authority before an edit; changing it to false before native publication rejects the whole commit. Until Godot document integration, callers must interpret this as the combined visible/unlocked state and fail closed on missing authority.
- Memory limits: at most **128** touched storage tiles per open transaction and **128** simultaneously parked raster-layer identities, **256 MiB** counted across resident source, working drafts, masks and retained Undo/Redo tile snapshots, and **64** retained Undo transactions. History uses reversible full-tile before/after snapshots; these are conservative bounds, not byte-delta/COW subrect compression. Dense RGBA8 bytes are chosen for full-canvas paint over per-pixel string dictionaries; the map of tile IDs is sparse. Out-of-budget requests fail before publication. A full 512² (four 256px tiles) source + one edit with Undo history occupies **3,145,728 counted bytes** at the tested point.

## Native stroke to store transaction

The new path uses **the same** `DrawingNativeBrush` object as T-147. In Godot `Object.call` terms:

| Call | Parameters | Result / behavior |
| --- | --- | --- |
| `tiles.configure` | `storage_stride:int, revision:int` | `bool`; once only |
| `tiles.advance_metadata_revision` | `expected_revision:int, discard_redo:bool` | `bool`; only for byte/identity-preserving non-raster edits; advances exactly one revision, retaining Undo, optionally evicting Redo; rejects active/stale/overflow without side effects |
| `tiles.set_layer_editable` | `layer:String, editable:bool` | `bool` |
| `tiles.import_source` | `layer, tile_x:i64, tile_y:i64, revision:int, rgba_bytes:PackedByteArray` | `bool`; empty bytes explicitly authorize blank, nonempty must be exactly `stride²*4` |
| `tiles.begin_edit` | `layer, revision, selection_required:bool` | `{ok,transaction}`; one active edit; opaque positive 64-bit ID |
| `tiles.import_mask` | `transaction,layer,tile_x,tile_y,mask:PackedByteArray` | `bool`; one already-authorized source tile, exactly `stride²` selection bytes, nonzero = allowed |
| `brush.begin_stroke` | `layer,preset_text,width,rgba,revision,local_clip` | `{ok,handle}`; v1 stroke |
| `brush.append_samples` | `handle,revision,PackedFloat32Array([x,y,pressure,delta_s]...)` | `{ok,...}`; one pending batch |
| `brush.required_tiles` | `handle,revision,stride,anchor_x:i64,anchor_y:i64` | `{ok,tiles:[{tile_x:i64,tile_y:i64}]}` for **pending** clipped samples, bounded to 128 IDs; use to bulk-read/authorize missing source/masks without exporting per-pixel changes |
| `brush.apply_tile_batch` | `tiles,handle,revision,transaction,anchor_x:i64,anchor_y:i64,erase:bool` | `{ok,dirty_tiles}`; entirely Rust-local Hokusai pigment and alpha-aware erase, selection, staging and source verification **and** brush-batch acknowledgement on success / full brush rewind on failure |
| `brush.acknowledge_batch` | `handle,revision,accepted:bool` | `bool`; **only for transitional `preview_changes` path**. `apply_tile_batch` consumes its own pending batch and atomically acknowledges or rewinds; a separate ack must fail. |
| `tiles.dirty_tiles` | `transaction` | Array of `{layer,tile_x:i64,tile_y:i64,dirty:Rect2i,base_revision,generation}`; **tile-local** dirty rectangle `[start,end)` |
| `tiles.read_tile` | `layer,tile_x:i64,tile_y:i64,preview:bool` | `{ok,format:"straight_rgba8",stride_bytes,generation,bytes:PackedByteArray}`; detached immutable **copy**, valid independently of later mutation |
| `brush.commit_tiles` | `tiles,handle,revision,transaction` | `{ok,dirty_tiles,revision,history_token}`; the positive token names its native history entry for a changed gesture, and validates matching layer/revision and fully acknowledged stroke, then atomically publishes tiles/history and consumes brush handle; a failed validation leaves draft/handle retryable; a no-op returns `{ok:true,no_change:true,dirty_tiles:0,revision:original}` |
| `tiles.discard_edit` + `brush.abort_stroke` | `transaction` / `handle` | `bool`; discard both halves of a cancelled edit |
| `tiles.adopt_external_edit` | `layer, revision, Array[Dictionary]([{tile_x:i64,tile_y:i64,before:PackedByteArray,after:PackedByteArray},...])` | `{ok,history_token,tiles,revision}` on success; all-or-nothing, 1–128 distinct tiles, validated preimages and full `stride²*4` replacement spans; empty `before` explicitly denotes a blank source, no change and malformed spans reject; no active native stroke; GDScript must preflight before invoking |
| `tiles.adopt_untracked_edit` | Same bounded `layer, revision, tiles` descriptors as `adopt_external_edit` | `{ok, history_token:0, tiles, revision}` on success; atomically stores canonical source and advances revision without adding Undo. Clears obsolete native token stacks; GDScript records no local/host history entry. Malformed, stale, repeated, mismatched and active edits reject before mutating Rust canonical tiles |
| `tiles.undo_edit`, `tiles.redo_edit` | — | `{ok,tiles,revision}`; direct native-only history transactions |
| `tiles.has_history_token` | `history_token:int, expected_revision:int, undo:bool` | `bool`; side-effect-free history-top identity check before document timeline replay |
| `tiles.has_retained_history_token` | `history_token:int` | `bool`; side-effect-free search of both retained native Undo/Redo stacks, regardless of top position. A retained token that is not the next directional event must **not** fall back to detached replay; an evicted/rebased token returns false. |
| `tiles.replay_history_token` | `history_token:int, expected_revision:int, undo:bool` | `{ok,token,tiles,revision}`; checked native replay, rejects wrong token/stale revision with no mutation |
| `tiles.advance_unreferenced_layers_revision` | `expected_revision:int, affected_raster_ids:PackedStringArray, discard_redo:bool` | `bool`; checked one-step structural revision **only** when 1–128 distinct affected raster IDs have no resident/authorized tile or Undo/Redo history. An authorized blank tile or active stroke rejects. Does not remove native pixels/history; rejected edits still require external rebase. |
| `tiles.advance_parked_layers_revision` | `expected_revision:int, affected_raster_ids:PackedStringArray, restore:bool, discard_redo:bool` | `bool`; 1–128 distinct IDs (and at most 128 total parked), quiescent exact revision, all present/not parked on removal or all parked on restoration; requires at least one Rust-owned layer when parking, otherwise use the unreferenced metadata bridge. One-step revision preserves canonical RGBA8, authorizations and native Undo tokens; parked layers deny edit, import and replay while absent, unrelated layers remain paintable. Rejects stale/duplicate/active/overflow atomically. `discard_redo=true` only for new structural edits. |
| `tiles.replace_parked_layers_revision` | `expected_revision:int, layer_ids:PackedStringArray` | `bool`; quiescent, 1–128 nonempty distinct **parked** raster IDs only; one checked `r → r+1` replacement discards only their obsolete tiles/authorization/editability/Undo, clears branched Redo and removes reservations, preserving unrelated native source and Undo. Rejected stale/ahead/active/mixed/unparked IDs leave all state unchanged. Used only when the text source actually changes after Undo; byte-identical structural Redo must unpark instead. |
| `tiles.is_layer_parked` | `layer_id:String` | `bool`; prevents creation of a new layer reusing a parked Rust-owned identity |
| `tiles.rebase_external_revision` | `expected_native_revision:int, new_document_revision:int` | `bool`; when no transaction is active, advances to a strictly higher document revision while invalidating native tile authorizations and Undo/Redo; stale, equal or active requests fail closed |
| `tiles.has_source` | `layer,tile_x,tile_y,revision` | `bool`; indicates that an identity has been authorized for that native revision, **not** that a Godot source object still matches—caller must compare its identity |
| `tiles.list_tiles` | `offset:int,limit:int` | `{ok,tiles:[{layer,tile_x,tile_y,generation}],total,next_offset,revision}`; limit 1..128, `next_offset=-1` means end; persist a stable current-revision snapshot |
| `tiles.stats` | — | `{revision,stride,tiles,parked_layers,bytes_used,ffi_calls,bytes_imported,bytes_exported,pixel_stream_calls,undo,redo}` |

**Per-batch order:** `append_samples → required_tiles → import_source/import_mask (only missing authorized inputs) → apply_tile_batch`; on `apply_tile_batch` error, native brush state and native draft are already rolled back for that batch. Re-append the source samples only after missing input/authority is repaired. `apply_tile_batch` validates **both** brush and edit layer/revision, and builds a detached replacement set; failure cannot partially stage a batch or advance cursor/pigment state. `required_tiles` is discovery, **not implicit permission** to assume a missing tile is empty. `commit_tiles` is the recommended *paired* publication boundary. The older `tiles.commit_edit` and `brush.commit_stroke` are independently callable for direct tests and transitional consumers but must **not** be used as a two-step paired commit in the final producer (one half could otherwise succeed while the other fails).

**T-170 cross-document move preflight (2026-11-16):**
`DrawingNativeTiles.can_retire_layers_revision(expected_revision, layer_ids)`
returns a read-only `bool`, sharing validation with
`retire_layers_revision`: current canonical revision, no active transaction,
1–128 unique nonempty raster IDs, and no parked layer among them. It does
**not** mutate native state, publish tiles, or reserve a source lock.
`DrawingDocument.preflight_unrecorded_subtree_removal(node_id)` additionally
checks editability, document/native revision and full authorized tile-object
identity and RGBA8 parity (including alpha-zero hidden RGB) without lazy
provider calls. `DrawingDocument.transfer_subtree(move=true)` and
`AtlasDrawingTransfer.apply()` run this source preflight **after export but
before destination import**; rejected ordinary source retirement no longer
produces a half-move or consumes either history timeline. A copy does not
retire its source and intentionally skips the gate. The existing target
rollback remains a last-resort compensation if an unexpected later source
operation fails. This does **not** implement a two-phase cross-document Rust
transaction for arbitrary reentrant host callbacks; broader host-owned
history and universal native ownership remain T-148.

**T-171 detached export authority (2026-11-16):**
`DrawingDocument.export_subtree(node_id)` is a cold, read-only publication
boundary shared by direct export, standalone `transfer_subtree` Copy/Move and
Atlas `AtlasDrawingTransfer` preparation. If the document has an attached
native store, it must verify the shared revision and *each authorized source*
in the selected subtree against Rust's complete straight RGBA8, including
transparent hidden RGB and tile-object identity, before invoking any lazy
provider and again after materialization. It also rejects document revision
changes during lazy resolution. The check is scoped to the subtree: unrelated
resident tiles do not prevent an otherwise valid Copy. A rejection returns a
typed `STALE_SOURCE`/`STALE_REVISION` result and no detached snapshot, so a
Copy cannot bypass the Move-only source-retirement preflight from T-170.
The checked export does not write Rust tiles, consume Undo tokens or solve
arbitrarily reentrant distributed host transactions; native-absent exports
remain supported until T-150. See [T-171 evidence](evidence/T-171-2026-11-16-native-export-fence.md).

**T-239 host-history order fence (2026-11-22):** Tokenized Undo/Redo with a current native owner first checks `has_history_token(token, revision, direction)`; if false, it checks `has_retained_history_token(token)`. A retained but non-top token rejects with `HISTORY_ORDER` **before invoking lazy source providers**, and remains guarded after provider callbacks, rather than running `replay_detached_history` and clearing unrelated newer tokens. Missing/evicted tokens (including historical token-free deltas) still use the checked detached snapshot path. This does not give Rust ownership of Atlas's global command timeline; the host still chooses which snapshot to replay.

**Versioning and lifetime:** The document's serialized `revision` is the one published global revision stamp. Native `TileStore.revision` is its transaction-checked mirror. Native Brush/Eraser gestures and eligible external pixel edits (through `_publish_edit`/`_publish_tile_edit`) each commit exactly one Rust transaction from `r` to `r+1` before the Godot document installs detached consumer tiles at `r+1`. For external raster edits, the document first resolves every source and checks tile-object identity; the Rust bridge verifies resident source **bytes** (or explicitly authorized new source), editability, bounds and memory, and either commits all tiles/history or none. `DrawingDelta.native_history_token` identifies a retained Rust entry on the one ordered timeline. Undo/Redo prevalidate the Godot projected source, then use matching live Rust tokens; older evicted/mixed events still have detached tile snapshots as a fallback. **Metadata bridge:** `advance_metadata_revision(expected_revision, discard_redo)` is a checked *single-step* `r → r+1` revision mirror for operations that leave raster source bytes and identities unchanged. It preserves canonical tiles, authorizations and Rust Undo tokens; a *new* metadata edit clears Rust redo to match Godot's branched history, while a metadata Undo/Redo advances the stamp without clearing redo. It rejects stale/overflow revisions or active strokes without side effects. GDScript then detaches a rejected or diverged store (retaining detached document history), rather than claiming synchronized native ownership. **Structural raster guard:** `advance_unreferenced_layers_revision` permits create/remove Undo/Redo and nested subtree delete/restore if all raster child IDs have **never entered** this Rust store; a resident/authorized tile (even blank), tokenized Undo *or* Redo, active edit, stale revision, repeated ID or more than 128 layers rejects atomically. Godot still advances its revision on rejection and later uses a checked external rebase. **Detached subtree import:** `DrawingDocument.import_subtree` now prebuilds detached nodes and remapped tile metadata before publication; copied raster layer IDs that are entirely new to Rust advance through the same bounded, checked `advance_unreferenced_layers_revision` guard. Semantic-only imports use `advance_metadata_revision`. This preserves unrelated native undo tokens and canonical authorized tiles without claiming that the transferred Godot pixels are already resident in Rust; the first stroke on an imported layer still performs explicit source import. Native parked ID collisions reject the import without changing the document. **T-169 import fence:** a rejected/stale/>128-layer native bridge now returns a typed failure **without publishing any Godot nodes, dirty tiles or revision**. It is not permission to commit only on the Godot side or silently discard native history later; direct removal uses the bounded retirement operation below after verifying native source parity. **Recorded native-owned subtree park/restore:** `advance_parked_layers_revision` holds resident bytes and tokens in a checked parked set across local structure Undo/Redo. Before park, Godot checks known imported source identities **and full RGBA8 parity with Rust**; before restore, detached saved tiles are compared with original sources. Only a byte-identical restore rebinds canonical source objects without reimport. Direct reads for save/debug are possible, but new native imports/Brush/history replay for parked layers fail; unrecorded removal intentionally does not park. **Text conversion guard (T-313 supersedes the earlier lazy glyph import):** `rasterize_text` publishes the complete new derived source through `publish_structural_source_revision` before installing its detached raster projection, including atomic replacement of a parked version. Undo/Redo uses verified parking; stale native revisions reject. Godot still shapes glyphs and owns semantic tree history; see the structural source section above. **Detached history replay bootstrap (2026-11-16):** When `DrawingDocument` has no attached `DrawingNativeTiles` or it is behind the document's current revision, history replay no longer publishes a Godot-only tile projection. The document first resolves and revalidates all lazy sources and exact detached RGBA8 snapshots. It then creates a **provisional** ABI-v1 tile store at `base_revision`, imports the 1–128 touched expected-source tiles (including explicit empty/zero source), enables the authorized layer, and sends the same bounded expected/replacement tile batch to Rust `replay_detached_history`. Only a successful Rust revision `base_revision + 1` replaces the attached store and invalidates previous `_native_source_identities`; Godot publishes its prebuilt display/save tiles afterward without further lazy callbacks. Failure to instantiate, import, or replay leaves the document and old store untouched. If Rust is **ahead** of the document, replay fails closed rather than replacing newer native authority. A current store still uses native token replay or checked in-sync detached replay. Newly attached native authority is **partial** until untouched layers are independently authorized on first use; the host still owns detached history snapshots, and no Rust history tokens are invented for them. This cold replay recovery is separate from the Brush hot path and does not transfer UI/history ownership.

**Remaining exceptions:** rejected/over-limit retirement, unbridged raster source producers and external host-history mutations can still advance the document without a native transaction and force a quiescent `rebase_external_revision(native_r, document_r)` that loses old Rust history. Changed text sources at already-parked IDs use T-155's selective bridge; unchanged T-154 history snapshots still use reversible parking. Universal revision ownership and removing the shadow history fallback remain T-148 work.

**Native-attached raster subtree removal fence (T-168, 2026-11-16):**
`remove_subtree()` validates the exact attached Rust revision and every
resident authorized subtree tile's object identity and complete RGBA8 before
any Godot tree mutation. Locally recorded removals first attempt the reversible
park bridge; unrecorded/externally owned removals attempt selective retirement.
If neither succeeds, the checked unreferenced bridge may authorize removal
*only if* Rust has no source or Undo/Redo reference to any removed raster ID.
All three native revision transitions occur before deterministic Godot erasure.
Stale/ahead native revisions, changed hidden RGB, active transactions and
owned-layer refusal return explicit `STALE_REVISION`, `STALE_SOURCE` or
`NATIVE_STRUCTURE` errors without changing either revision, local history,
source identities, dirty pixels or tree. This fixes the former silent
Godot-only deletion/rebase path for **new** removals; other structural
replay and host-owned history paths are still tracked under T-148. Native-
absent historical behavior remains until T-150. See
[T-168 evidence](evidence/T-168-2026-11-16-native-subtree-removal.md).

**Direct unrecorded subtree retirement (2026-11-15):** `retire_layers_revision(expected, layer_ids, discard_redo)` is the irreversible counterpart to recorded `advance_parked_layers_revision`. It validates a bounded 1–128 distinct nonempty-ID batch, the exact document/native revision, absence of an active transaction and absence of parked IDs **before changing anything**. One successful call removes only those IDs' resident RGBA8 tiles, source authorizations, editability entries and Undo/Redo tokens, frees their memory and advances the native revision once. Other raster layers' exact source bytes and live native history survive. The document checks previously imported tile-object identity **and full native RGBA8 parity** before making the call; after success it drops only the retired source identities, deterministically erases the tree and removes obsolete *local* content/tree history references to that subtree, preserving surrounding Undo/Redo order. Host-owned external history is not mutated. This direct path is **not reversible parking**: the old IDs have no reserved tombstone and are reimported as entirely new source if reused. A failed preflight or API call leaves native history untouched; since T-168, native-attached `remove_subtree()` also leaves the Godot tree and revision untouched and reports a failure instead of taking a later rebase. Missing external history replay, unrecognized raster producers and integrated Atlas/Object native-source persistence remain acceptance gaps.

**Snapshots and display:** `read_tile` exports exactly one whole tile's contiguous copied bytes (not an unsafe pointer); `list_tiles` enumerates canonical identities in pages, and `dirty_tiles` gives the subset needed for screen invalidation. The dirty bounds are a conservative union of changed preview coordinates across accepted batches, suitable for display invalidation, not a minimal post-gesture diff bounding box. UI may cache `ImageTexture`s but must verify revision/generation; row alignment and the 128px display tiling are a **T-149 responsibility**. The original direct Save/Open witness enumerates native tiles and checks bulk-export SHA-256 parity. The newer production Canvas and document-persistence witnesses pass a real standalone `.drawing` Save/Open and Undo/Redo using the *document's packed tile projection*; the save orchestrator does not yet serialize Rust's persistent history stack. Atlas/Object integration is not yet proven.

**Measured bridge baseline:** With 99 96px NativeHard pointer samples, the direct Godot→Rust tile path stages a full 512×512 source in 4 tiles using 90.0ms of **native stage scheduling in one measured headless process**, 45 tile-store FFI calls (as counted at the measurement point), and zero `pixel_stream_calls`. This is **not** an editor responsiveness or input-to-photon benchmark; those timings predate the live Canvas cutover. The new software X11 witness measures one 512²/96px Canvas gesture at 536ms Hokusai / 808ms NativeHard, but these single runs are neither calibrated physical latency nor comparable to the earlier multi-process benchmark. See the live consumer evidence for exact transfer counts. See [T-148 evidence](evidence/T-148-2026-11-15-native-store.md) and [T-147 stroke ABI](NATIVE_STROKE_ABI_V1.md).


## Checked native-token replay payload (2026-11-16 checkpoint)

`DrawingNativeTiles.replay_history_token(token, expected_revision, undo, layer_id, tiles)` now requires a bounded 1–128 descriptor array of `{tile_x: int64, tile_y: int64, expected: PackedByteArray, replacement: PackedByteArray}`. Signed tile coordinates use the same native coordinate limits as imports. A missing/duplicate key, incorrect layer/direction, changed expected source or target bytes, malformed tile buffer, or stale canonical Rust pixels **rejects before mutation**. Empty PackedByteArray means an all-zero storage tile; transparent nonzero hidden RGB must match byte-for-byte. The native store compares these spans with the *entire* top Rust history event and its currently resident source in the same FFI call that applies Undo/Redo. Godot prepares the payload after reentrant source validation and cannot publish caller-modified replacement bytes that differ from Rust's canonical history. `has_history_token` is only a cheap probe, not sufficient authority. This is a breaking pre-release extension ABI change, covered by [T-148 history-payload evidence](evidence/T-148-2026-11-16-native-history-payload.md). The older detached snapshot fallback and incomplete universal raster authority remain separate acceptance gaps.

## Checked detached-history replay (2026-11-16 checkpoint)

`DrawingNativeTiles.replay_detached_history(layer_id, expected_revision, tiles)` accepts 1–128 descriptors of `{tile_x: int64, tile_y: int64, expected: PackedByteArray, replacement: PackedByteArray}`; empty packed bytes represent an all-zero tile. Rust checks the active transaction, layer editability, parked status, signed coordinate range, duplicate IDs, source RGBA8 equality (including transparent hidden RGB), exact stride/length, changed bytes, memory budget, and the shared revision **before** installing any replacement. A previously unimported tile is explicitly authorized by its expected image. Successful replay updates native canonical tiles and generations and advances the common revision by one; any unrelated resident tiles remain untouched. It invalidates native Undo/Redo stacks rather than synthesizing an opaque Rust token outside the host history timeline. Failure changes neither canonical source nor revision/history.

**T-328 chronological detached replay:** `replay_ordered_detached_history(layer_id,
expected_revision, token, tiles)` accepts the same bounded descriptors and
applies the same canonical-source, editability, revision and transaction checks.
The local cursor or Atlas command owner must first establish chronology. Rust
rejects a negative token or any token still present on either native stack;
zero denotes an older tokenless event. A successful ordered replay advances
source bytes/generations and revision exactly once, preserves both native
history stacks unchanged, and does not invent a replacement history token.
In particular, undoing a bounded-out older command after unwinding the newer
64 entries leaves those newer entries available for native Redo. The ordinary
`replay_detached_history` recovery method retains its invalidating behavior
when the caller cannot establish chronology. The owner remains responsible for
discarding real branches; ordered replay is not an independent Rust global
command timeline or a substitute for retained snapshots of evicted events.


`DrawingDocument._replay_native_tile_delta` uses this operation only when the previous token is unavailable **and** the attached native store's revision equals the document's. It preflights all lazy providers and immutable snapshot bytes, calls Rust once, then installs only detached display/save projections. A valid live token still uses `replay_history_token`'s stronger exact-native-event parity check. When the native store is absent or stale, existing detached snapshot replay remains a deliberately incomplete fallback until universal native authority is implemented. This operation does not serialize Rust's history stack, make GDScript snapshots disappear, or close T-148. See [detached replay evidence](evidence/T-148-2026-11-16-detached-native-replay.md).

## Atlas global history handoff (2026-11-15 checkpoint)

`DrawingDelta` has two mutually exclusive reversible representations: legacy per-pixel `before`/`after` dictionaries when `tile_stride == 0`, or whole packed RGBA8 `before_tiles`/`after_tiles` with `tile_stride > 0` and a nonzero `native_history_token` for an active Rust transaction. `AtlasDrawingEdit` must take a **detached copy of the entire typed delta** when `AtlasEditHistory.commit_drawing` commits an already-published gesture, including all tile buffers and the opaque token. Copying only `before`/`after` would silently create an empty command for native painting.

Atlas remains the sole chronological command owner for `external_history` documents. `DrawingDocument.replay_delta` verifies the current source bytes of *every* changed tile before either replay; if Rust still recognizes the expected history token at its live top, it advances the same native/document revision and updates the display/save projection. An evicted or explicitly detached native owner uses the exact copied tile snapshots as a fallback and the next native brush reauthorizes those projected bytes on a checked rebase. Callers may mutate the returned commit delta without affecting the Atlas command. These snapshot fallbacks and Godot consumer bytes are **not** a replacement for the still-incomplete universal native-history authority.

A full Atlas campaign-generation save/lazy reload and fresh Brush on a reopened native-authored Drawing detail pass alongside standalone `.drawing` persistence and Atlas global Undo/Redo. This does **not** prove that native history tokens are serialized, nor integrated native-source Object editing. See [T-148 Atlas history evidence](evidence/T-148-2026-11-15-atlas-native-history.md).

## Production persistent native Brush/Eraser bridge (incomplete universal authority)

1. Canvas captures a frozen selection and source revision and creates a Rust stroke; `DrawingEditSession` requests the persistent Rust store from its `DrawingDocument`. The store's revision must match the document, or a **quiescent checked external rebase** discards old source authorizations/history. Untrusted source callbacks are checked again against revision, layer editability and source-object identity. Already imported tiles are reused without bulk retransfer only when the Godot source object still matches the identity recorded on authorization.
2. `append_samples → required_tiles → import_source/mask (if needed) → apply_tile_batch` produces native dirty tile IDs; preview reads detached packed `read_tile(..., true)` bytes. GDScript creates no per-painted-pixel stage/history map in production Brush/Eraser.
3. Mouse-up preflights **all** dirty tile bytes, identities and bounds against the Godot document **before** consuming the Rust brush transaction, then rechecks revision/layer authority and every source identity *after* all potentially reentrant providers. A detached preflight bundle is installed without any further lazy source callback after Rust commit. `commit_tiles` atomically installs canonical Rust tiles/history and yields a history token; `_publish_native_tile_edit` installs byte-identical packed Godot display/save snapshots and appends one tokenized timeline event. The consumer projection must not independently mutate the Rust revision. Cancelling discards drafts but retains the document's canonical Rust store.
4. On ordinary local Undo/Redo, `DrawingDocument` prevalidates bounded, canonical signed tile IDs and full before/after RGBA8 snapshots. Lazy source providers can reenter, so **after all source materialization** the document must recheck the revision, layer editability and identity, every source tile identity and byte string, and the delta snapshots before consuming a Rust token or installing a detached fallback. See [reentrant history replay evidence](evidence/T-148-2026-11-16-native-history-replay.md). A matching live native history token is replayed through Rust, followed by the identical projection update; older mixed events use the detached byte-snapshot fallback and force a checked rebase before the next native gesture. This fallback is **not** the universal native history owner required by final T-148 acceptance.
5. Layer-property, reorder, new empty-layer, text-only, density and semantic-object updates invoke the checked metadata revision bridge *after* their GDScript mutation. The bridge is only invoked for operations that do not change raster source. A reentrant active edit or stale Rust revision makes that call fail closed and detaches the document's native store, so the next gesture must authorize current source afresh; local detached history is still available. Structural deletion/replay of semantic-only subtrees uses the metadata bridge. A subtree containing raster children instead uses the checked `advance_unreferenced_layers_revision` gate: only previously unimported raster IDs can advance without rebasing, even when they contain pending lazy Godot source references. If Rust already owns their bytes/history, the call rejects and a later native gesture must rebase. Source-changing detached replay and previously-native-owned text rasterization are not yet universal native transactions; recorded local native-owned subtree removal/restore uses checked native parking, while eligible direct removals use the separate retirement protocol.
6. An ordinary non-brush raster publication with a current native store preflights source identities, allocates detached display/save tiles and prepares a tile history envelope **before** `adopt_external_edit`. The FFI call accepts at most 128 tile descriptors with full packed before/after buffers; on success its token joins the Brush/Eraser history and document installation performs no fallible provider calls. On any rejection the Godot document has not mutated. With no native store (historical test fixtures) the original GDScript publisher remains; other raster mutation paths can still trigger rebase, so universal authority and Atlas/Object native-source integration remain open.

The mixed-raster 64px 2-tile witness transfers **49,152 external packed RGBA8 bytes** in one accepted call (one resident `before+after` plus one blank `before` and full `after`), separately counted as `external_bytes_received`; zero per-pixel native output is returned. This excludes failed calls and does not establish a latency improvement. The historical pre-T-153 NativeHard 64px-canvas held/committed witness exported 49,152 tile bytes and imported 16,384 bytes over 10 tile-store FFI calls and 11 Rust-stroke calls; `tile_pixel_stream_calls` is zero. Legacy direct stroke statistics may still count `exported_ints` internally, so this number alone is *not* a proof that the engine computes no per-pixel integer values. See [T-148 live evidence](evidence/T-148-2026-11-15-live-cutover.md).


## New text source on a parked native raster ID (T-155, 2026-11-16)

A semantic text edit after Undo of a painted rasterization invalidates that
rasterization's Redo and creates new glyph RGBA8 at the **same** layer ID.
Rather than advancing only Godot and forcing a whole-store rebase,
`rasterize_text` now prebuilds the new source and calls
`replace_parked_layers_revision(revision, [layer_id])` when Rust is current
and the previous glyph source is parked. Rust validates the entire bounded
batch (1–128 distinct parked IDs; exact quiescent revision) before dropping
only their canonical bytes, authorization, editability, obsolete history
and parked tombstones. The one revision step clears Redo, preserves other
layers' Undo/pixels and permits fresh explicit glyph import on first paint.
A mixed parked/unparked batch, native-ahead store or active edit refuses
without publishing any Godot raster; a rejected active edit is retryable.
A current Rust-owned unparked text ID may **not** claim to be unreferenced.
This does not replace T-154 byte-checked Undo/Redo park/unpark or make
GDScript text glyph rasterization a Rust operation. See
[T-155 evidence](evidence/T-155-2026-11-16-reraster.md).

## Historical pixel-map history replay and detached bootstrap (T-156/T-230)

`DrawingDelta` events from pre-native ordinary raster work may carry only
`before/after` pixel dictionaries (`tile_stride == 0`). When the document
has `DrawingNativeTiles` **or the GDExtension class is available to create
one**, `replay_delta` converts those cold history events into bounded
detached whole-tile RGBA8 images, then calls the
**same** `_replay_native_tile_delta` and Rust `replay_detached_history` used
by native snapshots. It never publishes a Godot-only raster revision while an
attached Rust owner remains in sync; malformed/noncanonical signed pixel
IDs, changed caller-owned deltas, stale pixels, native-ahead revisions and
oversized tile sets reject before Rust mutates. The conversion limits
allocated tile spans to 128 and conservatively budgeted 256MiB before any
lazy source resolution; it neither creates per-pixel Brush stage calls nor
invents new Rust Undo tokens outside the document/Atlas chronological owner.

Detached native replay deliberately clears obsolete Rust tokens; an older
pixel-map event remains a host-owned history snapshot. Its later Undo/Redo
repeats the checked native replay, including when the next Hokusai event's
Rust token has been invalidated. T-230 closes the **previously unattached**
replay case: the preflighted native tile path creates a provisional native
store and attaches it only on a successful revision. It does **not** convert
the original per-pixel edit producer or serialize host history commands.
When the native extension is intentionally unavailable the prior direct
pixel replay remains in place until T-150. General source producers, host
history lifetime and final T-148 universal authority still require further
integration. See [T-156 evidence](evidence/T-156-2026-11-16-legacy-pixel-native.md)
and [T-230 evidence](evidence/T-230-2026-11-22-detached-pixel-bootstrap.md).

## Native-owned text/raster history parking (T-154, 2026-11-16)

`DrawingDocument._replay_text_tree` calls the existing bounded native
`advance_parked_layers_revision(expected_revision, [layer_id], restore,
false)` when a previously authorized text-derived raster is hidden by Undo
or restored by Redo. Rust retains exact canonical straight RGBA8, hidden
RGB, source authorization and prior Undo/Redo tokens; an unrelated layer
remains paintable. Before this native revision advances, Godot checks that
its currently displayed raster (park) or detached event raster (restore)
matches every tracked authorized source identity and corresponding full Rust
`read_tile` bytes; no lazy callbacks run after the native mutation. Restoring
rebinds detached Godot object identities only after native acceptance.

An unowned text ID cannot create a parked tombstone: rejection of the park
operation must be followed by successful
`advance_unreferenced_layers_revision` at the same revision, or the edit
fails closed. If an attached Rust store was already *behind* the document
from an earlier unsupported edit, the existing checked rebase boundary is
retained instead of pretending to own new data. A store *ahead* is rejected.
This handles reversible **history playback of previously-owned** rasterized
text, not arbitrary live text rerasterization into a parked ID or complete
native-only history serialization. See [T-154 evidence](evidence/T-154-2026-11-16-text-raster-parking.md).

## Reentrant lazy source materialization (T-157, 2026-11-16)

`DrawingDocument._resolve_chunk` is a **Godot consumer source-hydration**
boundary, not a Rust paint kernel. A pending blob's loader is an external
callback and can reenter document edits, repoint its pending source, or
recursively request the same key. Before callback invocation, Godot freezes
its revision, display-source epoch, layer identity, lazy ref/digest/loader and
known persistence metadata. Once the callback returns, it rejects changed
authority **before** decoding or installing RGBA8. A per-document key guard
rejects recursive same-key requests with `SOURCE_BUSY`; changed revision
returns `STALE_REVISION`, changed layer/pending source returns `STALE_SOURCE`.
An unsuccessful fetch leaves the current pending reference in place for a
corrected retry. Exact byte length, straight-RGBA8 SHA-256 and hidden RGB are
still required. This closes a direct read/display stale-source gap but does
not serialize Rust history or make all non-Brush raster producers native. See
[T-157 evidence](evidence/T-157-2026-11-16-lazy-guard.md).


**T-169 detached raster import fence (2026-11-16):**
`import_subtree` prepares its entire ID mapping, detached tile bytes and
hierarchy before touching the destination. When at least one imported layer
is raster and `DrawingNativeTiles` is already attached, the document first
requires the native revision to equal the current document revision. A
single bounded `advance_unreferenced_layers_revision` call must then accept
all new raster IDs (maximum 128), or the function returns `STALE_REVISION`
or `NATIVE_STRUCTURE` without installing nodes or dirty flags, incrementing
revisions, or altering existing Rust source/history. A successful bridge
advances both revisions exactly once and publishes the prepared Godot tree;
imported RGBA8 becomes native-authorized on first native edit, not eagerly.
Native-absent import retains the historical non-native behavior until T-150.
This is a cold structural boundary, not a replacement for the host-owned
history or T-149 display/persistence migration. See
[T-169 evidence](evidence/T-169-2026-11-16-native-import-fence.md).

**T-172 Atlas transfer Undo preflight (2026-11-16):** The host's
`AtlasDrawingTransfer.revert()` checks destination
`DrawingDocument.preflight_unrecorded_subtree_removal(target_node_id)` before
restoring the source subtree. This reuses T-170's read-only
`DrawingNativeTiles.can_retire_layers_revision` validation (including native
revision, active transaction, parked source and ID limits) and T-168's
canonical full-RGBA8 projection check. Rejected native retirement leaves both
Godot documents, native stores and Atlas Undo cursor unchanged, rather than
mutating source history and trying a second fallible rollback. This does not
create a general cross-document two-phase commit; T-148 remains open.

**T-173 checked public layer metadata boundary (2026-11-16):** The five
`DrawingDocument` operations `create_layer`, `rename_layer`, `set_visibility`,
`set_locked` and `reorder` call `_advance_checked_layer_metadata()` before
changing any Godot tree state. If a store is attached, it must accept
`advance_metadata_revision(revision, true)` first; a stale revision yields
`STALE_REVISION`, an active Rust edit or other native refusal yields
`NATIVE_METADATA`. Rejection preserves nodes, revision, canonical RGBA8,
Undo/Redo and the existing native store attachment. A successful metadata
transition advances both stores once, retains native Undo but invalidates
branched native Redo. No-op commands do not advance. Native-absent metadata
commands remain available until T-150. This is not a universal host-history
protocol; see [T-173 evidence](evidence/T-173-2026-11-16-native-layer-metadata.md).

**T-174 checked public semantic/density boundary (2026-11-16):**
`DrawingDocument.add_object`, `move_object`, `commit_text` and `set_density`
now prepare/validate new semantic values and then call the same
`_advance_checked_layer_metadata()` bridge as T-173 **before** publishing
Godot object dictionaries, text layer creation/edits, local text Undo entries
or density factors. With an attached `DrawingNativeTiles`, it rejects a
native-ahead revision (`STALE_REVISION`) or active transaction
(`NATIVE_METADATA`) without changing document state or disconnecting Rust.
No-op text/density requests bypass the native transition. A successful
semantic change increments the shared revision once and retains existing
native source bytes/Undo tokens; new semantic edits discard branched Redo.
A native-absent document retains the pre-T-150 behavior. Structural-history
replay and semantic-only detached subtree import are **not** made universal
by this checkpoint; see [T-174 evidence](evidence/T-174-2026-11-16-native-semantic-preflight.md).

**T-175 semantic-only detached import fence (2026-11-16):** The no-raster
branch of `DrawingDocument.import_subtree` now uses the same pre-publication
`_advance_checked_layer_metadata()` protocol as T-173/T-174. Previously it
called `_advance_nonraster_revision`, which advanced Godot and detached Rust
when an active transaction or divergent native revision rejected metadata;
standalone Copy could thus half-publish the destination. Prepared semantic
nodes remain detached on `NATIVE_METADATA` or `STALE_REVISION`, with original
Rust tile/history authority intact. A successful import advances one shared
revision, then installs its prepared group/text/object tree as an untracked
change. Historical native-absent imports are unchanged. This does **not** fix
internal structure replay or the host-owned detached history timeline; see
[T-175 evidence](evidence/T-175-2026-11-16-semantic-import-fence.md).

**T-176 checked semantic structural history replay (2026-11-16):**
Local `DrawingDocument._replay_structure()` now prevalidates its target and
acquires the attached Rust `advance_metadata_revision(revision, false)`
**before** changing property fields, ordering, or semantic-only create/remove
trees. A busy native edit rejects as `NATIVE_METADATA`, a divergent native
revision rejects as `STALE_REVISION`, leaving the local Undo/Redo cursor,
revision, nodes and canonical full RGBA8/Undo tokens unchanged. Successful
replay increments Rust and Godot exactly once and keeps native Redo rather
than treating the replay as a new branched edit. The same method retains
`discard_redo=true` for public new metadata writes. Native-absent structural
history continues to work until T-150. Raster-bearing structural replay,
text-to-raster transitions and host-owned detached timeline remain separate
T-148 gates; see [T-176 evidence](evidence/T-176-2026-11-16-semantic-history.md).

**T-177 checked local raster-bearing structural replay (2026-11-16):**
`DrawingDocument._replay_structure()` now takes the attached native
`advance_parked_layers_revision(expected, ids, restore, false)` or
`advance_unreferenced_layers_revision(expected, ids, false)` boundary **before**
changing Godot membership for recorded raster create/subtree delete/restore.
The gate requires an exactly matching quiescent native revision; rejection
returns `STALE_REVISION`, `NATIVE_STRUCTURE`, or `STALE_PIXEL`, preserving
Godot hierarchy/history cursor and Rust tile/Undo/Redo state. Accepted replay
advances exactly one native and document revision, retaining native Redo.
Native-absent history remains supported until T-150. A newly created raster
that already has retained native tokens cannot be undone via the
unreferenced-layer bridge; refusal is preferable to silent source loss.
Host-owned detached history and other unbridged raster mutation paths remain
T-148 work; see [T-177 evidence](evidence/T-177-2026-11-16-raster-history.md).

**T-178 checked local semantic text-history replay (2026-11-16):**
`DrawingDocument._replay_text_tree()` now requests
`advance_metadata_revision(revision, false)` through the same typed checked
bridge as public `commit_text`, **before** replacing semantic TEXT nodes or
changing parent membership on Undo/Redo. A busy native transaction returns
`NATIVE_METADATA`; a divergent attached revision returns `STALE_REVISION`.
Neither failure changes the document history cursor, text content, native
RGBA8 (including hidden RGB), or Rust Undo/Redo tokens. Accepted replay
advances both revisions exactly once and retains native Redo. Native-absent
semantic text history remains usable. TEXT↔RASTER transitions still use the
separate T-154 parking bridge, and host-owned detached history is not newly
made native-authoritative by this change; see
[T-178 evidence](evidence/T-178-2026-11-16-text-history.md).

### Direct tile-patch whole-request preflight (T-235)

`DrawingDocument._publish_tile_edit` validates the **entire** tile-local
patch descriptor set before resolving any lazy source (canonical signed tile
IDs, native projection range, local offsets, exact unsigned RGBA8 values,
and verified session source entries). It freezes the requested changes and
full source map; a provider cannot rewrite later patches or add source entries
without triggering a pre-commit refusal. Canonical RGBA8 source fingerprints are
compared again after all callbacks, since object identity alone cannot detect
in-place edits to previously checked tiles. Valid extra source entries for
unmodified tiles remain allowed. The rejection is before Rust's atomic
external-edit adoption and does not claim to roll back side effects of a
malicious/misbehaving provider itself. See T-235's fail-first evidence. This
is not universal native raster production or detached host history ownership.

### Brush publication source-byte reentrancy (T-238, 2026-11-22)

`DrawingDocument._publish_native_tile_edit` already validates/fixes the
complete output descriptor set (T-234), but later lazy provider callbacks
may still mutate an *earlier* resident `DrawingRasterTile` in place without
changing its reference or the document revision. After all providers return,
the document now compares each live resident tile's full canonical RGBA8
with the `before_bytes` already retained for its reversible delta, prior to
returning a prepared publication. This catches transparent hidden-RGB changes
and needs no second retained full-tile snapshot. An absent source remains an
empty byte snapshot. A rejected `STALE_PIXEL` result never publishes the
requested Brush pixels or consumes Rust history; a provider's own side effects
are not rolled back. See [T-238 evidence](evidence/T-238-2026-11-22-brush-source-reentrancy.md).

**T-240 FFI whole-batch payload preflight (2026-11-22):**
The `DrawingNativeTiles` recorded/untracked `adopt_*`,
`replay_detached_history`, and `replay_history_token` GDExtension methods
first check the existing 128-tile and three-span 256 MiB transfer budget,
then decode **all** descriptors into borrowed/refcounted `PackedByteArray`
handles, rejecting malformed fields, duplicate signed IDs, and buffers other
than empty or precisely `stride² × 4` bytes. Only after the entire array
passes do these entry points copy buffers into Rust `Vec<u8>`; rejected
malformed batches do not account earlier full-tile byte copies. Native
revisions/history are unchanged on rejection. [T-240 evidence](evidence/T-240-2026-11-22-ffi-payload-preflight.md).

### Portable Open source initialization (T-315)

`DrawingFileIO.decode` validates and materializes every referenced source
before calling `_adopt_opened_raster_sources`. This clean-document boundary
configures a provisional `DrawingNativeTiles` at the saved revision and
calls existing same-revision `import_source` for each signed RGBA8 tile. All
imports must succeed before attaching the store and corresponding source
identities. No metadata revision, native token or dirty state is created.
Standalone and portable Object binary readers share this path; a fresh Object
draft has its own store with no previous history. Sparse `open_manifest`
remains lazy. The file's existing 128 MiB expanded raster limit bounds the
new native source copy; actual process memory also includes Godot projection
and codec buffers. See [T-315 evidence](evidence/T-315-2026-11-25-native-file-sources.md).


### Physical sparse source admission (T-316)

`DrawingBundleManifest.decode` opts the document into same-revision source
admission on successful `_resolve_chunk`. Metadata-only Open still allocates
no native store and invokes no raster provider. The existing reentrant
revision/epoch/source checks and canonical digest validation precede
`import_source`; first admission configures a provisional store and attaches
it only on success. A rejected import keeps the pending descriptor, with no
projection, edit, dirty marker or history event. Imports of unstaged IDs are
allowed during a native stroke by the existing ABI. Native ownership now
protects fetched bytes at Save/Copy even before first paint. When structural
Undo restores a pending subtree, a subsequent Redo verifies any newly resolved
source against the original digest and native authority, parks it, and only
then promotes the event's pending descriptor to a detached resident snapshot.
No ABI or sparse format version changes. The 256 MiB native aggregate cap
also applies to read-only sparse admissions; T-317 adds a bounded renderer
release path below. See [T-316 evidence](evidence/T-316-2026-11-25-native-sparse-sources.md).


### Pristine physical source release (T-317)

`release_pristine_source(layer, x, y, revision, expected_rgba8)` is an
additive v1 method. Rust rejects stale revisions, active transactions, parked
layers, nonzero generations, unauthorized/missing or byte-different sources,
and every tile mentioned by retained Undo/Redo. Success erases only that
source's bytes and authorization; no revision or history changes. Only the
physical-document owner can establish that a durable ref and digest exist;
this method alone is not a persistence guarantee.

The document retains the verified provider/ref/digest with weak tile identity.
Quiescent renderer misses above 192 MiB aggregate native bytes (including the
incoming tile) scan up to 256 FIFO candidates toward 128 MiB. Dirty sources,
changed refs, replaced identities and local structural snapshots are excluded.
The Godot projection is removed only after Rust release; its original pending
descriptor is restored for ordinary digest-checked re-admission. A failed
release never hides a corrupted projection. No logical change occurs, and a
frame-local immutable reference may continue displaying the verified bytes.
This is not a hard 192 MiB cap: pinned/nonreloadable sources and the scan cap
may prevent trimming. Non-render reads and active edits do not trim; the
existing 256 MiB cap still rejects over-budget admissions. Godot projection,
decoder, renderer frame cache and other process memory are not included.
See [T-317 evidence](evidence/T-317-2026-11-25-sparse-eviction.md).

### Detached text raster history source (T-318)

`publish_text_history_source_revision(expected_revision, layer, tiles, park)`
is an additive v1 method. Descriptors have the existing subtree fields
`layer`, `tile_x`, `tile_y`, `bytes`; every descriptor must belong to the named
layer and contain a complete RGBA8 tile. Like subtree publication it rejects
stale/active/overflowing revisions, existing native ownership (including
parked IDs and retained history), malformed or duplicate descriptors, more
than 8,192 tiles, and more than 256 MiB of aggregate native data. Parking also
requires at least one tile and space for another parked identity. Unlike new
subtree publication, the atomic `r → r+1` history admission preserves unrelated
native Redo as well as Undo and creates no pixel token. No intermediate live
source is exposed when `park` is true.

The text-tree replay consumer validates storage and signed projection before
reading or packing it. Existing complete native sources use the original
checked park/unpark path. For detached Undo it compares the live glyph tiles
with the structural snapshot before admission; for detached Redo the saved
snapshot is the source. A provisional owner is attached only on success and
restored source identities are rebound to the installed projection. Stale
attached owners fail closed; no automatic rebase/detachment is attempted.
Unsupported synthetic strides retain their prior model-only path. This does
not supply a native semantic-text history or authenticate an intentionally
mutated detached Redo snapshot when the original native source is gone.
See [T-318 evidence](evidence/T-318-2026-11-25-text-history-source.md).

### Detached subtree removal history source (T-319)

`publish_subtree_history_source_revision(expected_revision, layers, tiles, park)`
uses the existing bounded subtree descriptor schema (`layer`, `tile_x`,
`tile_y`, `bytes`) and the same all-ID unreferenced-source/history preflight
as `publish_subtree_revision`. Unlike ordinary new subtree imports it does
not discard native Redo. It advances exactly one revision and creates no
pixel history token. All descriptors are validated before mutation; a late
failure leaves every layer unchanged. `park=true` requires a nonempty tile
batch and enough room for all IDs in the parked-layer set (up to 128 total),
and admits and parks the entire subtree atomically. Empty siblings of a
raster-bearing parked group are reserved consistently with the existing
`advance_parked_layers_revision` lifecycle. Completely empty removals do not
need to allocate an owner or parked IDs.

The local structural replay consumer checks the retained hierarchy and full
signed RGBA8 tile set before admission. Detached Redo compares the live
bytes against the removal snapshot and retains unresolved pending descriptors
without invoking providers. An old event's parked flag alone cannot establish
ownership in a replacement store. Any surviving native source, parked ID or
history token is protected by the Rust unreferenced-ID fence. A provisional
owner is attached only after successful admission; restored identities are
rebound to the installed Godot projection. Subsequent replay of newly adopted
subtrees checks completeness, and previously supported physical sparse
late-source promotion continues to use its digest fence. Logical-only lazy
fixtures and unsupported synthetic strides retain their existing behavior.
Mixed already-owned and unowned subtrees within one owner and general host
history consolidation are not addressed by this additive admission method.
See [T-319 evidence](evidence/T-319-2026-11-25-subtree-history-source.md).

### Mixed retained raster subtree source admission (T-320)

`adopt_mixed_subtree_revision(expected_revision, layers, tiles, restore, discard_redo)`
accepts a complete bounded raster source set for the affected IDs. Each
`layer`, `tile_x`, `tile_y`, `bytes` descriptor adds a required Boolean `owned`.
An owned coordinate must already be authorized with exactly the supplied
RGBA8; an unowned coordinate must have no canonical source or retained native
history image. Every existing native source for the affected IDs must appear,
including explicitly authorized blank tiles. Existing generations are kept.
All descriptors are checked before any native state changes. `restore=false`
parks all affected IDs, requiring that none is already parked; `restore=true`
restores existing parked references and admits missing coordinates together,
rejecting an already-live referenced layer. The operation advances exactly
one revision without creating a pixel token. `discard_redo` is true for new
recorded removal and false for structural replay. Maximum 128 layer IDs,
8192 descriptors and a conservative 256 MiB resident-plus-batch peak apply.
The host checks exact retained hierarchy, live bytes and pending sparse
descriptors, and retains verified late-source promotion. Older mixed events
can acquire missing bytes; already fully adopted events continue to fail
closed on partial ownership loss. Entirely detached recovery remains T-319.
This is not a new host timeline or a replacement for T-148 integration.
See [T-320 evidence](evidence/T-320-2026-11-25-mixed-subtree-source.md).


### Empty raster creation history and branch reclamation (T-321)

`advance_empty_created_layer_revision(expected_revision, layer, source_count, restore)`
advances exactly one revision and preserves both native history stacks. The
host first verifies a structurally empty creation snapshot and, on Undo,
matching empty live metadata, no pending/known source or unpublished edit,
and all retained source identity/byte parity. Rust independently checks
current revision, quiescence, absence of applied history for this layer,
complete authorized/resident source count and zero **all-channel** RGBA8.
Referenced blank layers are parked on Undo and unparked on Redo; never-owned
IDs use the unreferenced bridge. Paint Redo is unavailable while parked.
No new native pixel token is created. Detached empty layers need no source
publication until detached paint replay.

`discard_empty_creation_history(expected_revision, layer, source_count)` is
reserved for the local command owner's abandoned creation branch. The layer
must be absent from the host tree and parked, and its complete native source
must remain blank with no applied history. It releases the layer's canonical
sources, authorization, reservation, editability and layer-specific Redo
entries at the unchanged content revision. An active edit on another layer
is unaffected. Rejected reclamation does not change canonical data; the host
must not erase its source identities unless the native call succeeds. This
is not general history eviction or an external host timeline protocol.
See [T-321 evidence](evidence/T-321-2026-11-25-raster-creation-history.md).


### T-322: command-owner history reclamation

`forget_history_token(expected_revision, layer, token, applied)` releases one
exact history event from the native Undo stack (`applied=true`) or Redo stack
(`applied=false`). Tokens are globally allocated by the process and must match
both the named layer and stack at the exact native content revision. A stale
revision, wrong stack/layer, nonpositive or unknown token returns false and
retains every event. No source bytes, authorization, parking, generation,
revision or active edit are modified. This is not a general history mutation
API: the command owner invokes it only for an irreversibly discarded event.

Local redo truncation releases its content tokens (including selection-only
branches); Atlas's reserved timeline releases Drawing command tokens across
all affected documents on redo truncation and both applied/undone events on
explicit reset. Already detached/cleared tokens are harmless no-ops. Reset and
branching use stack-tail order in the ordinary case. A stale attached native
store deliberately remains untouched; reclamation does not silently rebase it.
Parked structural sources and their structural snapshots retain the separate
lifecycle rules documented above. See [T-322 evidence](evidence/T-322-2026-11-26-history-reclamation.md).

### T-323: abandoned parked text sources

`discard_parked_source(expected_revision, layer, source_count)` is a checked
lifetime operation, not a content mutation. It requires an existing parked
layer, current revision, matching complete resident/authorized source count,
no active edit on that layer and no retained native history referencing it.
It drops its tiles, authorization, parking and editability without changing
revision, unrelated sources or an unrelated active edit. Rejection leaves
all canonical data intact.

The local command owner uses this only after permanently discarding an undone
text-to-raster conversion and releasing its abandoned raster tokens. It must
verify the retained raster snapshot, including any blank authorized sources,
against the native bytes, and ensure the live layer is semantic text or absent.
Only after successful reclamation may it remove matching projection identities.
Corrupt/stale snapshots can leave unused sources resident; do not rebase or
trust them to force reclamation. This is not general eviction of applied
removed-layer snapshots or an external structural-history protocol.

### T-324: permanent ancestor retirement of applied orphaned removals

`retire_orphaned_layers_revision(expected_revision, live_layer_ids, parked_sources)`
is a distinct irreversible operation for an abandoned *applied* structural
removal, when its ancestor is permanently deleted. Each parked descriptor is
`{"layer": String, "count": int}` giving the complete authorized/resident
tile count (including blank authorizations). The combined list must contain
1–128 distinct nonempty IDs with at least one parked source. Rust requires
current revision, no active edit, live versus parked lifecycle, and exact
parked source cardinality. No partial retirement occurs on failure. On
success, retire both sets' canonical tiles, authorizations, park/editability
entries and associated native history, invalidate native Redo and advance the
revision once. Unrelated applied history and canonical RGBA8 remain unchanged.
Ordinary `retire_layers_revision` still rejects parked IDs.

The local command owner must prove affected snapshots are unreachable after
ancestor deletion, their nodes are absent, their hierarchy and complete
materialized sources match the native projection, and pending sparse sources
are not resolved. It prepares surviving applied commands before native
publication, drops the old redo tail (including abandoned structural source
cleanup), and then installs the surviving history. This is not permission to
evict reachable history or rewrite an external host timeline. See
[T-324 evidence](evidence/T-324-2026-11-26-orphaned-subtree-reclamation.md).


### T-325: external structural command replay and Redo ownership

Atlas Move/Copy uses the existing `publish_subtree_history_source_revision`
with `park=false`, `retire_layers_revision` with `discard_redo=false`, and
metadata revision with `discard_redo=false`. Drawing's opt-in host replay
policy requires external ownership, a quiescent document (including pending
script sessions) and a matching native revision. Unrelated native Redo must
survive structural replay; only the host's actual branch/reset abandons its
command tokens (T-322). Direct local structural edits retain the ordinary
branching policy. Retirement still drops tokens for the named layer(s);
affected transfer replay uses detached source snapshots. No ABI addition or
cross-document transaction guarantee. See [T-325 evidence](evidence/T-325-2026-11-26-transfer-redo-ownership.md).


### T-326: transferred-layer native history between visits

`release_transfer_layers_revision(expected_revision, layer_ids)` validates
current revision, quiescence, 1–128 distinct nonempty IDs and no parked IDs,
then releases their resident raster tiles, authorizations and editability,
advancing one revision without removing native Undo/Redo tokens.
`transfer_history_source_keys(layer_id)` returns retained token coordinates
as canonical signed `x,y` strings (up to 8192 plus one overflow sentinel).
`publish_transfer_subtree_revision(expected_revision, layer_ids, tiles)`
accepts the usual complete `{layer, tile_x, tile_y, bytes}` descriptors,
including explicit zero RGBA8 for absent snapshot coordinates referenced by
retained tokens. It permits history-referenced absent IDs, but rejects live
or parked sources, missing required history coordinates, malformed or
repeated descriptors, stale/busy owners and admission over the native
memory/descriptor limits. Publication neither consumes nor creates a raster
history token. The ordinary subtree APIs retain their stricter unreferenced
ID rules. Native history probes and replay refuse absent canonical sources.

Drawing's existing opt-in host structural policy now uses these operations
instead of irreversible native retirement and unreferenced history-source
publication for reversible transfers. The host supplies the detached source
snapshot at its chronological boundary and owns command reclamation (T-322).
Normal creation/import may not reuse a history-reserved ID. Repeated moves
back into a previously visited owner are supported; no live source is parked
solely to retain a transferred token. Cross-document coordination and source
snapshots are still host-owned. See [T-326 evidence](evidence/T-326-2026-11-26-transfer-source-history.md).


### T-327: checked host structural transfer publication

No new Rust ABI method. The host captures source and destination revisions
before lazy export (and checks destination source epoch afterward). Before
publishing the opposite document, it checks the outgoing materialized
hierarchy, complete tile set, exact RGBA8, native authority and revision
headroom without calling providers. A changed or unresolved source refuses
the transfer; reconstruct the command after resolving it. Copy's first
import optionally captures its remapped detached tree before native
publication, and Move uses its one logical snapshot with the expected root
parent adjusted per document. Ordered restoration inserts into the original
sibling position as part of the single checked import revision, rather than
a subsequent metadata revision. Copy Undo may remove a protected imported
root only via the host path with exact retained-source and editable-parent
checks; ordinary removal rules are unchanged. All T-326 token lifetime and
admission bounds still apply. This is synchronous host coordination, not a
single transaction spanning independent native stores; the defensive
compensation branch remains for unexpected divergence. See
[T-327 evidence](evidence/T-327-2026-11-26-transfer-publication-boundary.md).

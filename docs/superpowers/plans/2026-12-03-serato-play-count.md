# Serato play-count import implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Count qualifying Mixar plays for every track when Performance History is enabled, regardless of source or tags. An untagged track starts at 0 and reaches 1 after its first qualifying play. A track imported with `TXXX SERATO_PLAYCOUNT=12` starts at 12 and reaches 13; Refresh Metadata leaves it at 13.

**Architecture:** Store the optional Serato count as a one-time baseline on the SQLite track row (zero when absent). For every track, calculate the total as its baseline plus qualifying plays in Mixar’s retained XSPF history. Use the existing Performance History recorder as the sole authority for qualifying a play. `history_sessions` indexes the XSPF documents. Deriving the Mixar portion from committed entries gives session edits, retries, and deletions the same behavior they already have in History.

**Scope:** Rust codec/library/host, SQLite schema, and Flutter’s existing track details surface. No new history import, tag writer, table column in the UI, or reset control. For comparison, [Mixxx](https://manual.mixxx.org/2.0/en/chapters/library) and [Serato](https://support.serato.com/hc/en-us/articles/223364427-Library-Display) distinguish current-session played state from cumulative play count; Mixar should keep its existing played-track dimming behavior.

**Spec:** [Mixar #737](https://github.com/geovannimp/mixar/issues/737). The design file linked from the issue is not required.

**Tech Stack:** Rust (codec, library-db/sea-orm, library, host-flutter/FRB), Flutter + Riverpod.

## Global Constraints

- Never write tags. The write contract remains Serato tags only; the play count is not a Serato frame.
- Do not edit generated FRB code by hand (`apps/gui-flutter/lib/src/rust/`). Regenerate with `moon run gui-flutter:generate`.
- Flutter widgets never call raw FRB wire APIs; go through `LibraryTransport` and Riverpod.
- Keep the library DB additive: add a migration, never rewrite an existing one.
- Keep all play-count work off the audio callback and off library list queries.
- Use the existing Performance History settings (`history_enabled`, `history_min_play_seconds`, `history_min_deck_volume`); do not add a second play detector or hard-coded thresholds.
- Run `cargo fmt` on Rust changes and the relevant tests before committing.

## Review Focus

1. A metadata refresh or re-import rewrites the baseline and the count jumps.
2. The same history entry is counted twice (by track id and again by file URI), or a legacy entry is counted against the wrong track.
3. A play below the configured duration or effective-volume threshold, or with History disabled, still increments.
4. Deleting a session leaves its plays in the total, or a missing/parse-broken session reads as a misleading 0.
5. A large history makes the track drawer slow or blocks the UI, or a slow earlier request overwrites a newer result.

---

### Task 1: Read the Serato tag and persist the imported baseline

**Files:**
- Modify: `crates/codec/src/tags.rs` (add field, read TXXX frame, inline tests)
- Create: `crates/library-db/src/migrations/serato_play_count_baseline.rs`
- Modify: `crates/library-db/src/entity/tracks.rs`, `crates/library-db/src/migrations/mod.rs`, `crates/library-db/src/migrations/canonical_track_facts.rs`
- Modify: `crates/library-core/src/types.rs`, `crates/library/src/collections.rs`, `crates/library/src/store.rs`, `crates/library/src/tags.rs`, `crates/library/src/model.rs`
- Test: `crates/library/src/tests.rs` (library-level import/refresh test)

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces:
  - `codec::FileTags { pub serato_play_count: Option<i64>, .. }`
  - `library_db::entity::tracks::Model { pub serato_play_count_baseline: i64, .. }`, column default `0`.
  - `TrackMetadata` carries the imported baseline to the store (add the field there or an equivalent typed parameter — name it `serato_play_count_baseline`).

- [ ] **Step 1: Write the failing codec test**

In `crates/codec/src/tags.rs` tests, write an ID3v2 fixture with a user-text frame described `SERATO_PLAYCOUNT` valued `12`. Assert `read_file_tags(...).unwrap().serato_play_count == Some(12)`. Add cases: `"0"` → `Some(0)`, `"-5"`/`"abc"`/`"12.5"`/`""`/overflow → `None`, and a file without the frame → `None`.

- [ ] **Step 2: Run the codec test to verify it fails**

Run: `cargo test -p codec serato_play_count`
Expected: FAIL — field does not exist / no such value.

- [ ] **Step 3: Implement the tag read**

Add `serato_play_count: Option<i64>` to `FileTags`. Read the exact `SERATO_PLAYCOUNT` ID3v2 user-text description via the same concrete-frame path the energy reader uses (`Id3v2Tag` frames from the parsed tag). Parse trimmed ASCII decimal digits into `i64`; return `None` for empty, negative, malformed, or out-of-range input. Do not touch the Serato GEOB payload/adoption logic and do not extend `tag_write.rs`.

- [ ] **Step 4: Run the codec test to verify it passes**

Run: `cargo test -p codec serato_play_count`
Expected: PASS.

- [ ] **Step 5: Write the failing migration tests**

In the `library-db` migration tests, assert a fresh DB and an upgraded DB both expose `tracks.serato_play_count_baseline` with value `0` for a pre-existing row.

- [ ] **Step 6: Run the migration test to verify it fails**

Run: `cargo test -p library-db serato_play_count`
Expected: FAIL — column does not exist.

- [ ] **Step 7: Add the column and migration**

Add `serato_play_count_baseline: i64` to the `tracks` entity and a migration that adds `INTEGER NOT NULL DEFAULT 0`. Register it in `migrations/mod.rs` in schema order, following the existing additive migration pattern.

- [ ] **Step 8: Run the migration test to verify it passes**

Run: `cargo test -p library-db serato_play_count`
Expected: PASS.

- [ ] **Step 9: Write the failing import/refresh test**

In `crates/library/src/tests.rs`, import a file whose tag has `SERATO_PLAYCOUNT=12` through the normal file-backed import path. Assert the stored row’s baseline is `12`. Change the tag to `99`, run metadata refresh (or re-import the same path), and assert the baseline is still `12`. Import a second untagged file and assert `0`.

- [ ] **Step 10: Run the library test to verify it fails**

Run: `cargo test -p library serato_play_count`
Expected: FAIL — baseline not populated.

- [ ] **Step 11: Carry the value through import**

Map `FileTags.serato_play_count.unwrap_or(0)` onto `TrackMetadata.serato_play_count_baseline` when `crates/library/src/tags.rs` builds metadata from the file's tags. In `crates/library/src/store.rs`, `upsert_file_track_tx` writes `metadata.serato_play_count_baseline` into the inserted row inside the same transaction; `metadata_update_columns` omits the column, so an update/upsert conflict, metadata edit, analysis, refresh, duplicate import or rescan leaves it unchanged. Adapter imports (`WritableLibrary::import_track` in `crates/library/src/collections.rs`) do not receive ordinary tags from the adapter, so when the import creates a new row they read the file with `codec::read_file_tags` best-effort and seed the same field (0 when the file is missing, unreadable or untagged), never failing the import and never touching an existing row.

- [ ] **Step 12: Run the library tests and format**

Run: `cargo test -p codec -p library-db -p library` and `cargo fmt --all --check`
Expected: PASS (format check clean).

- [ ] **Step 13: Commit**

```bash
git add crates/codec/src/tags.rs crates/library-db crates/library-core/src/types.rs crates/library/src/tests.rs crates/library/src/collections.rs crates/library/src/store.rs crates/library/src/tags.rs crates/library/src/model.rs crates/library-db/src/migrations/canonical_track_facts.rs
git commit -m "feat(library): store Serato play-count baseline on import"
```

---

### Task 2: Derive the total from retained history plays

**Files:**
- Modify: `crates/library/src/history/store.rs`, `crates/library/src/history/mod.rs`
- Test: `crates/library/src/history/` (recorder/store tests)

**Interfaces:**
- Consumes: `serato_play_count_baseline` from Task 1; the recorder’s committed entries (`HistoryEntry { track_id, location, .. }`).
- Produces:
  - `pub struct PlayCountSnapshot { pub track_id: String, pub baseline: i64, pub track_path: Option<String>, pub session_paths: Vec<PathBuf> }`
  - `LibraryManager::play_count_snapshot(&self, id: &TrackId) -> Result<PlayCountSnapshot>`
  - `pub fn resolve_play_count(snapshot: &PlayCountSnapshot) -> Result<i64>`

  `play_count_snapshot` reads the row and the indexed session paths under the library lock. `resolve_play_count` performs file I/O with no lock held.

- [ ] **Step 1: Write the failing derivation tests**

Using the normal recorder path, with a nondefault `min_play_seconds` and `min_deck_volume`:
- untagged track: count 0 before the threshold, 1 after one qualifying play;
- tagged track with baseline 12: 12 before, 13 after;
- a play under the configured duration, and one under the configured effective volume, change neither;
- an end-time update, reopen, or second metadata refresh does not change either;
- two distinct qualifying plays on one track yield 2 (and 14 for the tagged track);
- an unrelated track stays unchanged;
- with History disabled, a play adds nothing, and re-enabling allows later plays without removing committed ones;
- changing the settings afterwards does not requalify or drop saved entries;
- deleting the only session returns the totals to 0 and 12;
- a saved entry with no track id matches only its canonical `file://` URI, and an entry with a different track id never matches that URI.

Each assertion calls `play_count_snapshot` then `resolve_play_count`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cargo test -p library play_count`
Expected: FAIL — functions do not exist.

- [ ] **Step 3: Implement the snapshot and derivation**

`play_count_snapshot` returns the track’s baseline, canonical path, and the `xspf_path` list from `history_sessions`; it does not read session files. `resolve_play_count` parses each document with the existing XSPF reader and counts committed entries by `track_id`, falling back to the exact canonical file URI only when the entry has no track id. Saturation at `i64::MAX`. A session path that is absent at lookup contributes nothing — this includes a session deleted while the request is in flight, whose index row may already be gone. A file that exists but cannot be read or parsed is an error surfaced as an unavailable count.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `cargo test -p library play_count` then `cargo test -p library`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add crates/library/src/history
git commit -m "feat(library): count qualifying plays from retained history"
```

---

### Task 3: Show the count in Flutter and verify the full flow

**Files:**
- Modify: `crates/host-flutter/src/api/library.rs`
- Create: `apps/gui-flutter/lib/providers/library/play_count_provider.dart`
- Modify: `apps/gui-flutter/lib/widgets/library/track_edit_drawer.dart`
- Regenerate: `apps/gui-flutter/lib/src/rust/` via `moon run gui-flutter:generate`
- Test: `crates/host-flutter/tests/library_transport_parity.rs`, `apps/gui-flutter/test/track_edit_drawer_test.dart`, `apps/gui-flutter/test/support/fake_library_transport.dart`

**Interfaces:**
- Consumes: `LibraryManager::play_count_snapshot` + `history::resolve_play_count` from Task 2.
- Produces: `LibraryTransport::track_play_count(track_id: String) -> Result<i64, String>`.

- [ ] **Step 1: Write the failing host and widget tests**

In `library_transport_parity.rs`, assert `track_play_count` returns the derived total for an imported track and an error for an unknown id. In `track_edit_drawer_test.dart`, assert the drawer shows a read-only `Play count` with the transport value, shows 0 only on a successful zero, and refreshes when the history refresh tick bumps; a stale slow response for another track must not overwrite the current value.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cargo test -p host_flutter track_play_count` and, from `apps/gui-flutter`, `mise exec -- flutter test test/track_edit_drawer_test.dart`.
Expected: FAIL — function/widget missing.

- [ ] **Step 3: Implement the host API**

In `crates/host-flutter/src/api/library.rs`, take the library lock only for `play_count_snapshot`, drop it, then call `resolve_play_count`, mapping errors to `String`. Regenerate bindings with `moon run gui-flutter:generate`.

- [ ] **Step 4: Implement the Flutter query and drawer row**

Add a track-scoped Riverpod `FutureProvider.family` that watches `historyRefreshTickProvider` and calls `track_play_count`. Render a read-only `Play count` row in the existing details presentation of `track_edit_drawer.dart`, using the existing loading/error presentation and Mixar theme tokens. Do not add a list column and do not scan history outside the open drawer.

- [ ] **Step 5: Run the tests and the analyzers**

Run: `cargo fmt --all --check`, `cargo test -p codec -p library-db -p library -p host_flutter`, then from `apps/gui-flutter`: `mise exec -- flutter analyze` and `mise exec -- flutter test test/track_edit_drawer_test.dart`.
Expected: PASS.

- [ ] **Step 6: Manual check in the desktop app**

Set a nondefault Performance History threshold. Verify an under-threshold play adds nothing, then **12 → 13 → 13** for a tagged track and **0 → 1 → 1** for an untagged track through import, qualifying play, and metadata refresh. Disable History and verify another play adds nothing; delete the recorded session and verify **12** and **0**. Open the drawer with a populated history and confirm it stays responsive.

- [ ] **Step 7: Commit**

```bash
git add crates/host-flutter apps/gui-flutter
git commit -m "feat(gui): show track play count in the details drawer"
```

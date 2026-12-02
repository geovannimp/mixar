# library-adapters

Third-party DJ library adapters for [Mixar](https://github.com/geovannimp/mixar).

Each adapter implements [`library_core::Library`] (read-only browse) and
[`library_core::Migratable`] (copy into the user's library) so an external DJ
application's library can be previewed and imported into Mixar's one canonical
`library::LibraryManager`. Exporters implement [`library_core::Exportable`] and
write the manager's collections out to a foreign layout. Adapters depend on
`library-core` only; `library` never depends on this crate.

Implemented adapters:

- `mixxx` — read a Mixxx `mixxxdb.sqlite` and import its tracks, playlists,
  crates, and watched directories.
- `cdj` — export the user's library into the Pioneer CDJ/XDJ USB layout
  (DeviceSQL `export.pdb` plus ANLZ analysis files).
- `rekordbox` — read a Rekordbox 6/7 `master.db` (SQLCipher) and import its
  tracks, playlists, hot cues, and saved loops.

## Architecture

```text
Settings → Integrations  [ Import from Mixxx library… ]
        │  (LibraryTransport FRB calls — the only allowed I/O path)
        ▼
host-flutter::api::library
   ├─ mixxx_default_database_path()                   -> Option<String>
   ├─ mixxx_import_preview(db_path)                   -> MixxxImportPreview
   └─ LibraryTransport::import_mixxx_library(db_path) -> MixxxImportReport
        │
        ├─ library_adapters::mixxx::MixxxLibrary::open(path)   (read-only SQLite)
        │     implements library_core::Library + Migratable
        └─ borrows the same Arc<Mutex<LibraryManager>> the transport already owns
              └─ migrates into the user's one canonical library

Settings → Integrations  [ Import from Rekordbox library… ]
        │  (LibraryTransport FRB calls)
        ▼
host-flutter::api::library
   ├─ rekordbox_default_database_path()                   -> Option<String>
   ├─ rekordbox_import_preview(db_path)                    -> RekordboxImportPreview
   └─ LibraryTransport::import_rekordbox_library(db_path)  -> RekordboxImportReport
        │
        ├─ library_adapters::rekordbox::RekordboxLibrary::open(path)
        │     copies the database + `-wal`, unlocks the copy, reads it
        │     read-only, implements library_core::Library + Migratable
        └─ borrows the same Arc<Mutex<LibraryManager>> the transport already owns

Collection ⋮ menu  [ Export to CDJ USB… ]
        │  (LibraryTransport FRB calls)
        ▼
host-flutter::api::library
   └─ LibraryTransport::export_cdj_usb(destination, playlists, folders, refresh)
        │
        ├─ library_adapters::CdjExporter (implements library_core::Exportable)
        │     reads through library::LockedExportSource, which locks the
        │     manager per call so browsing stays responsive
        └─ writes Contents/, PIONEER/rekordbox/export.pdb, PIONEER/USBANLZ/…
```

Both directions go through traits: migration targets `&mut dyn WritableLibrary`,
export reads `&dyn ExportSource`, so format parsing never reaches into the
manager's schema.

## Mixxx adapter

Supporting traits and types live in `library-core`: `WritableLibrary::import_track`
(upsert a file track from explicit metadata; the path need not exist on disk —
such tracks are listed and selectable but not playable until the file returns)
returns `ImportedTrack { source, created }`, and `Migratable::migrate` copies
into a target using `MigrateOptions` / `MigrateReport`.

### Database detection

`MixxxLibrary::open(path)` opens read-only
(`SQLITE_OPEN_READ_ONLY | SQLITE_OPEN_NO_MUTEX`, `PRAGMA query_only = 1`) and
never writes to the Mixxx database.

`mixxx_default_database_path()` returns the first existing `mixxxdb.sqlite`
among the platform settings directories:

- Linux: `~/.mixxx`, Flatpak `~/.var/app/org.mixxx.Mixxx/.mixxx`, Snap
  `~/snap/mixxx/{current,common}/.mixxx`, `$XDG_DATA_HOME/mixxx`,
  `~/.local/share/mixxx`
- macOS: `~/Library/Application Support/Mixxx`
- Windows: `%LOCALAPPDATA%\Mixxx`

`MIXXX_DATABASE` (a file) and `MIXXX_SETTINGS_PATH` / `MIXXX_SETTINGS_DIR`
(a directory) override the search.

### Schema handling

`PRAGMA table_info(library)` is read once; the `location` column type decides
the join:

- modern (revision ≥ 3): `library.location` is an integer FK →
  `track_locations.id`;
- legacy: `library.location` is the text path → join `track_locations.location`.

A database that is not a Mixxx library (or lacks `location`) returns
`LibraryError::Unsupported`. Optional metadata columns are detected and only
selected when present (`NULL AS <name>` otherwise), so older databases still
import — `METADATA_COLUMNS` is the single list both the `SELECT` and the row
reader derive from.

### Collection mapping

| Mixxx | Mixar | Id |
| --- | --- | --- |
| `directories.directory` (existing dirs only) | `Folder { scan_folder_tree: true }` | `mixxx:folder:<path>` |
| `Playlists` where `hidden = 0` | `Playlist { sortable: true }` | `mixxx:playlist:<id>` |
| `crates` | `Playlist { sortable: false }` | `mixxx:crate:<id>` |

Hidden playlists (`hidden = 1` AutoDJ queue, `hidden = 2` history) are skipped.
Ids are namespaced `mixxx:*` so they cannot collide with native collection ids.

### Track metadata

Path comes from `track_locations.location`. Mapping:

| Mixar `TrackMetadata` | Mixxx source |
| --- | --- |
| `title`, `artist`, `album`, `genre` | direct |
| `bpm` | `library.bpm`; `<= 0` (or non-finite) → `None` |
| `key` | `library.key` normalized (see below) |
| `duration_ms` | `round(library.duration * 1000)`; non-finite → `None`, clamped to `i32::MAX` |
| `sample_rate`, `channels`, `bitrate_kbps` | direct (clamped to target width) |
| `replaygain_track_gain_db` | `20 * log10(library.replaygain)`; `1.0` (unset) or non-finite → `None` |
| `comment` | `library.comment` |
| `color_rgb`, `color_label` | `library.color` (see below) |
| `rating` | `library.rating`; values outside 1–5 → `None` |
| `year` | leading number of `library.year` |
| `track_number`, `disc_number` | leading number of `library.tracknumber` / `library.discnumber` |

Colour: `library.color` is a 24-bit RGB integer, so the exact value is
`color_rgb` and survives verbatim — a custom hue, black (`0x000000`) and white
(`0xFFFFFF`) included. `color_label` is set only when the RGB equals one of the
eight Mixar display swatches defined by `library_core::ColorLabel`. For
example, `0xFE0000` keeps its original RGB without receiving the red label.
Missing values and values other than 24-bit integers yield neither field.
Imports preserve an existing destination colour. For tracks with adopted
Serato metadata or edits made in Mixar, the existing colour state is
preserved even when both fields are unset.

Key normalization is best-effort: `library_core::camelot_to_musical` first
(`8A` → `Am`), otherwise the trimmed text is kept; Open Key notation passes
through. Mixxx stores the key in the user's configured notation.

### Migration

1. Import every loaded track once (`import_track`), remembering its target id;
   absent files are still imported and counted in `tracks_missing_files`.
2. Optionally register watched directories as `Folder` collections; missing
   directories are failures.
3. **Catch-all:** ensure an unsortable playlist named `Mixxx` exists and add
   every imported track to it (set membership upserts, so re-imports merge new
   tracks). Because tracks are only reachable through a collection, this
   guarantees nothing is orphaned. It is created even when folders, playlists,
   or crates are excluded, and is not counted in `playlists_imported` /
   `crates_imported` (those report source lists).
4. For each visible playlist (sortable) / crate (unsortable): skip when
   `skip_existing_lists` and a collection with the same trimmed name and
   `sortable` already exists, else create it and add members in order. Blank
   names never dedupe, so unnamed lists all import.
5. Per-item errors go to `errors` / `failed` (basename-only via
   `library_core::path_label`); the run never aborts mid-way.

### Library core reads

`name()` is `"mixxx"`; `get_track` parses `mixxx:track:<library_id>`;
`list_collection_tracks` resolves playlists by `PlaylistTracks` order, crates by
`crate_tracks`, and folders by path prefix; `list_collection_entries` returns
synthesized rows (dropping members whose track was deleted from the Mixxx
library), or `WrongCollectionType` for folders.

## Rekordbox adapter

`RekordboxLibrary::open(path)` reads a Rekordbox 6/7 desktop library. The
database is SQLCipher-encrypted, so the adapter:

1. copies `master.db` and its `-wal` (never the shared-memory `-shm`, which is
   scratch state shared with the running process) into a private `0700`
   directory under the system temp directory — Rekordbox may be running, and a
   WAL database with a hot log cannot be read in place reliably;
2. opens the copy `SQLITE_OPEN_READ_ONLY | SQLITE_OPEN_NO_MUTEX`, applies
   `PRAGMA key = '<passphrase>'` (the SQL string form; `x'…'` skips the KDF and
   fails), and reads `sqlite_master` once to prove the key works;
3. deletes the copy when `RekordboxLibrary` is dropped.

The original file and its siblings are only ever read; the copy is the only
file opened with a key.

### Passphrase

`rekordbox::DATABASE_KEY` is the passphrase every Rekordbox install uses. It is
a constant because the blob it derives from ships inside AlphaTheta's binary:
pyrekordbox recovers it by base85-decoding the blob, XOR-ing with
`657f48f84c437cc1`, and zlib-inflating; the published result is that constant.
`REKORDBOX_DATABASE_KEY` overrides it, and
`RekordboxLibrary::open_keyed(path, passphrase)` takes a replacement directly.
A wrong key surfaces as `LibraryError::Backend` naming the override — never a
panic. A plaintext (already decrypted) database still opens and is read without
a key.

### SQLCipher build

`rusqlite` is declared workspace-wide with
`bundled-sqlcipher-vendored-openssl` (`crates/Cargo.toml`). Cargo unifies
features, so **every** crate in the workspace builds SQLCipher, including the
canonical `library` store and the Mixxx adapter. A SQLCipher build reads
plaintext databases unchanged (verified by `cargo test -p library`), so nothing
else had to change. The vendored OpenSSL keeps the build self-contained:
Windows and macOS build hosts have no usable system OpenSSL, and the MSVC build
needs Perl + NASM (release.yml installs them). Android cross-builds OpenSSL too;
cargokit provides the NDK paths, at the cost of a longer first Android build.

### Database detection

`rekordbox_default_database_path()` reads `masterDbDirectory` out of
`<app data>/Pioneer/rekordbox6/rekordbox3.settings` (a flat `<VALUE>` list) and
joins `master.db`; then it falls back to the conventional directory
(`~/Library/Pioneer/rekordbox` on macOS, `%APPDATA%\Pioneer\rekordbox` on
Windows). `REKORDBOX_DATABASE` (a file) and `REKORDBOX_SETTINGS_DIR` (a
directory) override the search.

### Schema mapping

| Rekordbox | Mixar |
| --- | --- |
| `djmdContent.FolderPath` + `FileNameL` | track path (`\` normalized to `/`) |
| `Title`, `BPM`, `Length`, `SampleRate`, `BitRate`, `ISRC`, `Commnt` | direct (`BPM`, `Length`, `BitRate` normalized, see below) |
| `ArtistID` / `AlbumID` / `GenreID` / `KeyID` / `ColorID` | joins to `djmdArtist` / `djmdAlbum` / `djmdGenre` / `djmdKey.ScaleName` / `djmdColor.Commnt` (the palette name; `ColorCode` is NULL in real libraries) |
| `Rating`, `ReleaseYear`, `DiscNo`, `TrackNo` | direct; `0` means unset |
| `djmdPlaylist` (`Attribute` 0 / 4) | sortable `Playlist` (`parent` folders flatten into a ` / ` name prefix) |
| `djmdSongPlaylist` (`TrackNo` order) | playlist membership |
| `djmdCue` `Kind > 0` | hot cue whose slot is `Kind - 1` (`Kind` is the hot-cue number, `0` is a memory cue) |
| `djmdCue` `Kind = 0` with an out point | saved loop (sequential slot) |

Normalizations: a `BPM` above 1000 is assumed to be scaled by 100 (real
libraries store `12800` for 128 BPM), a `BitRate` above 10 000 is assumed to be
bps, and a `Rating` above 5 is read on the 0–255 scale. Cue colours are
Rekordbox's eight-colour palette for values 1–8; anything else (`255` for "no
colour" in a real Rekordbox 7 library, `-1` for none) maps to no colour rather
than a guessed hue.

Dropped, deliberately: memory cues that are not loops (the canonical model
stores hot cues and loops only), label and composer (no `TrackMetadata` field),
My Tag, history, and beat grids / waveforms (those live in ANLZ analysis files,
not the database — see the `cdj` module for the reader).

### Verifying against a real library

The fixture suite builds synthetic SQLCipher databases, which proves the SQL and
the mapping but not that the shipped passphrase decrypts what Rekordbox writes.
For that there is an opt-in smoke test that reads a real database in place and
prints the preview, the import report and the re-import report:

```bash
REKORDBOX_FIXTURE="$HOME/Library/Pioneer/rekordbox/master.db" \
  cargo test -p library-adapters --features rekordbox \
  --test rekordbox_live -- --ignored --nocapture
```

It asserts what must hold for any library — no failed items, the catch-all
holding every track, an idempotent second run, and the source file untouched
(length, mtime and head/tail bytes) — and is `#[ignore]`d, so CI skips it.
Copy `master.db` together with `master.db-wal` when Rekordbox is running, or
recent edits are missing.

### Migration

Same shape as Mixxx: every track once via `import_track`, then cues through
`WritableLibrary::import_hot_cue` / `import_loop` (upserts per slot, so a
re-import refreshes rather than duplicates), then the unsortable **Rekordbox**
catch-all, then the playlists. `MigrateOptions::include_cues` (default on) gates
the cue pass; `include_playlists` gates the lists.

## CDJ USB export

`library_adapters::CdjExporter` implements `library_core::Exportable`: it reads
the user's library through `library_core::ExportSource` and writes the layout
Rekordbox puts on a USB drive, so CDJ/XDJ players browse and play the library
without Rekordbox.

```text
<destination>/
  Contents/<Artist>/<Album>/<file>                 audio (folder collections mirror their tree)
  PIONEER/rekordbox/export.pdb                     DeviceSQL database: tracks + playlists
  PIONEER/rekordbox/mixar-export.json              state: everything Mixar has put on the drive
  PIONEER/USBANLZ/P###/########/ANLZ0000.DAT       beat grid, preview waveforms, cue lists
  PIONEER/USBANLZ/P###/########/ANLZ0000.EXT       detail waveforms, extended cue lists
```

The database is the legacy DeviceSQL format every CDJ/XDJ generation reads. The
analysis directory is derived from the on-drive audio path with the algorithm
the hardware itself uses, so a track's analysis files must sit at exactly that
hash path (`CdjExporter::analysis_dir`) — otherwise the player ignores them and
re-analyzes the track on load.

### Merging into an existing drive

The UI exports one collection at a time, while the device database has to
describe everything on the drive, so a run merges rather than replaces. What
earlier runs wrote is recorded in `PIONEER/rekordbox/mixar-export.json` (players
ignore the file): every track with its library id and on-drive path, every
playlist with the collection it came from, and every cover with its artwork id.

- A track that already has a path keeps it, even when the run reaches it through
  a different collection, so re-exporting never duplicates files under a ` (2)`
  name. Paths of tracks that are *not* in the current selection stay reserved,
  so a newly added track cannot land on one.
- Playlists are keyed by source collection: re-exporting a collection replaces
  its playlist in place, and the drive keeps the playlists of collections that
  are not part of the run.
- Artwork ids continue after the highest id on the drive, so a new cover never
  takes an id another track still references.
- The state file stores the length and fingerprint of the `export.pdb` it
  describes. If the database on the drive is not that file — rekordbox or
  another tool rewrote it — the state is discarded with a warning and the drive
  is rebuilt from the current selection. A missing or unreadable state file is
  treated the same way, and a database with no state beside it (rekordbox built
  the drive, or the state file was deleted) is replaced with a warning in the
  report.
- `ExportReport` counts describe the run, not the drive: a playlist-only run
  reports the tracks it wrote while the drive keeps the rest.

User guide: [Export to a CDJ USB drive](https://mixar.top/docs/users/library/export-to-cdj-usb);
internals: [CDJ USB export](https://mixar.top/docs/developers/library/cdj-usb-export).

| Module | Role |
| --- | --- |
| `cdj/mod.rs` | `CdjExporter`: the `Exportable` run loop, file copying, cover thumbnails, report |
| `cdj/plan.rs` | selection → tracks, placements and playlists |
| `cdj/manifest.rs` | `mixar-export.json`: what the drive already holds, so runs merge |
| `cdj/layout.rs` | FAT32-safe, de-duplicated on-drive paths |
| `cdj/pdb.rs` | `export.pdb` writer (pages, tables, rows) |
| `cdj/anlz.rs` | `ANLZ0000.DAT` / `.EXT` writers |
| `cdj/waveform.rs` | Mixar waveform tiers → Pioneer waveform encodings |
| `cdj/device_sql.rs`, `cdj/keys.rs`, `cdj/path_hash.rs` | DeviceSQL strings, key table, path hash |

### Selection and placement

- `ExportOptions::playlists` lists the playlists to write, in the caller's
  order; each becomes a node in the device playlist tree with its entries in
  play order.
- `ExportOptions::folders` lists folder collections; each is mirrored as a real
  directory tree under `Contents/<folder name>/…` **and** gets a playlist of the
  same name, because the player's playlist browser cannot see the file tree.
- A track reachable through a selected folder keeps its mirrored path;
  everything else is placed as `Contents/<artist>/<album>/<file name>`. Names
  are sanitized and de-duplicated case-insensitively, so every track is copied
  once and playlist entries point at the single copy.
- A track the drive already holds keeps the path recorded for it, and paths of
  tracks outside the selection are reserved first, so a new placement can never
  take over an existing file.
- `ExportOptions::refresh_files` re-copies audio and rewrites analysis files
  even when files of the same size (audio) or the files themselves (analysis)
  are already on the drive. By default they are reused, which makes re-exports
  cheap; reuse for audio is a name + size check, not a content hash.

### Analysis

The exporter never runs DSP itself: `library::LibraryManager` implements
`ExportSource::export_data`, handing over the beat grid, cue points and two
waveform tiers. The detail tier the players want is sampled at 150 entries per
second, which is finer than what the library stores for its own displays, so an
export decodes each exported track once to build it. Tracks with no analysis
data are still registered in the database and reported as a warning; the player
analyzes them on first load.

### Fidelity

Written: title, artist, album, genre, BPM, key, rating, comment, year,
track/disc number, colour label, duration, bitrate, sample rate, bit depth,
file type, date added, playlists, beat grid, preview and detail waveforms, hot
cues, memory cues and saved loops (with labels and colors), and one cover
thumbnail per distinct artwork (`PIONEER/Artwork/<id>/a1.jpg`, scaled to the
80 px Rekordbox writes; tracks reference it by artwork id, so an album's cover
is stored once). A colour label resolves through the database's fixed eight-row
`colors` table (pink … purple).

Dropped or approximated:

- the higher-resolution `_m` cover variant newer Rekordbox releases write beside the primary
  thumbnail (the device database's single path is the 80 px one);
- the OneLibrary format (`exportLibrary.db`) and the `.2EX` 3-band waveform
  files newer players prefer; those units still read the legacy format, they
  just draw lower-resolution waveforms;
- device settings files (`MYSETTING.DAT`, …), which belong to the player;
- history playlists, My Tags, stems and sampler banks;
- beat grids are written from Mixar's grid (constant tempo or analyzed beats)
  with a numerical tempo per beat; non-quantized loop lengths are written as
  loop points without a numerator/denominator;
- extended cue entries use Rekordbox's entry size (88 bytes plus the comment)
  so the layout stays byte-compatible, but the undocumented bytes it fills
  there (a 20-byte gap plus a 20-byte tail, meaning unknown to every public
  source) are written zeroed;
- long paths are truncated per component (100 characters) and de-duplicated,
  which can differ from the source file names.

### Provenance

The formats are undocumented; the byte layouts here come from public
reverse-engineering work, credited in the module docs:

- Deep Symmetry's *DJ Link Ecosystem Analysis* (PDB and ANLZ references) and the
  Kaitai Struct specs in `crate-digger`;
- the *fourfour* `pioneer-usb-writer` reverse-engineering notes (CDJ-3000
  firmware 3.19): path-hash algorithm, `PPTH` null terminator, `PQTZ` header
  size, Columns/History table requirements;
- the GPL-3.0 `sustain-pioneer` crate (XDJ-XZ), which this GPL-3.0 project's
  writer is modelled on for page allocation and the fixed tables;
- `rekordcrate` (MPL-2.0), used as a dev-dependency to verify what we write and
  as a model for the format's structure.

Verification is by re-parsing our own output with `rekordcrate` plus
byte-level unit tests. Physical hardware validation (CDJ/XDJ) has **not** been
performed for this implementation.

## Host + UI wiring

`host-flutter` exposes the Mixxx entry points above on the Rust worker thread
(FRB `Future`-based, so the Flutter isolate is not blocked), regenerated with
`moon run gui-flutter:generate`. The Mixxx database is fully read before the
manager lock is taken; only the write phase runs under it.

The Flutter UI (`apps/gui-flutter/lib/widgets/settings/mixxx_import_panel.dart`)
adds an "Import from Mixxx library…" action to Settings → Integrations: it
auto-detects the database (button disabled until one is found), previews counts,
confirms, imports, invalidates the library providers, and reports the result — a
destructive toast when any item failed. Widgets never call raw host
invoke/listen; all I/O goes through `LibraryTransport`.

The export side is
`LibraryTransport::export_cdj_usb(destination, playlists, folders, refresh)`: the
destination is a mounted drive or any folder, the collection ids come from the
collection the user acted on, and the returned report carries tracks
exported/reused, playlists, folders, bytes copied, warnings and errors. It reads
through `library::LockedExportSource`, which locks the manager per call, so
browsing stays responsive while a long export runs. The entry point is the
collection's three-dot menu
(`apps/gui-flutter/lib/widgets/library/collection_actions_menu.dart`, alongside
"Analyze tracks…"), which opens
`apps/gui-flutter/lib/widgets/library/export_cdj_usb_dialog.dart`: the destination
comes from the platform's own directory picker, the dialog carries the **Override
files already on the drive** checkbox (`refresh_files`), and it summarises the
report in a toast (warning or error toast when it carries any).

## Testing

- `crates/library-adapters/tests/mixxx_import.rs` — a synthetic `mixxxdb.sqlite`
  (Camelot key, missing file, playlist, crate, watched dir, hidden AutoDJ
  playlist) exercising the reader, key normalization, migration (incl. the
  missing file and the catch-all), idempotent re-imports, unnamed-list dedupe,
  and the legacy text-`location` schema.
- `crates/library-adapters/tests/cdj_export.rs` — exports a small library (two
  WAVs, one carrying an embedded cover, a folder collection, a playlist, a beat
  grid, a hot cue and a saved loop) into a temp "drive" and reads the database
  and analysis files back with `rekordcrate`, asserting the cover thumbnail's
  size and its artwork row, plus file-reuse, missing-file, empty-selection and a
  40-track case whose tables span several pages.
- `crates/codec` / `crates/library` — thumbnail scaling (aspect, no upscaling,
  alpha over white, unsupported formats skipped) and the UI/export edge sizes.
- `crates/library/tests` — `import_track` inserts a non-existent-file track.
- `crates/host-flutter/tests/mixxx_import.rs` — end-to-end import through
  `LibraryTransport`; `crates/host-flutter/tests/cdj_export.rs` does the same for
  an export.
- `apps/gui-flutter/test/mixxx_import_panel_test.dart` — panel states and summary
  formatting; `apps/gui-flutter/test/export_cdj_usb_dialog_test.dart` covers the
  export dialog (native picker seam, per-kind request, Override checkbox, toasts)
  and the summary line.

CI gates: `cargo fmt`, `clippy -D warnings`, `flutter analyze`, `flutter test`.

## Mixxx adapter — known lossiness (deferred)

- Not imported: `composer`, `grouping`; cue points, saved loops, beat grids,
  and `beats`/`keys` blobs.
- Hidden playlists (AutoDJ queue, history) are skipped.
- Key normalization is best-effort; Open Key notation passes through as text.
- Missing files import as unavailable tracks (path recorded).
- Watched directories that no longer exist are skipped.
- Re-imports are idempotent at the list level; tracks upsert by path and folder
  collections dedupe by path; the catch-all merges new tracks.
- The migration writes per-item without an enclosing transaction, and runs its
  write phase under the transport's manager lock — a batched/transactional
  import API on `library-core` is a follow-up.

[`library_core::Library`]: ../library-core/src/traits.rs
[`library_core::Migratable`]: ../library-core/src/traits.rs
[`library_core::Exportable`]: ../library-core/src/export.rs
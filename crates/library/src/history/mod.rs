mod export;
mod recorder;
pub mod store;
pub mod xspf;

pub use export::{export_document, render_document, HistoryExportFormat};
pub use recorder::{DeckPlaySnapshot, HistoryRecorder, HistoryRestorePrompt, HistorySettings};
pub use store::{
    history_dir_for_db, load_session_preview, resolve_play_count, HistorySessionRow,
    PlayCountSnapshot, SessionPreview, SessionPreviewTrack,
};
pub use xspf::{HistoryDocument, HistoryEntry};

use library_core::{LibraryError, Result, TrackId};
use std::path::{Path, PathBuf};

use crate::LibraryManager;

impl LibraryManager {
    /// History recorder settings.
    pub fn set_history_settings(&mut self, settings: HistorySettings) {
        self.history.set_settings(settings);
    }

    pub fn history_settings(&self) -> &HistorySettings {
        self.history.settings()
    }

    pub fn history_restore_prompt(&self) -> Option<HistoryRestorePrompt> {
        self.history.restore_prompt().cloned()
    }

    pub fn history_tick(&mut self) -> Result<()> {
        self.history.tick(&self.db)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_on_crossfader(&mut self, crossfader: f32) -> Result<()> {
        self.history.on_crossfader(&self.db, crossfader)?;
        self.emit_history_session_updated_if_dirty()
    }

    /// Install the mixer's resolved crossfader tables in the history gate.
    pub fn history_set_crossfader_curve(&mut self, curve: audio_core::ResolvedCrossfaderCurve) {
        self.history.set_crossfader_curve(curve);
    }

    pub fn history_on_deck_updated(
        &mut self,
        deck_id: usize,
        snapshot: DeckPlaySnapshot,
    ) -> Result<()> {
        self.history.on_deck_updated(&self.db, deck_id, snapshot)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_restore_session(&mut self, session_id: &str) -> Result<()> {
        self.history.restore_session(&self.db, session_id)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_decline_restore(&mut self) -> Result<()> {
        self.history.decline_restore(&self.db)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_new_session(&mut self) -> Result<()> {
        self.history.new_session(&self.db)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_resume_session(&mut self) -> Result<()> {
        self.history.resume_session(&self.db)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn history_can_resume(&self) -> bool {
        self.history.can_resume_session(&self.db)
    }

    pub fn list_history_sessions(&self) -> Result<Vec<HistorySessionRow>> {
        self.history.list_sessions(&self.db)
    }

    pub fn history_session_entries(&self, session_id: &str) -> Result<Vec<HistoryEntry>> {
        self.history.session_entries(&self.db, session_id)
    }

    /// The XSPF path for a history session, read under the library lock and
    /// parsed by the caller after dropping it.
    pub fn history_session_path(&self, session_id: &str) -> Result<Option<PathBuf>> {
        Ok(store::get_session(&self.db, session_id)?.map(|row| PathBuf::from(row.xspf_path)))
    }

    pub fn rename_history_session(&mut self, session_id: &str, title: &str) -> Result<()> {
        self.history.rename_session(&self.db, session_id, title)?;
        self.emit_history_session_updated_if_dirty()
    }

    pub fn delete_history_session(&mut self, session_id: &str) -> Result<()> {
        self.history.delete_session(&self.db, session_id)?;
        self.emit_history_session_updated_if_dirty()
    }

    fn emit_history_session_updated_if_dirty(&mut self) -> Result<()> {
        if !self.history.take_session_updated() {
            return Ok(());
        }
        let session_id = self.history.active_session_id().map(|id| id.to_string());
        match self.publish_evt(bus_api::Event::HistorySessionUpdated(
            bus_api::HistorySessionUpdated { session_id },
        )) {
            Ok(()) => Ok(()),
            Err(err) => {
                self.history.mark_session_updated();
                Err(err)
            }
        }
    }

    pub fn history_dir(&self) -> &Path {
        self.history.history_dir()
    }

    /// The track's imported baseline and the session files holding its plays.
    ///
    /// Reads the track row and the session index under the library lock; the
    /// session files themselves are read later by [`store::resolve_play_count`].
    pub fn play_count_snapshot(&self, id: &TrackId) -> Result<PlayCountSnapshot> {
        let source = self
            .store()
            .get_track(id)?
            .ok_or_else(|| LibraryError::NotFound(id.as_str().to_string()))?;
        Ok(PlayCountSnapshot {
            track_id: id.as_str().to_string(),
            baseline: source.metadata().serato_play_count_baseline,
            track_path: source
                .file()
                .map(|file| file.path().to_string_lossy().into_owned()),
            session_paths: store::list_sessions(&self.db)?
                .into_iter()
                .map(|row| PathBuf::from(row.xspf_path))
                .collect(),
        })
    }

    /// Renders a session as CSV, M3U8 or plain text without writing it.
    ///
    /// Used by platforms whose save dialog hands back a `content://` URI
    /// (Android), where only the platform can write the bytes.
    pub fn render_history_session(
        &self,
        session_id: &str,
        format: HistoryExportFormat,
    ) -> Result<String> {
        let doc = self.load_history_document(session_id)?;
        Ok(render_document(&doc, format))
    }

    /// Renders a session and writes it to `dest`, creating missing parents.
    pub fn export_history_session(
        &self,
        session_id: &str,
        format: HistoryExportFormat,
        dest: &Path,
    ) -> Result<()> {
        export_document(&self.load_history_document(session_id)?, format, dest)
    }

    fn load_history_document(&self, session_id: &str) -> Result<HistoryDocument> {
        let row = crate::history::store::get_session(&self.db, session_id)?.ok_or_else(|| {
            LibraryError::Backend {
                backend: "history",
                message: "session not found".into(),
            }
        })?;
        crate::history::store::load_document(Path::new(&row.xspf_path))
    }
}

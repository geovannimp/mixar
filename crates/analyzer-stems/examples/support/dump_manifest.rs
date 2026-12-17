use serde::{Deserialize, Serialize};

pub const DUMP_MANIFEST_FILE: &str = "manifest.json";
pub const DUMP_MIX_FILE: &str = "mix.f32";
pub const DUMP_RATE_FILE: &str = "rate";
pub const DUMP_SCHEMA: u32 = 1;

/// File name for one interleaved f32 stem in a dump directory.
pub fn dump_stem_file(index: usize) -> String {
    format!("stem{index}.f32")
}

#[derive(Debug, Deserialize, Serialize)]
pub struct DumpManifest {
    pub schema: u32,
    pub git_sha: Option<String>,
    pub source_audio: String,
    pub source_sha256: String,
    pub seconds: f64,
    pub model: Option<String>,
    pub model_sha256: Option<String>,
    pub ep: Option<String>,
    pub overlap_percent: Option<u8>,
    pub sample_rate: u32,
    pub frames: usize,
    pub rate_file: String,
    pub mix_sha256: String,
    pub stems_sha256: [String; 4],
}

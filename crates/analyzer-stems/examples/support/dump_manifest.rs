use serde::{Deserialize, Serialize};

pub const DUMP_MANIFEST_FILE: &str = "manifest.json";
pub const DUMP_SCHEMA: u32 = 1;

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

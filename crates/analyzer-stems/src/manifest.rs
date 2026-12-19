//! Mixar-owned model manifest, download, and path safety.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, LazyLock, Mutex, MutexGuard, Weak};

use anyhow::{anyhow, Context, Result};
use reqwest::blocking::Client;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

/// Default HTDemucs ONNX model id (Mixxx GSoC export — same I/O as stemgen 0.5).
///
/// See <https://mixxx.org/news/2025-10-27-gsoc2025-demucs-to-onnx-dhunstack/>.
pub const DEFAULT_MODEL: &str = "htdemucs_mixxx_v1";

/// SCNet int8 ONNX (spectrogram I/O, 11 s segments, 75% overlap).
///
/// Export by audiojs of the official MIT SCNet checkpoint, 12.9 MB.
pub const SCNET_MODEL: &str = "scnet_int8_v1";

/// StemgenRT streaming ONNX: causal, 128-sample hops, 13 recurrent states.
///
/// This is a live-only model: it is not part of the offline stem-generation
/// model selection. It runs on the CPU at roughly 0.9× real time on a Ryzen 7
/// 5700X.
pub const STEMGEN_MODEL: &str = "stemgenrt_v1";

/// Built-in separation models selectable from Settings → Library.
pub const STEM_MODELS: [&str; 2] = [DEFAULT_MODEL, SCNET_MODEL];

/// On-disk artifact descriptor in a Mixar model manifest.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Artifact {
    pub file: String,
    pub sha256: String,
    pub size_bytes: u64,
    pub url: String,
    #[serde(default)]
    pub format: String,
}

/// Mixar model manifest (JSON-serializable).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ModelManifest {
    pub name: String,
    pub sample_rate: u32,
    #[serde(default)]
    pub artifacts: Vec<Artifact>,
}

/// Resolved model with local artifact path.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ModelHandle {
    pub manifest: ModelManifest,
    pub local_path: PathBuf,
}

impl ModelManifest {
    /// Primary weight artifact (first entry).
    pub fn resolve_primary_artifact(&self) -> Result<&Artifact> {
        self.artifacts
            .first()
            .ok_or_else(|| anyhow!("model manifest has no artifacts"))
    }
}

/// Built-in manifest for known model ids (no network fetch).
pub fn builtin_manifest(model_name: &str) -> Result<ModelManifest> {
    match model_name {
        "htdemucs_mixxx_v1" => Ok(ModelManifest {
            name: "htdemucs_mixxx_v1".into(),
            sample_rate: 44_100,
            artifacts: vec![Artifact {
                file: "htdemucs.onnx".into(),
                // mixxxdj/demucs release v4.0.1-19-gd182d42-onnxmodel
                sha256: "db37d1314ac1e1051e7978d25ef45b3f1d3f43c837678752f592c0f2deca752d".into(),
                size_bytes: 304_413_278,
                url: "https://github.com/mixxxdj/demucs/releases/download/v4.0.1-19-gd182d42-onnxmodel/htdemucs.onnx"
                    .into(),
                format: "onnx".into(),
            }],
        }),
        "scnet_int8_v1" => Ok(ModelManifest {
            name: "scnet_int8_v1".into(),
            sample_rate: 44_100,
            artifacts: vec![Artifact {
                file: "scnet.int8.onnx".into(),
                sha256: "98228931494151762a1c4ab1ec7899a894b1f81fd4a509921a9d2f9bacc50845".into(),
                size_bytes: 12_900_277,
                url: "https://huggingface.co/audiojs/scnet/resolve/main/scnet.int8.onnx"
                    .into(),
                format: "onnx-int8".into(),
            }],
        }),
        "stemgenrt_v1" => Ok(ModelManifest {
            name: "stemgenrt_v1".into(),
            sample_rate: 44_100,
            artifacts: vec![Artifact {
                file: "stemgenrt.onnx".into(),
                sha256: "0a49388dd2a47986ab9a161c8764c22853b4d601c188ac052eb530f076d513c7".into(),
                size_bytes: 31_946_241,
                // Immutable GitHub media URL pinned to the release commit. The
                // model is MIT-licensed; see the StemgenRT-5.8 repository.
                url: "https://media.githubusercontent.com/media/sweetspotsoundsystem/stemgen-rt/96b1cae1c3908e3966ba3b4940f60ecdd32f8bfa/model/model.onnx"
                    .into(),
                format: "onnx-streaming".into(),
            }],
        }),
        other => Err(anyhow!("unknown built-in stem model '{other}'")),
    }
}

/// Resolve a built-in model **only if its artifact is already on disk**.
///
/// Never downloads: callers use this for optional preloading.
pub fn cached_model(models_root: &Path, model_name: &str) -> Result<Option<ModelHandle>> {
    let manifest = builtin_manifest(model_name)?;
    let artifact = manifest.resolve_primary_artifact()?;
    let local_path = artifact_path(models_root, &manifest, &artifact.file, &artifact.sha256)?;
    Ok(local_path.is_file().then_some(ModelHandle {
        manifest,
        local_path,
    }))
}

/// Download / verify model weights into `models_root`.
pub fn ensure_model(models_root: &Path, model_name: &str) -> Result<()> {
    let handle = resolve_model(models_root, model_name, None)?;
    if !handle.local_path.is_file() {
        return Err(anyhow!(
            "model artifact missing at {}",
            handle.local_path.display()
        ));
    }
    Ok(())
}

/// Resolve (download if needed) a model into `models_root`.
pub fn resolve_model(
    models_root: &Path,
    model_name: &str,
    manifest_url_override: Option<&str>,
) -> Result<ModelHandle> {
    let manifest = match manifest_url_override {
        Some(url) => fetch_manifest(url)?,
        None => builtin_manifest(model_name)?,
    };
    ensure_from_manifest(models_root, &manifest)
}

/// Place / reuse the primary artifact under `models_root` from an already-fetched manifest.
pub fn ensure_from_manifest(models_root: &Path, manifest: &ModelManifest) -> Result<ModelHandle> {
    let artifact = manifest.resolve_primary_artifact()?;

    let local_path = artifact_path(models_root, manifest, &artifact.file, &artifact.sha256)?;
    let (root, generation) = {
        let cache = model_cache();
        std::fs::create_dir_all(models_root)
            .with_context(|| format!("create models root {}", models_root.display()))?;
        let root = models_root
            .canonicalize()
            .with_context(|| format!("resolve models root {}", models_root.display()))?;
        let generation = cache.generation(&root);
        (root, generation)
    };
    let path = root.join(
        local_path
            .file_name()
            .expect("artifact path has a filename"),
    );
    // A post-clear retry must not share a lock or staging file with a stalled download.
    let tmp = path.with_extension(format!("part.{generation}"));
    let install = install_lock(tmp.clone());
    let _guard = install.lock().unwrap_or_else(|err| err.into_inner());

    // A resolver that waited for the install lock must not restart a pre-clear download.
    let cached = {
        let cache = model_cache();
        cache.require_generation(&root, generation)?;
        path.is_file().then(|| cache.verified.contains(&path))
    };
    match cached {
        Some(true) => {}
        Some(false) if matches!(hash_matches(&path, &artifact.sha256), Ok(true)) => {
            let mut cache = model_cache();
            cache.require_generation(&root, generation)?;
            cache.verified.insert(path);
        }
        _ => install_artifact(&root, generation, path, &tmp, artifact)?,
    }

    Ok(ModelHandle {
        manifest: manifest.clone(),
        local_path,
    })
}

#[derive(Default)]
struct ModelCache {
    generations: HashMap<PathBuf, u64>,
    staging: HashMap<PathBuf, File>,
    verified: HashSet<PathBuf>,
}

impl ModelCache {
    fn generation(&self, root: &Path) -> u64 {
        self.generations.get(root).copied().unwrap_or_default()
    }

    fn require_generation(&self, root: &Path, generation: u64) -> Result<()> {
        if self.generation(root) != generation {
            return Err(anyhow!(CACHE_CLEARED));
        }
        Ok(())
    }
}

const CACHE_CLEARED: &str = "stem model download aborted: model cache was cleared";
static MODEL_CACHE: LazyLock<Mutex<ModelCache>> =
    LazyLock::new(|| Mutex::new(ModelCache::default()));

fn model_cache() -> MutexGuard<'static, ModelCache> {
    MODEL_CACHE.lock().unwrap_or_else(|err| err.into_inner())
}

/// Run the cache wipe without racing staging creation or installation.
///
/// Any resolver already running for this root will discard its download.
pub fn with_model_cache_clear<T>(models_root: &Path, clear: impl FnOnce() -> T) -> T {
    let mut cache = model_cache();
    if let Ok(root) = models_root.canonicalize() {
        *cache.generations.entry(root.clone()).or_default() += 1;
        // Close in-flight file handles before removing the directory, including on Windows.
        cache.staging.retain(|path, _| path.parent() != Some(&root));
        cache.verified.retain(|path| path.parent() != Some(&root));
    }
    clear()
}

type InstallLocks = HashMap<PathBuf, Weak<Mutex<()>>>;
static INSTALL_LOCKS: LazyLock<Mutex<InstallLocks>> = LazyLock::new(|| Mutex::new(HashMap::new()));

fn install_lock(path: PathBuf) -> Arc<Mutex<()>> {
    // Only resolvers that share a staging file need to serialize.
    let mut locks = INSTALL_LOCKS.lock().unwrap_or_else(|err| err.into_inner());
    locks.retain(|_, lock| lock.strong_count() != 0);
    if let Some(lock) = locks.get(&path).and_then(Weak::upgrade) {
        return lock;
    }
    let lock = Arc::new(Mutex::new(()));
    locks.insert(path, Arc::downgrade(&lock));
    lock
}

fn fetch_manifest(url: &str) -> Result<ModelManifest> {
    let client = http_client()?;
    client
        .get(url)
        .send()
        .context("fetch model manifest")?
        .error_for_status()
        .context("model manifest HTTP status")?
        .json()
        .context("parse model manifest JSON")
}

fn http_client() -> Result<Client> {
    Client::builder()
        .user_agent("mixar-analyzer-stems/1.0")
        // shortcut: no total timeout — Mixxx ONNX is ~300 MB; slow links exceed 30s.
        // Upgrade: progress + soft idle timeout if downloads hang mid-body.
        .connect_timeout(std::time::Duration::from_secs(30))
        .timeout(None)
        .build()
        .context("create HTTP client")
}

fn install_artifact(
    root: &Path,
    generation: u64,
    path: PathBuf,
    tmp: &Path,
    artifact: &Artifact,
) -> Result<()> {
    let download = download_file(root, generation, tmp, &artifact.url);
    let mut cache = model_cache();
    let installed = (|| {
        cache.require_generation(root, generation)?;
        let (size, sha256) = download?;
        if !sha256.eq_ignore_ascii_case(&artifact.sha256) {
            return Err(anyhow!(
                "checksum mismatch for stem model {}",
                path.display()
            ));
        }
        if artifact.size_bytes > 0 && size != artifact.size_bytes {
            eprintln!(
                "stem model size mismatch for {}, expected {} bytes, got {}",
                path.display(),
                artifact.size_bytes,
                size
            );
        }
        let file = cache.staging.remove(tmp).expect("opened staging file");
        file.sync_all()
            .with_context(|| format!("sync {}", tmp.display()))?;
        drop(file);
        std::fs::rename(tmp, &path).with_context(|| format!("rename to {}", path.display()))?;
        cache.verified.insert(path);
        Ok(())
    })();
    if installed.is_err() {
        cache.staging.remove(tmp);
        let _ = std::fs::remove_file(tmp);
    }
    installed
}

fn download_file(root: &Path, generation: u64, dest: &Path, url: &str) -> Result<(u64, String)> {
    let mut resp = http_client()?
        .get(url)
        .send()
        .with_context(|| format!("download {url}"))?
        .error_for_status()
        .with_context(|| format!("download HTTP status for {url}"))?;
    {
        let mut cache = model_cache();
        cache.require_generation(root, generation)?;
        let file = File::create(dest).with_context(|| format!("create {}", dest.display()))?;
        cache.staging.insert(dest.to_path_buf(), file);
    }
    let mut staging = StagedDownload {
        path: dest,
        sha256: Sha256::new(),
    };
    let size = resp
        .copy_to(&mut staging)
        .with_context(|| format!("read download body for {url}"))?;
    Ok((size, hex::encode(staging.sha256.finalize())))
}

struct StagedDownload<'a> {
    path: &'a Path,
    sha256: Sha256,
}

impl StagedDownload<'_> {
    fn with_file<T>(&self, f: impl FnOnce(&mut File) -> io::Result<T>) -> io::Result<T> {
        let mut cache = model_cache();
        f(cache
            .staging
            .get_mut(self.path)
            .ok_or_else(|| io::Error::other(CACHE_CLEARED))?)
    }
}

impl Write for StagedDownload<'_> {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        let written = self.with_file(|file| file.write(bytes))?;
        self.sha256.update(&bytes[..written]);
        Ok(written)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.with_file(Write::flush)
    }
}

fn hash_matches(path: &Path, expected: &str) -> Result<bool> {
    let mut f = std::fs::File::open(path).with_context(|| format!("read {}", path.display()))?;
    let mut hasher = Sha256::new();
    std::io::copy(&mut f, &mut hasher).with_context(|| format!("hash {}", path.display()))?;
    let hash = hex::encode(hasher.finalize());
    Ok(hash.eq_ignore_ascii_case(expected))
}

fn artifact_path(
    models_root: &Path,
    manifest: &ModelManifest,
    file: &str,
    sha256: &str,
) -> Result<PathBuf> {
    let name = safe_path_component(&manifest.name).context("unsafe model manifest name")?;
    let ext = safe_artifact_ext(file)?;
    let short = safe_sha_prefix(sha256)?;
    let file_name = format!("{name}-{short}{ext}");
    let path = models_root.join(&file_name);
    // Defense in depth: keep the resolved path under models_root.
    if path
        .file_name()
        .and_then(|s| s.to_str())
        .is_none_or(|s| s != file_name)
        || path.parent() != Some(models_root)
    {
        return Err(anyhow!(
            "stem model path escapes models_root: {}",
            path.display()
        ));
    }
    Ok(path)
}

/// Reject absolute / traversal / multi-component names from untrusted manifests.
fn safe_path_component(s: &str) -> Result<&str> {
    if s.is_empty() || s == "." || s == ".." {
        return Err(anyhow!("empty or reserved path component"));
    }
    if s.contains(['/', '\\', '\0']) {
        return Err(anyhow!("path separators not allowed"));
    }
    let mut comps = Path::new(s).components();
    match (comps.next(), comps.next()) {
        (Some(std::path::Component::Normal(os)), None) if os == s => Ok(s),
        _ => Err(anyhow!("unsafe path component '{s}'")),
    }
}

fn safe_artifact_ext(file: &str) -> Result<String> {
    if file.is_empty() {
        return Err(anyhow!("empty artifact file name"));
    }
    for c in Path::new(file).components() {
        if !matches!(c, std::path::Component::Normal(_)) {
            return Err(anyhow!("unsafe artifact file path '{file}'"));
        }
    }
    let base = Path::new(file)
        .file_name()
        .and_then(|s| s.to_str())
        .ok_or_else(|| anyhow!("unsafe artifact file name"))?;
    let base = safe_path_component(base)?;
    match base.rsplit_once('.') {
        Some((_, ext)) if !ext.is_empty() && !ext.contains(['/', '\\']) => Ok(format!(".{ext}")),
        _ => Ok(String::new()),
    }
}

fn safe_sha_prefix(sha256: &str) -> Result<&str> {
    if sha256.len() < 8 || !sha256.bytes().take(8).all(|b| b.is_ascii_hexdigit()) {
        return Err(anyhow!("invalid artifact sha256 prefix"));
    }
    Ok(&sha256[..8])
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::{TcpListener, TcpStream};
    use std::time::{Duration, Instant};

    fn manifest_from_json(json: &str) -> ModelManifest {
        serde_json::from_str(json).expect("manifest json")
    }

    #[test]
    fn artifact_path_rejects_traversal() {
        let root = Path::new("/tmp/mixar-models");
        let m = ModelManifest {
            name: "../escape".into(),
            sample_rate: 44_100,
            artifacts: vec![],
        };
        assert!(artifact_path(root, &m, "m.onnx", "abcdef01").is_err());
    }

    #[test]
    fn builtin_manifest_has_scnet_int8() {
        let m = builtin_manifest(SCNET_MODEL).expect("scnet");
        let art = m.resolve_primary_artifact().expect("artifact");
        assert_eq!(m.sample_rate, 44_100);
        assert_eq!(art.file, "scnet.int8.onnx");
        assert_eq!(art.size_bytes, 12_900_277);
        assert_eq!(
            art.sha256,
            "98228931494151762a1c4ab1ec7899a894b1f81fd4a509921a9d2f9bacc50845"
        );
        assert_eq!(STEM_MODELS, ["htdemucs_mixxx_v1", "scnet_int8_v1"]);
    }

    #[test]
    fn builtin_manifest_has_stemgenrt_streaming_model() {
        let m = builtin_manifest(STEMGEN_MODEL).expect("stemgenrt");
        let art = m.resolve_primary_artifact().expect("artifact");
        assert_eq!(m.sample_rate, 44_100);
        assert_eq!(art.file, "stemgenrt.onnx");
        assert_eq!(art.size_bytes, 31_946_241);
        assert_eq!(
            art.sha256,
            "0a49388dd2a47986ab9a161c8764c22853b4d601c188ac052eb530f076d513c7"
        );
    }

    #[test]
    fn builtin_manifest_htdemucs_mixxx_v1() {
        let m = builtin_manifest(DEFAULT_MODEL).expect("builtin");
        assert_eq!(m.name, DEFAULT_MODEL);
        assert_eq!(m.sample_rate, 44_100);
        let art = m.resolve_primary_artifact().expect("artifact");
        assert_eq!(art.file, "htdemucs.onnx");
        assert_eq!(art.format, "onnx");
        assert_eq!(art.size_bytes, 304_413_278);
        assert_eq!(
            art.sha256,
            "db37d1314ac1e1051e7978d25ef45b3f1d3f43c837678752f592c0f2deca752d"
        );
        assert!(art.url.contains("mixxxdj/demucs"));
    }

    #[test]
    fn builtin_manifest_rejects_unknown_model() {
        assert!(builtin_manifest("htdemucs_ort_v5").is_err());
        assert!(builtin_manifest("htdemucs_ort_v3").is_err());
    }

    #[test]
    fn ensure_reuses_existing_artifact_under_models_root() {
        let root = tempfile::tempdir().expect("tempdir");
        let content = b"mixar-test-model";
        // sha256("mixar-test-model")
        let sha = "4777239d151b012185acba78386c96c57c777c1998d5cda9ea917c1a19153cde";
        let manifest = manifest_from_json(&format!(
            r#"{{
              "name": "mixar_test",
              "sample_rate": 44100,
              "artifacts": [{{
                "file": "m.onnx",
                "sha256": "{sha}",
                "size_bytes": {},
                "url": "http://127.0.0.1:9/unreachable.onnx"
              }}]
            }}"#,
            content.len()
        ));

        let expected = artifact_path(root.path(), &manifest, "m.onnx", sha).expect("path");
        std::fs::write(&expected, content).expect("write fixture");

        let handle = ensure_from_manifest(root.path(), &manifest).expect("reuse");
        assert_eq!(handle.local_path, expected);
        assert!(handle.local_path.starts_with(root.path()));
        assert_eq!(std::fs::read(&handle.local_path).unwrap(), content);
    }

    fn download_manifest(listener: &TcpListener) -> ModelManifest {
        let url = format!("http://{}/m.onnx", listener.local_addr().unwrap());
        manifest_from_json(&format!(
            r#"{{
              "name": "shared",
              "sample_rate": 44100,
              "artifacts": [{{
                "file": "m.onnx",
                "sha256": "4777239d151b012185acba78386c96c57c777c1998d5cda9ea917c1a19153cde",
                "size_bytes": 16,
                "url": "{url}"
              }}]
            }}"#
        ))
    }

    fn accept_before(listener: &TcpListener, deadline: Instant) -> Option<TcpStream> {
        loop {
            match listener.accept() {
                Ok((stream, _)) => return Some(stream),
                Err(err) if err.kind() == io::ErrorKind::WouldBlock => {
                    if Instant::now() >= deadline {
                        return None;
                    }
                    std::thread::sleep(Duration::from_millis(2));
                }
                Err(err) => panic!("accept: {err}"),
            }
        }
    }

    #[test]
    fn concurrent_resolvers_download_one_artifact() {
        let root = tempfile::tempdir().expect("models root");
        let listener = TcpListener::bind("127.0.0.1:0").expect("local server");
        listener
            .set_nonblocking(true)
            .expect("nonblocking listener");
        let manifest = download_manifest(&listener);

        std::thread::scope(|scope| {
            let first = scope.spawn(|| ensure_from_manifest(root.path(), &manifest));
            let mut response = accept_before(&listener, Instant::now() + Duration::from_secs(3))
                .expect("first request");
            let second = scope.spawn(|| ensure_from_manifest(root.path(), &manifest));
            // Hold the first response until the concurrent resolver has had
            // a chance to observe the cache miss.
            let duplicate = accept_before(&listener, Instant::now() + Duration::from_millis(250));
            if let Some(mut extra) = duplicate.as_ref() {
                let _ = extra.write_all(b"HTTP/1.1 409 Conflict\r\nContent-Length: 0\r\n\r\n");
            }
            response
                .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 16\r\n\r\nmixar-test-model")
                .expect("serve artifact");
            for resolved in [first.join().unwrap(), second.join().unwrap()] {
                let handle = resolved.expect("both callers must resolve the artifact");
                assert_eq!(
                    std::fs::read(handle.local_path).unwrap(),
                    b"mixar-test-model"
                );
            }
            assert!(
                duplicate.is_none(),
                "the cache miss triggered two downloads"
            );
        });
    }

    #[test]
    fn retry_after_cache_clear_does_not_wait_for_old_download() {
        use std::sync::mpsc;

        const MODEL: &[u8] = b"mixar-test-model";
        let timeout = Duration::from_secs(3);
        // Finish in both orders: the retry must be able to install before the old
        // request ends, and old cleanup must also be safe during retry staging.
        for retry_finishes_first in [true, false] {
            let dir = tempfile::tempdir().unwrap();
            let root = dir.path();
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            listener.set_nonblocking(true).unwrap();
            let manifest = download_manifest(&listener);
            let manifest = &manifest;
            let pause_at_body = |response: &mut TcpStream| {
                response
                    .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 16\r\n\r\n")
                    .unwrap();
                let deadline = Instant::now() + timeout;
                while root.read_dir().unwrap().next().is_none() {
                    assert!(Instant::now() < deadline, "no in-flight staging file");
                    std::thread::sleep(Duration::from_millis(2));
                }
            };

            std::thread::scope(|scope| {
                // Close the listener and response sockets before joining workers on failure.
                let listener = listener;
                let old = scope.spawn(move || ensure_from_manifest(root, manifest));
                let mut old_response = accept_before(&listener, Instant::now() + timeout)
                    .expect("initial download request");
                pause_at_body(&mut old_response);

                let (cleared, clear_result) = mpsc::channel();
                scope.spawn(move || {
                    let result = with_model_cache_clear(root, || {
                        std::fs::remove_dir_all(root)?;
                        std::fs::create_dir(root)
                    });
                    let _ = cleared.send(result);
                });
                clear_result
                    .recv_timeout(timeout)
                    .expect("clear must not wait for the old download")
                    .unwrap();
                assert!(root.read_dir().unwrap().next().is_none());

                let (resolved, retry_result) = mpsc::channel();
                scope.spawn(move || {
                    let _ = resolved.send(ensure_from_manifest(root, manifest));
                });
                let mut new_response = accept_before(&listener, Instant::now() + timeout)
                    .expect("retry must request the artifact while the old download is stalled");
                pause_at_body(&mut new_response);

                let finish_old = || {
                    old_response.write_all(MODEL).unwrap();
                    drop(old_response);
                    let error = old.join().unwrap().expect_err("cleared download must fail");
                    assert!(
                        error.to_string().contains("model cache was cleared"),
                        "{error:#}"
                    );
                };
                let finish_retry = || {
                    new_response.write_all(MODEL).unwrap();
                    drop(new_response);
                    retry_result
                        .recv_timeout(timeout)
                        .expect("retry must finish without waiting for the old download")
                        .expect("retry must install the artifact")
                };
                let handle = if retry_finishes_first {
                    let handle = finish_retry();
                    finish_old();
                    handle
                } else {
                    finish_old();
                    finish_retry()
                };
                assert_eq!(std::fs::read(handle.local_path).unwrap(), MODEL);
                assert_eq!(root.read_dir().unwrap().count(), 1, "staging files remain");
            });
        }
    }

    #[test]
    fn artifact_path_uses_models_root_only() {
        let root = Path::new("/tmp/mixar-models");
        let manifest = manifest_from_json(
            r#"{
              "name": "htdemucs_mixxx_v1",
              "sample_rate": 44100
            }"#,
        );
        let path = artifact_path(
            root,
            &manifest,
            "htdemucs.onnx",
            "db37d1314ac1e1051e7978d25ef45b3f1d3f43c837678752f592c0f2deca752d",
        )
        .unwrap();
        assert_eq!(
            path,
            PathBuf::from("/tmp/mixar-models/htdemucs_mixxx_v1-db37d131.onnx")
        );
    }

    #[test]
    fn artifact_path_rejects_traversal_and_absolute_names() {
        let root = Path::new("/tmp/mixar-models");
        let traversal = manifest_from_json(
            r#"{
              "name": "../escape",
              "sample_rate": 44100
            }"#,
        );
        assert!(artifact_path(root, &traversal, "m.onnx", "abcdef01").is_err());

        let absolute = manifest_from_json(
            r#"{
              "name": "/etc/passwd",
              "sample_rate": 44100
            }"#,
        );
        assert!(artifact_path(root, &absolute, "m.onnx", "abcdef01").is_err());

        let safe = manifest_from_json(
            r#"{
              "name": "ok",
              "sample_rate": 44100
            }"#,
        );
        assert!(artifact_path(root, &safe, "../../evil.onnx", "abcdef01").is_err());
    }

    #[test]
    fn ensure_from_manifest_rejects_traversal_before_download() {
        let root = tempfile::tempdir().expect("tempdir");
        let manifest = manifest_from_json(
            r#"{
              "name": "../escape",
              "sample_rate": 44100,
              "artifacts": [{
                "file": "m.onnx",
                "sha256": "4777239d151b012185acba78386c96c57c777c1998d5cda9ea917c1a19153cde",
                "size_bytes": 1,
                "url": "http://127.0.0.1:9/unreachable.onnx"
              }]
            }"#,
        );
        assert!(ensure_from_manifest(root.path(), &manifest).is_err());
        assert_eq!(root.path().read_dir().unwrap().count(), 0);
    }
}

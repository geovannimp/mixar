//! Process-global ort Session for Mixxx HTDemucs ONNX.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{LazyLock, Mutex, OnceLock, TryLockError};
use std::time::Instant;

use anyhow::{anyhow, bail, Context, Result};
use ort::environment::Environment;
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use tracing::{info, warn};

use crate::ep::preferred_ep_cascade;

/// Env var the dev probes use to point `ort` at a staged ONNX Runtime binary.
pub const ORT_DYLIB_PATH_ENV: &str = "ORT_DYLIB_PATH";

/// Soname of the ONNX Runtime shared library shipped by the Microsoft AAR.
pub const ANDROID_ORT_DYLIB: &str = "libonnxruntime.so";

/// ONNX Runtime allows one `Environment` per process, and ort ≥ 2.0.0-rc.14
/// requires it to build any session (`Session::builder(&env)`).
static ENVIRONMENT: LazyLock<Result<Environment, String>> = LazyLock::new(build_environment);

fn build_environment() -> Result<Environment, String> {
    // Android ships ONNX Runtime as a shared library (Microsoft's AAR) and builds
    // `ort` with `load-dynamic`; dlopen the packaged soname, resolved by the app's
    // linker namespace from `lib/<abi>/`.
    #[cfg(target_os = "android")]
    let builder = ort::init_from(ANDROID_ORT_DYLIB).map_err(|err| {
        format!("load {ANDROID_ORT_DYLIB} (is the ONNX Runtime AAR packaged?): {err}")
    })?;
    #[cfg(not(target_os = "android"))]
    let builder = ort::init();

    builder
        .build()
        .map_err(|err| format!("create ort environment: {err}"))
}

pub(crate) fn environment() -> Result<&'static Environment> {
    match &*ENVIRONMENT {
        Ok(env) => Ok(env),
        Err(err) => bail!("ort environment: {err}"),
    }
}

/// Fixed HTDemucs segment length (samples per channel @ 44.1 kHz).
pub const SEGMENT_SAMPLES: usize = 343_980;

/// Requested ORT intra-op thread count for sessions created after the setter
/// call; `0` means "use the ORT default".
static ORT_INTRA_THREADS: AtomicUsize = AtomicUsize::new(0);

/// Largest intra-op thread count accepted by the setter.
///
/// ORT narrows the count to a signed 32-bit integer, so a larger request (for
/// example `u32::MAX`) would silently become `-1`, i.e. the default pool.
const MAX_ORT_INTRA_THREADS: usize = 1024;

/// Override the ORT intra-op thread count for benchmark sessions.
///
/// Experimental process-global hook: it only affects sessions created *after*
/// this call, so callers must set it before the first separation. `None`
/// restores the ORT default; `Some(n)` must be in `1..=MAX_ORT_INTRA_THREADS`.
/// OpenMP builds use `OMP_NUM_THREADS` instead. Set it before ORT initializes,
/// as `bench_split` does at startup.
pub fn set_ort_intra_threads(threads: Option<usize>) -> Result<()> {
    let value = match threads {
        None => 0,
        Some(count) if (1..=MAX_ORT_INTRA_THREADS).contains(&count) => count,
        Some(count) => {
            bail!("ORT intra-op thread count must be in 1..={MAX_ORT_INTRA_THREADS}, got {count}")
        }
    };
    ORT_INTRA_THREADS.store(value, Ordering::Relaxed);
    Ok(())
}

/// Current intra-op override, if any.
pub(crate) fn ort_intra_threads() -> Option<usize> {
    match ORT_INTRA_THREADS.load(Ordering::Relaxed) {
        0 => None,
        count => Some(count),
    }
}

struct LoadedSession {
    session: Session,
    ep_label: &'static str,
    input_name: String,
    output_name: String,
}

/// Keep one session per model path. Switching models (HTDemucs ↔ SCNet) must
/// not reload a several-hundred-MB graph on every chunk, and a live HTDemucs
/// producer may overlap an SCNet generation.
const MAX_CACHED_SESSIONS: usize = 2;

static SESSIONS: OnceLock<Mutex<HashMap<PathBuf, LoadedSession>>> = OnceLock::new();

fn slot() -> &'static Mutex<HashMap<PathBuf, LoadedSession>> {
    SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Ensure a process-global Session for `onnx_path`.
///
/// Callback receives `(session, ep_label, input_name, output_name)`.
pub fn with_session<R>(
    onnx_path: &Path,
    f: impl FnOnce(&mut Session, &'static str, &str, &str) -> Result<R>,
) -> Result<R> {
    let mut guard = slot().lock().unwrap_or_else(|e| e.into_inner());
    let loaded = ensure_session(&mut guard, onnx_path)?;
    f(
        &mut loaded.session,
        loaded.ep_label,
        &loaded.input_name,
        &loaded.output_name,
    )
}

/// Preload for a benchmark only if no inference currently holds the session cache.
pub(crate) fn try_preload_session(onnx_path: &Path) -> Result<Option<&'static str>> {
    let mut guard = match slot().try_lock() {
        Ok(guard) => guard,
        Err(TryLockError::WouldBlock) => return Ok(None),
        Err(TryLockError::Poisoned(error)) => error.into_inner(),
    };
    Ok(Some(ensure_session(&mut guard, onnx_path)?.ep_label))
}

fn ensure_session<'a>(
    sessions: &'a mut HashMap<PathBuf, LoadedSession>,
    onnx_path: &Path,
) -> Result<&'a mut LoadedSession> {
    if !sessions.contains_key(onnx_path) {
        // Load first so a failed graph does not destroy healthy sessions.
        // Then enforce the bounded cache, evicting only after success.
        let loaded = load_session(onnx_path)?;
        if sessions.len() >= MAX_CACHED_SESSIONS {
            sessions.clear();
        }
        sessions.insert(onnx_path.to_path_buf(), loaded);
    }
    Ok(sessions.get_mut(onnx_path).expect("session just loaded"))
}

fn load_session(path: &Path) -> Result<LoadedSession> {
    let started = Instant::now();
    // `load-dynamic` (Android) must resolve libonnxruntime.so before the cascade
    // probes `GetAvailableProviders`; on desktop this is a no-op build of the
    // process-wide environment.
    environment()?;
    let cascade = preferred_ep_cascade();
    info!(
        path = %path.display(),
        cascade = ?cascade.iter().map(|(l, _)| *l).collect::<Vec<_>>(),
        "stem ort: loading ONNX"
    );

    let mut last_err = None;

    for (label, ep) in cascade {
        let probe = || -> Result<(Session, String, String)> {
            let mut session = try_commit(path, label, ep)?;
            let (input_name, output_name) = resolve_io_names(&session)
                .with_context(|| format!("resolve ONNX I/O with EP '{label}'"))?;
            probe_session(&mut session, &input_name)?;
            Ok((session, input_name, output_name))
        };
        #[cfg(all(feature = "webgpu", unix))]
        let probe_result = if label == "webgpu" {
            crate::ep::with_c_numeric_locale(probe)
        } else {
            probe()
        };
        #[cfg(not(all(feature = "webgpu", unix)))]
        let probe_result = probe();
        match probe_result {
            Ok((session, input_name, output_name)) => {
                info!(
                    path = %path.display(),
                    ep = label,
                    input = %input_name,
                    output = %output_name,
                    elapsed_ms = started.elapsed().as_millis() as u64,
                    "stem ort: session ready"
                );
                return Ok(LoadedSession {
                    session,
                    ep_label: label,
                    input_name,
                    output_name,
                });
            }
            Err(err) => {
                warn!(
                    ep = label,
                    error = %format!("{err:#}"),
                    "stem ort: EP session failed; trying next"
                );
                last_err = Some(err);
            }
        }
    }

    Err(last_err
        .unwrap_or_else(|| anyhow!("no ORT execution provider could load {}", path.display())))
}

/// Build and commit a session for one EP attempt. The caller
/// ([`load_session`]) applies the single C-locale scope for the webgpu label,
/// so this must not re-enter `with_c_numeric_locale` — the internal
/// `LOCALE_LOCK` is non-reentrant.
fn try_commit(path: &Path, label: &str, ep: ort::ep::ExecutionProviderDispatch) -> Result<Session> {
    info!(ep = label, "stem ort: trying EP");
    let mut builder = Session::builder(environment()?).context("ort Session::builder")?;
    builder = builder
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|err| anyhow!("ort optimization level: {err}"))?;
    if let Some(threads) = ort_intra_threads() {
        builder = builder
            .with_intra_threads(threads)
            .map_err(|err| anyhow!("ort intra threads {threads}: {err}"))?;
    }
    builder = builder
        .with_execution_providers([ep])
        .map_err(|err| anyhow!("ort register EP '{label}': {err}"))?;
    builder
        .commit_from_file(path)
        .with_context(|| format!("ort commit ONNX with EP '{label}' ({})", path.display()))
}

/// Mixxx/stemgen uses `input`/`output` (discovered dynamically from the graph).
pub(crate) fn resolve_io_names(session: &Session) -> Result<(String, String)> {
    let inputs = session.inputs();
    let outputs = session.outputs();
    if inputs.len() != 1 {
        bail!("expected 1 ONNX input, got {}", inputs.len());
    }
    if outputs.len() != 1 {
        bail!("expected 1 ONNX output, got {}", outputs.len());
    }
    Ok((inputs[0].name().to_owned(), outputs[0].name().to_owned()))
}

/// One zero-input forward so unsupported ops fail before real audio.
///
/// Uses the graph's declared input shape; HTDemucs is `[1,2,343980]` and
/// SCNet is `[1,4,2049,476]`.
fn probe_session(session: &mut Session, input_name: &str) -> Result<()> {
    use ort::value::Tensor;
    use ort::value::ValueType;

    let input = session
        .inputs()
        .first()
        .ok_or_else(|| anyhow!("ONNX graph has no inputs"))?;
    let ValueType::Tensor { shape, .. } = input.dtype() else {
        bail!("unsupported ONNX input type {:?}", input.dtype());
    };
    let dims: Vec<usize> = shape
        .iter()
        .map(|d| if *d > 0 { *d as usize } else { 1 })
        .collect();
    let len = dims.iter().product::<usize>();
    let zeros = vec![0.0f32; len];
    let tensor = Tensor::from_array((dims, zeros)).context("ort probe tensor")?;
    let _outputs = session
        .run(ort::inputs![input_name => tensor])
        .context("ort probe run")?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn intra_thread_override_sets_clears_and_rejects_out_of_range() {
        // One test owns the process-global override so parallel tests cannot
        // interleave writes to it.
        set_ort_intra_threads(Some(4)).expect("four threads");
        assert_eq!(ort_intra_threads(), Some(4));
        for count in [0usize, u32::MAX as usize] {
            let error = set_ort_intra_threads(Some(count)).expect_err("out-of-range count");
            let message = error.to_string();
            assert!(
                message.contains("1..=1024") && message.contains(&count.to_string()),
                "{message}"
            );
        }
        // Rejections leave the previous override untouched.
        assert_eq!(ort_intra_threads(), Some(4));
        set_ort_intra_threads(None).expect("clear");
        assert_eq!(ort_intra_threads(), None);
    }

    #[test]
    fn htdemucs_benchmark_rejects_a_busy_session_without_loading_weights() {
        use std::sync::mpsc;
        use std::time::Duration;

        let dir = tempfile::tempdir().unwrap();
        let weights = dir.path().join("missing.onnx");
        let lease = slot().lock().unwrap();
        let (completed, result) = mpsc::channel();
        let retry = std::thread::spawn(move || {
            completed
                .send(crate::benchmark_htdemucs_live(&weights, 1, None))
                .unwrap();
        });
        let outcome = result.recv_timeout(Duration::from_secs(1));
        drop(lease);
        retry.join().unwrap();

        let error = outcome
            .expect("benchmark must not wait for the inference lease")
            .expect_err("a held inference lease must reject the benchmark");
        assert!(error.to_string().contains("session busy"), "{error:#}");
    }

    #[cfg(feature = "webgpu")]
    #[test]
    #[ignore = "requires a locally cached HTDemucs ONNX model and a WebGPU device"]
    fn guarded_htdemucs_measures_seek_and_inflight_cancel() {
        use std::sync::Arc;
        use std::time::Duration;

        use audio_core::{LiveStemRing, LoadedAudio, DEFAULT_LIVE_STEM_CAPACITY};

        let models = PathBuf::from(std::env::var_os("MIXAR_STEMS_MODEL_DIR").expect("model dir"));
        let weights = crate::cached_model(&models, crate::DEFAULT_MODEL)
            .expect("model path")
            .expect("cached HTDemucs model")
            .local_path;
        assert_eq!(
            crate::preload_session(&weights).unwrap(),
            crate::WEBGPU_EP_LABEL
        );

        let stride = crate::infer::CHUNK_STRIDE;
        let rate = crate::STEM_SAMPLE_RATE;
        let ring = Arc::new(LiveStemRing::new(rate, DEFAULT_LIVE_STEM_CAPACITY));
        let audio = Arc::new(LoadedAudio {
            samples: vec![0.0; 7 * stride * 2],
            sample_rate: rate,
            channels: 2,
            source_id: "guarded-seek-cancel".into(),
        });
        let separator = crate::start_live_separator_on_ep(
            weights,
            audio,
            Arc::clone(&ring),
            crate::WEBGPU_EP_LABEL,
        )
        .expect("start guarded producer");

        let limit = Duration::from_secs(10);
        let wait = |ready: &dyn Fn() -> bool, what| {
            let deadline = Instant::now() + limit;
            while !ready() {
                assert!(!ring.is_closed(), "ring closed while waiting for {what}");
                assert!(Instant::now() < deadline, "timed out waiting for {what}");
                std::thread::sleep(Duration::from_millis(2));
            }
        };
        wait(&|| ring.covers_interpolated(0), "initial coverage");

        let seek_frame = (5 * stride + 2_000) as u64;
        let seek_at = Instant::now();
        ring.set_playhead(seek_frame);
        wait(
            &|| ring.covers_interpolated(seek_frame),
            "post-seek coverage",
        );
        let seek_ms = seek_at.elapsed().as_secs_f64() * 1000.0;

        // A backward seek drops the old span before computing the context
        // chunk. In this isolated test, only the guarded producer uses the
        // preloaded session, so the held lease observes in-flight inference.
        ring.set_playhead((stride + 2_000) as u64);
        wait(
            &|| {
                ring.coverage().is_none()
                    && matches!(slot().try_lock(), Err(TryLockError::WouldBlock))
            },
            "in-flight seek inference",
        );
        let stop_at = Instant::now();
        separator.stop();
        separator.join();
        let cancel_elapsed = stop_at.elapsed();
        assert!(
            ring.is_closed() && ring.coverage().is_none(),
            "stop must leave the deck dry"
        );
        assert!(
            cancel_elapsed < limit,
            "stop-to-join took {cancel_elapsed:?}"
        );
        println!(
            "ep={} seek_to_coverage_ms={seek_ms:.1} inflight_stop_to_join_ms={:.1}",
            crate::WEBGPU_EP_LABEL,
            cancel_elapsed.as_secs_f64() * 1000.0,
        );
    }
}

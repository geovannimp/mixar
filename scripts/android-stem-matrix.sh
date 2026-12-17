#!/usr/bin/env bash
# Build, push, and run the Wave 6 StemgenRT Android device matrix.
#
# Usage: scripts/android-stem-matrix.sh <model.onnx> [device]
#
# Writes target/android-matrix/matrix.jsonl (appended across scenarios/runs)
# and, when MIXAR_THERMAL_SECONDS is set, a per-run thermal-*.csv.
# ORT_DYLIB may be a host path to libonnxruntime.so (pushed to the device) or
# an existing device path (default /data/local/tmp/libonnxruntime.so).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)"

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: $0 <model.onnx> [device]" >&2
  exit 2
fi

MODEL="$1"
DEVICE="${2:-}"
EXPERIMENT="E01.6"
NDK_VERSION="28.2.13676358"

die() {
  echo "error: $*" >&2
  exit 1
}

THERMAL_SECONDS=
if [[ -v MIXAR_THERMAL_SECONDS ]]; then
  if [[ "$MIXAR_THERMAL_SECONDS" =~ ^0*([0-9]{1,4})$ ]]; then
    THERMAL_SECONDS=$((10#${BASH_REMATCH[1]}))
  fi
  if [[ -z "$THERMAL_SECONDS" ]] || (( THERMAL_SECONDS < 1 || THERMAL_SECONDS > 3600 )); then
    die "MIXAR_THERMAL_SECONDS must be an integer in 1..=3600"
  fi
fi

ORT_SOURCE="${ORT_DYLIB:-/data/local/tmp/libonnxruntime.so}"
ORT_IS_LOCAL=0
if [[ -n "${ORT_DYLIB:-}" && -f "$ORT_SOURCE" ]]; then
  ORT_IS_LOCAL=1
elif [[ "$ORT_SOURCE" == *"'"* || "$ORT_SOURCE" == *$'\n'* || "$ORT_SOURCE" == *$'\r'* ]]; then
  die "device ORT_DYLIB path may not contain single quotes or line breaks"
fi

if [[ ! -f "$MODEL" ]]; then
  echo "error: model not found: $MODEL" >&2
  exit 1
fi

if [[ -z "${ADB:-}" ]]; then
  ADB="$(command -v adb || true)"
fi
if [[ -z "$ADB" || ! -x "$ADB" ]]; then
  echo "error: adb not found (set ADB or put adb on PATH)" >&2
  exit 1
fi

if [[ -z "$DEVICE" ]]; then
  DEVICE="$("$ADB" get-serialno)"
fi
if [[ -z "$DEVICE" || "$DEVICE" == "unknown" ]]; then
  die "no Android device selected (pass [device] or attach one via adb)"
fi
if [[ "$DEVICE" == *"'"* || "$DEVICE" == *$'\n'* || "$DEVICE" == *$'\r'* ]]; then
  die "device serial may not contain single quotes or line breaks"
fi
ADB_CMD=("$ADB" -s "$DEVICE")
GIT_SHA="$(git -C "$ROOT" rev-parse HEAD)"
DEVICE_ENV="export MIXAR_GIT_SHA='$GIT_SHA';"

adb_cmd() {
  "${ADB_CMD[@]}" "$@"
}

adb_shell() {
  adb_cmd shell -T "$DEVICE_ENV $1"
}

command -v python3 >/dev/null || die "python3 is required to validate JSONL"
OUT_DIR="$ROOT/target/android-matrix"
JSONL_OUT="$OUT_DIR/matrix.jsonl"
THERMAL_OUT=
mkdir -p "$OUT_DIR"
exec {LOCK_FD}>"$OUT_DIR/.matrix.lock"
flock -n "$LOCK_FD" || die "another matrix run holds $OUT_DIR/.matrix.lock"

LOCAL_ROW=
REMOTE_STAGED=0
THERMAL_PID=
cleanup() {
  if [[ -n "$THERMAL_PID" ]]; then
    kill "$THERMAL_PID" 2>/dev/null || true
    wait "$THERMAL_PID" 2>/dev/null || true
  fi
  if (( REMOTE_STAGED )); then
    # Only remove staged inputs here. An unappended row stays on the device.
    if ! adb_shell "rm -f '$REMOTE_BIN' '$REMOTE_MODEL' '$REMOTE_ORT' && rmdir '$REMOTE_DIR'"; then
      echo "warning: inspect $DEVICE:$REMOTE_DIR for uncollected results or staged files" >&2
    fi
  fi
  if [[ -n "$LOCAL_ROW" ]]; then
    rm -f -- "$LOCAL_ROW"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$SDK" ]]; then
  echo "error: set ANDROID_HOME or ANDROID_SDK_ROOT to the Android SDK" >&2
  exit 1
fi
NDK_BIN="$SDK/ndk/$NDK_VERSION/toolchains/llvm/prebuilt/linux-x86_64/bin"
if [[ ! -x "$NDK_BIN/aarch64-linux-android29-clang" ]]; then
  echo "error: Android NDK $NDK_VERSION clang not found at $NDK_BIN (set ANDROID_HOME)" >&2
  exit 1
fi
export CC_aarch64_linux_android="$NDK_BIN/aarch64-linux-android29-clang"
export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$NDK_BIN/aarch64-linux-android29-clang"

echo "==> building release live_ep_bench for aarch64-linux-android"
(cd "$ROOT/crates" && cargo build --release -p analyzer-stems \
  --target aarch64-linux-android --example live_ep_bench)

if [[ -n "${CARGO_TARGET_DIR:-}" ]]; then
  case "$CARGO_TARGET_DIR" in
    /*) TARGET_DIR="$CARGO_TARGET_DIR" ;;
    *) TARGET_DIR="$ROOT/crates/$CARGO_TARGET_DIR" ;;
  esac
else
  TARGET_DIR="$ROOT/crates/target"
fi
BIN="$TARGET_DIR/aarch64-linux-android/release/examples/live_ep_bench"
if [[ ! -x "$BIN" ]]; then
  echo "error: built example not found at $BIN" >&2
  exit 1
fi

LOCAL_ROW="$(mktemp "$OUT_DIR/.matrix-row.XXXXXXXX")"
REMOTE_DIR="/data/local/tmp/mixar-matrix-$$-${LOCAL_ROW##*.}"
REMOTE_BIN="$REMOTE_DIR/live_ep_bench"
REMOTE_MODEL="$REMOTE_DIR/model.onnx"
REMOTE_ORT="$REMOTE_DIR/libonnxruntime.so"

echo "==> preparing $REMOTE_DIR on $DEVICE"
adb_shell "mkdir '$REMOTE_DIR'"
REMOTE_STAGED=1
adb_cmd push "$BIN" "$REMOTE_BIN"
adb_shell "chmod +x '$REMOTE_BIN'"
adb_cmd push "$MODEL" "$REMOTE_MODEL"
if (( ORT_IS_LOCAL )); then
  adb_cmd push "$ORT_SOURCE" "$REMOTE_ORT"
else
  adb_shell "test -f '$ORT_SOURCE'" ||
    die "ORT_DYLIB not found as a local file or on device: $ORT_SOURCE"
  adb_shell "cp -- '$ORT_SOURCE' '$REMOTE_ORT'"
fi

bench_command() {
  local label="$1"
  shift
  local cmd="export ORT_DYLIB_PATH='$REMOTE_ORT'; exec '$REMOTE_BIN' '$REMOTE_MODEL'"
  local arg
  for arg in "$@"; do
    cmd+=" '$arg'"
  done
  printf '%s' "$cmd --jsonl '$REMOTE_DIR/$label.jsonl' --label '$label' --device '$DEVICE' --experiment '$EXPERIMENT'"
}

append_remote_row() {
  local label="$1" expected_stop="${2:-}"
  local remote_jsonl="$REMOTE_DIR/$label.jsonl"
  adb_cmd exec-out cat "$remote_jsonl" >"$LOCAL_ROW" ||
    die "could not fetch $DEVICE:$remote_jsonl"

  python3 - "$LOCAL_ROW" "$JSONL_OUT" "$label" "$expected_stop" <<'PY' || return
import json
import sys

source, output, label, expected_stop = sys.argv[1:]

def reject_constant(value):
    raise ValueError(f"invalid JSON constant {value}")

try:
    with open(source, "rb") as staged:
        line = staged.readline()
        if not line or staged.read(1):
            raise ValueError("expected exactly one non-empty JSON line")
    row = json.loads(line.decode("utf-8"), parse_constant=reject_constant)
    if not isinstance(row, dict):
        raise ValueError("expected a JSON object")
    if expected_stop and row.get("stop_reason") != expected_stop:
        raise ValueError(f"expected stop_reason={expected_stop!r}, got {row.get('stop_reason')!r}")
    if not line.endswith(b"\n"):
        line += b"\n"
    with open(output, "a+b", buffering=0) as matrix:
        end = matrix.seek(0, 2)
        if end:
            matrix.seek(-1, 2)
            if matrix.read(1) != b"\n":
                raise ValueError("existing matrix ends with an incomplete line")
        try:
            if matrix.write(line) != len(line):
                raise OSError("short JSONL append")
        except OSError:
            matrix.truncate(end)
            raise
except (OSError, ValueError) as error:
    sys.exit(f"error: {label}: {error}")
PY

  adb_shell "rm -f '$remote_jsonl'"
}

run_scenario() {
  local label="$1"
  shift
  echo "==> $label"
  adb_shell "$(bench_command "$label" "$@")"
  append_remote_row "$label"
}

run_thermal() {
  local seconds="$1"
  local label="thermal-cpu-2deck-b8-t4-${seconds}s"
  local cmd
  cmd=$(bench_command "$label" --threads 4 --block-hops 8 --decks 2 --ep cpu --seconds "$seconds")

  local sensors
  sensors=$(adb_shell '
    for d in /sys/class/thermal/thermal_zone[0-9]*; do
      if [ -d "$d" ]; then printf "%s_temp,%s/temp\n" "${d##*/}" "$d"; fi
    done
    for name in temp current_now voltage_now; do
      printf "battery_%s,/sys/class/power_supply/battery/%s\n" "$name" "$name"
    done
    for d in /sys/devices/system/cpu/cpu[0-9]*; do
      if [ -d "$d" ]; then printf "%s_scaling_cur_freq,%s/cpufreq/scaling_cur_freq\n" "${d##*/}" "$d"; fi
    done
  ')
  local header=elapsed_s name path
  local sample_cmd='read_sensor() {
    value=$(cat "$1" 2>/dev/null) || value=NA
    case "$value" in ""|*[!0-9-]*) value=NA ;; esac
    printf ",%s" "$value"
  }'
  while IFS=, read -r name path; do
    if [[ ! "$name" =~ ^[a-zA-Z0-9_]+$ || "$path" != /sys/* || "$path" == *"'"* ]]; then
      die "invalid thermal sensor description from $DEVICE"
    fi
    header+=",$name"
    sample_cmd+=$'\n'"read_sensor '$path'"
  done <<<"$sensors"

  echo "==> $label (sampling every 30s)"
  THERMAL_OUT="$(mktemp "$OUT_DIR/$label-XXXXXXXX.csv")"
  printf '%s\n' "$header" >"$THERMAL_OUT"

  local start="$SECONDS"
  "${ADB_CMD[@]}" shell -T "$DEVICE_ENV $cmd" &
  THERMAL_PID=$!
  while kill -0 "$THERMAL_PID" 2>/dev/null; do
    local elapsed=$((SECONDS - start))
    local line
    line=$(adb_shell "$sample_cmd") || die "thermal sample failed at ${elapsed}s"
    kill -0 "$THERMAL_PID" 2>/dev/null || break
    printf '%s%s\n' "$elapsed" "$line" >>"$THERMAL_OUT"
    kill -0 "$THERMAL_PID" 2>/dev/null || break
    sleep 30
  done

  local status=0
  wait "$THERMAL_PID" || status=$?
  THERMAL_PID=
  if (( status != 0 )); then
    echo "error: thermal scenario $label failed with status $status" >&2
    exit "$status"
  fi
  append_remote_row "$label" duration
}

# CPU 1 deck: threads 1/2/4 × block 1/8, 6000 hops.
for threads in 1 2 4; do
  for block in 1 8; do
    run_scenario "cpu-1deck-t${threads}-b${block}" 6000 "$threads" \
      --block-hops "$block" --decks 1 --ep cpu
  done
done

# XNNPACK 1 deck: block 8, 6000 hops.
run_scenario "xnnpack-1deck-b8" 6000 --block-hops 8 --decks 1 --ep xnnpack

# CPU 2 decks: threads 2/4 × block 8, 6000 hops per deck.
for threads in 2 4; do
  run_scenario "cpu-2deck-t${threads}-b8" 6000 "$threads" \
    --block-hops 8 --decks 2 --ep cpu
done

# XNNPACK 2 decks: block 8, 6000 hops per deck.
run_scenario "xnnpack-2deck-b8" 6000 --block-hops 8 --decks 2 --ep xnnpack

# CPU 1 deck seek: threads 4, block 8, 2000 hops, 3 seeks.
run_scenario "cpu-1deck-seek-t4-b8" 2000 4 \
  --block-hops 8 --decks 1 --seeks 3 --ep cpu

# Optional thermal soak: 2-deck CPU, block 8, threads 4, wall-clock seconds.
if [[ -n "$THERMAL_SECONDS" ]]; then
  run_thermal "$THERMAL_SECONDS"
fi

echo "==> matrix complete: $JSONL_OUT"
if [[ -n "$THERMAL_OUT" ]]; then
  echo "==> thermal trace: $THERMAL_OUT"
fi

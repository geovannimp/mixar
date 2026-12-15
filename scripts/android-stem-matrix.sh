#!/usr/bin/env bash
# Build, push, and run the Wave 6 StemgenRT Android device matrix.
#
# Usage: scripts/android-stem-matrix.sh <model.onnx> [device]
#
# Writes target/android-matrix/matrix.jsonl (appended across scenarios/runs)
# and, when MIXAR_THERMAL_SECONDS is set, target/android-matrix/thermal.csv.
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
REMOTE_DIR="/data/local/tmp/mixar-matrix"
REMOTE_BIN="$REMOTE_DIR/live_ep_bench"
REMOTE_MODEL="$REMOTE_DIR/model.onnx"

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

ADB_CMD=("$ADB")
if [[ -n "$DEVICE" ]]; then
  ADB_CMD+=(-s "$DEVICE")
fi

adb_cmd() {
  "${ADB_CMD[@]}" "$@"
}

adb_shell() {
  adb_cmd shell "$1"
}

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/home/geovanni/Android/sdk}}"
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

if [[ -z "$DEVICE" ]]; then
  DEVICE="$("${ADB_CMD[@]}" get-serialno)"
fi
if [[ -z "$DEVICE" || "$DEVICE" == "unknown" ]]; then
  echo "error: no Android device selected (pass [device] or attach one via adb)" >&2
  exit 1
fi
case "$DEVICE" in
  *"'"*) echo "error: device serial may not contain single quotes" >&2; exit 1 ;;
esac

OUT_DIR="$ROOT/target/android-matrix"
JSONL_OUT="$OUT_DIR/matrix.jsonl"
THERMAL_OUT="$OUT_DIR/thermal.csv"
mkdir -p "$OUT_DIR"
touch "$JSONL_OUT"

echo "==> preparing $REMOTE_DIR on $DEVICE"
adb_shell "mkdir -p '$REMOTE_DIR'"
adb_cmd push "$BIN" "$REMOTE_BIN"
adb_shell "chmod +x '$REMOTE_BIN'"
adb_cmd push "$MODEL" "$REMOTE_MODEL"

HOST_ORT="${ORT_DYLIB:-}"
REMOTE_ORT="$REMOTE_DIR/libonnxruntime.so"
if [[ -n "$HOST_ORT" && -f "$HOST_ORT" ]]; then
  adb_cmd push "$HOST_ORT" "$REMOTE_ORT"
  REMOTE_ORT_PATH="$REMOTE_ORT"
else
  REMOTE_ORT_PATH="${ORT_DYLIB:-/data/local/tmp/libonnxruntime.so}"
  if ! adb_shell "test -f '$REMOTE_ORT_PATH'"; then
    echo "error: ORT_DYLIB not found as a local file or on device: $REMOTE_ORT_PATH" >&2
    exit 1
  fi
  if [[ "$REMOTE_ORT_PATH" != "$REMOTE_ORT" ]]; then
    adb_shell "cp '$REMOTE_ORT_PATH' '$REMOTE_ORT'"
    REMOTE_ORT_PATH="$REMOTE_ORT"
  fi
fi

run_scenario() {
  local label="$1"
  shift
  local remote_jsonl="$REMOTE_DIR/$label.jsonl"
  local cmd="ORT_DYLIB_PATH='$REMOTE_ORT_PATH' '$REMOTE_BIN' '$REMOTE_MODEL'"
  local arg
  for arg in "$@"; do
    cmd+=" $(printf '%q' "$arg")"
  done
  cmd+=" --jsonl '$remote_jsonl' --label '$label' --device '$DEVICE' --experiment '$EXPERIMENT'"

  echo "==> $label"
  adb_shell "rm -f '$remote_jsonl'"
  adb_shell "$cmd"
  if ! adb_shell "test -s '$remote_jsonl'"; then
    echo "error: scenario $label did not produce $remote_jsonl" >&2
    exit 1
  fi
  "${ADB_CMD[@]}" exec-out cat "$remote_jsonl" >>"$JSONL_OUT" || {
    echo "error: failed to fetch $remote_jsonl for $label" >&2
    exit 1
  }
  adb_shell "rm -f '$remote_jsonl'"
}

sample_thermal() {
  local elapsed="$1"
  local script='
    zones=""
    for f in /sys/class/thermal/thermal_zone*/temp; do
      [ -r "$f" ] || continue
      v=$(cat "$f" 2>/dev/null || true)
      zones="${zones:+$zones;}$v"
    done
    bt=$(cat /sys/class/power_supply/battery/temp 2>/dev/null || true)
    bi=$(cat /sys/class/power_supply/battery/current_now 2>/dev/null || true)
    bv=$(cat /sys/class/power_supply/battery/voltage_now 2>/dev/null || true)
    freqs=""
    for f in /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq; do
      [ -r "$f" ] || continue
      v=$(cat "$f" 2>/dev/null || true)
      freqs="${freqs:+$freqs;}$v"
    done
    printf "%s,%s,%s,%s,%s,%s" "$zones" "$bt" "$bi" "$bv" "$freqs"
  '
  local line
  if ! line=$(adb_shell "$script"); then
    echo "error: thermal sample failed at ${elapsed}s" >&2
    return 1
  fi
  printf '%s,%s\n' "$elapsed" "$line" >>"$THERMAL_OUT"
}

run_thermal() {
  local seconds="$1"
  local label="thermal-cpu-2deck-b8-t4-${seconds}s"
  local remote_jsonl="$REMOTE_DIR/$label.jsonl"
  local cmd="ORT_DYLIB_PATH='$REMOTE_ORT_PATH' '$REMOTE_BIN' '$REMOTE_MODEL' 1000000 4"
  cmd+=" --block-hops 8 --decks 2 --ep cpu --seconds '$seconds'"
  cmd+=" --jsonl '$remote_jsonl' --label '$label' --device '$DEVICE' --experiment '$EXPERIMENT'"

  echo "==> $label (sampling every 30s)"
  adb_shell "rm -f '$remote_jsonl'"
  printf 'elapsed_s,thermal_zone_temps,battery_temp,battery_current_now,battery_voltage_now,cpu_scaling_cur_freq\n' >"$THERMAL_OUT"
  local start="$SECONDS"

  adb_shell "$cmd" &
  local run_pid=$!

  if ! sample_thermal 0; then
    kill "$run_pid" 2>/dev/null || true
    wait "$run_pid" 2>/dev/null || true
    exit 1
  fi
  while kill -0 "$run_pid" 2>/dev/null; do
    sleep 30
    local elapsed=$((SECONDS - start))
    if ! sample_thermal "$elapsed"; then
      kill "$run_pid" 2>/dev/null || true
      wait "$run_pid" 2>/dev/null || true
      exit 1
    fi
  done

  local status=0
  wait "$run_pid" || status=$?
  if [[ "$status" -ne 0 ]]; then
    echo "error: thermal scenario $label failed with status $status" >&2
    exit "$status"
  fi
  if ! adb_shell "test -s '$remote_jsonl'"; then
    echo "error: thermal scenario $label did not produce $remote_jsonl" >&2
    exit 1
  fi
  "${ADB_CMD[@]}" exec-out cat "$remote_jsonl" >>"$JSONL_OUT" || {
    echo "error: failed to fetch $remote_jsonl for $label" >&2
    exit 1
  }
  adb_shell "rm -f '$remote_jsonl'"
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
if [[ -n "${MIXAR_THERMAL_SECONDS:-}" ]]; then
  case "$MIXAR_THERMAL_SECONDS" in
    ''|*[!0-9]*)
      echo "error: MIXAR_THERMAL_SECONDS must be a positive integer" >&2
      exit 1
      ;;
  esac
  if [[ "$MIXAR_THERMAL_SECONDS" -le 0 ]]; then
    echo "error: MIXAR_THERMAL_SECONDS must be a positive integer" >&2
    exit 1
  fi
  run_thermal "$MIXAR_THERMAL_SECONDS"
fi

echo "==> matrix complete: $JSONL_OUT"
if [[ -n "${MIXAR_THERMAL_SECONDS:-}" ]]; then
  echo "==> thermal trace: $THERMAL_OUT"
fi

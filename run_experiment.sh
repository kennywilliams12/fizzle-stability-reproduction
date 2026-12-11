#!/usr/bin/env bash
# Small-scale reproduction of the stability claim of Fizzle (IEEE S&P 2026).
#
# Runs one ProFuzzBench target with each selected executor, one after the
# other, on the same CPU core, then collects the queues and analyses them.
# All fuzzing code comes from the official artifact (git submodule
# ./fizzle-artifact); this script only orchestrates it.
#
# Settings (environment variables):
#   TARGET     ProFuzzBench target          (default: lightftp)
#   DURATION   seconds per campaign         (default: 3600)
#   EXECUTORS  executors to compare         (default: "fizzle aflnet")
#              available: fizzle aflnet preload   (preload = Nyx-Net's shim)
#   CPU        CPU core used for every run  (default: 0)
#
# Example:
#   TARGET=lightftp DURATION=3600 EXECUTORS="fizzle aflnet preload" ./run_experiment.sh

set -euo pipefail

TARGET="${TARGET:-lightftp}"
DURATION="${DURATION:-3600}"
EXECUTORS="${EXECUTORS:-fizzle aflnet}"
CPU="${CPU:-0}"

ROOT="$(cd "$(dirname "$0")" && pwd)"
BENCH="$ROOT/fizzle-artifact/02-profuzzbench-libafl"
RESULTS="$ROOT/results/$(date +%Y%m%d-%H%M%S)-$TARGET"

if [ ! -d "$BENCH" ]; then
    echo "Artifact not found. Run: git submodule update --init" >&2
    exit 1
fi

if [ "$(cat /proc/sys/kernel/randomize_va_space)" != "0" ]; then
    echo "WARNING: ASLR is enabled. Run 'sudo ./fizzle-artifact/prepare_environ.sh' first" >&2
    echo "         (and 'sudo ./fizzle-artifact/cleanup_environ.sh' when you are done)." >&2
fi

mkdir -p "$RESULTS"
{
    echo "target=$TARGET"
    echo "duration_s=$DURATION"
    echo "executors=$EXECUTORS"
    echo "cpu=$CPU"
    echo "date=$(date -Iseconds)"
    echo "artifact_commit=$(git -C "$ROOT/fizzle-artifact" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "host_cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs)"
    echo "host_cores=$(nproc)"
    echo "kernel=$(uname -r)"
} > "$RESULTS/setup.txt"

REBUILD_BASE=0
if [ "$("$ROOT/apply_fixes.sh")" = "changed" ]; then
    REBUILD_BASE=1
fi
echo "rust_toolchain_for_fizzle=$(grep channel "$ROOT/fizzle-artifact/fizzle/rust-toolchain.toml" | cut -d'"' -f2)" >> "$RESULTS/setup.txt"

cd "$BENCH"

if [ "$REBUILD_BASE" = "1" ]; then
    echo "Build fixes applied: removing old images so they are rebuilt..."
    for EX in fizzle aflnet preload; do docker rmi -f "$TARGET-libafl-$EX" >/dev/null 2>&1 || true; done
    docker rmi -f libafl-base >/dev/null 2>&1 || true
fi

if ! docker image inspect libafl-base >/dev/null 2>&1; then
    echo "[1/3] Building the LibAFL base image (this can take a long time)..."
    ./build_base.sh
fi

for EX in $EXECUTORS; do
    IMAGE="$TARGET-libafl-$EX"

    if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
        echo "[2/3] Building $IMAGE..."
        (cd "$EX" && docker build -f "./$TARGET/Dockerfile" -t "$IMAGE" ../../)
    fi

    echo "[3/3] Running $IMAGE for $DURATION s on CPU $CPU..."
    docker rm -f "$IMAGE" >/dev/null 2>&1 || true
    docker run -dit --env FUZZ_TIMEOUT="$DURATION" --name="$IMAGE" \
        --cpus=1 --cpuset-cpus="$CPU" "$IMAGE" /bin/bash /run.sh >/dev/null
    docker wait "$IMAGE" >/dev/null

    mkdir -p "$RESULTS/$EX"
    docker cp "$IMAGE:/out" "$RESULTS/$EX/$TARGET"
    docker logs "$IMAGE" > "$RESULTS/$EX/log.txt" 2>&1 || true
    docker rm "$IMAGE" >/dev/null
done

echo
python3 "$ROOT/analyse_stability.py" "$RESULTS"/*/"$TARGET" | tee "$RESULTS/summary.txt"
echo
echo "Results saved in $RESULTS"

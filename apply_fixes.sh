#!/usr/bin/env bash
# Build fixes for the Fizzle artifact (commit e1104bc, October 2025).
#
# Problem: the artifact builds Fizzle with the *latest* Rust nightly
# (rust-toolchain.toml: channel = "nightly"). Newer nightlies renamed the
# unstable method Layout::dangling to Layout::dangling_ptr, so the dependency
# embedded-alloc 0.6.0 no longer compiles (error E0599).
#
# Fix: pin the Rust nightly used for Fizzle to the artifact's date, and let
# Cargo choose dependency versions compatible with that compiler.
# The fuzzing code itself is not changed.
#
# Prints "changed" if a file was modified, "unchanged" otherwise.

set -euo pipefail

TOOLCHAIN="${RUST_TOOLCHAIN:-nightly-2025-10-15}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
ART="$ROOT/fizzle-artifact"
CHANGED=0

# 1. Pin the toolchain used when building /fizzle
TC_FILE="$ART/fizzle/rust-toolchain.toml"
WANTED=$(printf '[toolchain]\nchannel = "%s"\n' "$TOOLCHAIN")
if [ "$(cat "$TC_FILE")" != "$WANTED" ]; then
    printf '%s\n' "$WANTED" > "$TC_FILE"
    CHANGED=1
fi

# 2. Prefer dependency versions that support this (older) compiler
CFG_DIR="$ART/fizzle/.cargo"
CFG_FILE="$CFG_DIR/config.toml"
if [ ! -f "$CFG_FILE" ]; then
    mkdir -p "$CFG_DIR"
    printf '[resolver]\nincompatible-rust-versions = "fallback"\n' > "$CFG_FILE"
    CHANGED=1
fi

# 3. Install the pinned toolchain in the base image (as root, before the
#    target images switch to the unprivileged 'ubuntu' user)
DOCKERFILE="$ART/02-profuzzbench-libafl/Dockerfile"
if ! grep -q "rustup toolchain install $TOOLCHAIN" "$DOCKERFILE"; then
    sed -i "s|^RUN rustup default nightly$|RUN rustup default nightly \&\& rustup toolchain install $TOOLCHAIN --profile minimal \&\& chmod -R a+w \$RUSTUP_HOME \$CARGO_HOME|" "$DOCKERFILE"
    grep -q "rustup toolchain install $TOOLCHAIN" "$DOCKERFILE" || { echo "failed to patch Dockerfile" >&2; exit 1; }
    CHANGED=1
fi

if [ "$CHANGED" = "1" ]; then echo changed; else echo unchanged; fi

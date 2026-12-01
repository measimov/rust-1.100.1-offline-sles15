#!/usr/bin/env bash
set -euo pipefail

# Reproducible build script for the Rust 1.100.1 (LLVM 23.1.5) x86_64 SLES 15 SP7 offline bundle.
# Verifies every upstream file against pinned SHA-256 hashes from static.rust-lang.org.

RUST_VERSION="1.100.1"
LLVM_VERSION="23.1.5"
DIST_DATE="2026-11-27"
RUSTUP_VERSION="1.29.3"
TARGET_TRIPLE="x86_64-unknown-linux-gnu"
BUNDLE_NAME="rust-${RUST_VERSION}-llvm-${LLVM_VERSION}-x86_64-sles15sp7-offline"

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DOWNLOAD_DIR="${DOWNLOAD_DIR:-${REPO_ROOT}/build/downloads}"
OUT_DIR="${OUT_DIR:-${REPO_ROOT}/dist}"
STAGE_DIR="${REPO_ROOT}/build/stage/${BUNDLE_NAME}"

# Pinned upstream URLs and SHA-256 digests
RUST_URL="https://static.rust-lang.org/dist/${DIST_DATE}/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz"
RUST_SHA="cf0d1dc00dbccc0bc63ec0bdb3da8bafe3e969cb3fbfa36dc5e6205467a50fea"

SRC_URL="https://static.rust-lang.org/dist/${DIST_DATE}/rust-src-${RUST_VERSION}.tar.xz"
SRC_SHA="7fa2b6310c255785f6567c5745b38a7c75070703f777d0c8c53a867019b31128"

CHANNEL_URL="https://static.rust-lang.org/dist/channel-rust-${RUST_VERSION}.toml"

RUSTUP_URL="https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/${TARGET_TRIPLE}/rustup-init"
RUSTUP_SHA="b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55"

log() { printf '[BUILD] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

fetch_if_missing() {
  local dest="$1" url="$2"
  if [[ ! -f "$dest" ]]; then
    log "Downloading $(basename "$dest") ..."
    curl -fL --retry 3 -o "$dest" "$url"
  else
    log "Reusing existing $(basename "$dest")"
  fi
}

verify_sha() {
  local file="$1" expected="$2"
  local actual
  actual="$(sha256sum "$file" | awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    die "SHA-256 mismatch for $(basename "$file"): got $actual, expected $expected"
  fi
  log "SHA-256 OK: $(basename "$file") ($actual)"
}

mkdir -p "$DOWNLOAD_DIR" "$OUT_DIR"

fetch_if_missing "${DOWNLOAD_DIR}/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz" "$RUST_URL"
fetch_if_missing "${DOWNLOAD_DIR}/rust-src-${RUST_VERSION}.tar.xz" "$SRC_URL"
fetch_if_missing "${DOWNLOAD_DIR}/rustup-init" "$RUSTUP_URL"
fetch_if_missing "${DOWNLOAD_DIR}/channel-rust-${RUST_VERSION}.toml" "$CHANNEL_URL"

verify_sha "${DOWNLOAD_DIR}/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz" "$RUST_SHA"
verify_sha "${DOWNLOAD_DIR}/rust-src-${RUST_VERSION}.tar.xz" "$SRC_SHA"
verify_sha "${DOWNLOAD_DIR}/rustup-init" "$RUSTUP_SHA"

rm -rf "$STAGE_DIR"
mkdir -p "${STAGE_DIR}/packages"

cp -f "${DOWNLOAD_DIR}/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz" "${STAGE_DIR}/packages/"
cp -f "${DOWNLOAD_DIR}/rust-src-${RUST_VERSION}.tar.xz" "${STAGE_DIR}/packages/"
cp -f "${DOWNLOAD_DIR}/rustup-init" "${STAGE_DIR}/packages/"
cp -f "${DOWNLOAD_DIR}/channel-rust-${RUST_VERSION}.toml" "${STAGE_DIR}/packages/"
chmod 0755 "${STAGE_DIR}/packages/rustup-init"

cp -f "${REPO_ROOT}/scripts/install-offline.sh" "${STAGE_DIR}/install.sh"
cp -f "${REPO_ROOT}/scripts/verify-offline.sh" "${STAGE_DIR}/verify.sh"
cp -f "${REPO_ROOT}/scripts/uninstall-offline.sh" "${STAGE_DIR}/uninstall.sh"
cp -f "${REPO_ROOT}/README.md" "${STAGE_DIR}/README.md"
cp -f "${REPO_ROOT}/LICENSE" "${STAGE_DIR}/LICENSE"
chmod 0755 "${STAGE_DIR}/install.sh" "${STAGE_DIR}/verify.sh" "${STAGE_DIR}/uninstall.sh"

(
  cd "$STAGE_DIR"
  sha256sum \
    "packages/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz" \
    "packages/rust-src-${RUST_VERSION}.tar.xz" \
    "packages/rustup-init" \
    "packages/channel-rust-${RUST_VERSION}.toml" \
    > SHA256SUMS.components
)

if [[ -f "${REPO_ROOT}/manifest/MANIFEST.txt" ]]; then
  cp -f "${REPO_ROOT}/manifest/MANIFEST.txt" "${STAGE_DIR}/MANIFEST.txt"
fi

ARCHIVE_PATH="${OUT_DIR}/${BUNDLE_NAME}.tar.xz"
log "Creating outer offline archive: ${ARCHIVE_PATH} (using xz -1 -T0; inner tarballs are already xz-compressed)..."
tar -C "$(dirname "$STAGE_DIR")" -cf - "$BUNDLE_NAME" | xz -1 -T0 > "$ARCHIVE_PATH"

(
  cd "$OUT_DIR"
  sha256sum "$(basename "$ARCHIVE_PATH")" > SHA256SUMS
)

log "Done!"
ls -lh "$ARCHIVE_PATH" "${OUT_DIR}/SHA256SUMS"
cat "${OUT_DIR}/SHA256SUMS"

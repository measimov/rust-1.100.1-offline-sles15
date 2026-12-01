#!/usr/bin/env bash
set -euo pipefail

# Post-install verification script for Rust 1.100.1 (LLVM 23.1.5) offline toolchain

EXPECTED_RUST_VERSION="1.100.1"
EXPECTED_LLVM_VERSION="23.1.5"
TARGET_TRIPLE="x86_64-unknown-linux-gnu"

ENV_FILE=""
SKIP_COMPILE=0
TMP_BASE=""

usage() {
  cat <<EOF
Verify an installed Rust ${EXPECTED_RUST_VERSION} (LLVM ${EXPECTED_LLVM_VERSION}) offline toolchain.

Usage:
  $(basename "$0") [OPTIONS]

Options:
  --env <FILE>     Source environment script before verification (e.g. ~/.local/rust-1.100.1/env.sh)
  --skip-compile   Skip compiling and running a temporary offline Hello World binary
  --tmpdir <DIR>   Temp directory for compile test
  -h, --help       Show this help message
EOF
}

log()  { printf '[PASS] %s\n' "$*"; }
info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)
      [[ $# -ge 2 ]] || die "--env requires a file path"
      ENV_FILE="$2"; shift 2 ;;
    --skip-compile)
      SKIP_COMPILE=1; shift ;;
    --tmpdir)
      [[ $# -ge 2 ]] || die "--tmpdir requires a directory path"
      TMP_BASE="$2"; shift 2 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      die "Unknown option: $1" ;;
  esac
done

if [[ -n "$ENV_FILE" ]]; then
  [[ -f "$ENV_FILE" ]] || die "Environment file not found: $ENV_FILE"
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

info "Host OS / glibc info:"
if [[ -f /etc/os-release ]]; then
  grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release || true
fi
if command -v ldd >/dev/null 2>&1; then
  ldd --version | head -n 1 || true
fi

# 1. Verify rustc version & LLVM version
command -v rustc >/dev/null 2>&1 || die "rustc not found in PATH"
RUSTC_VV="$(rustc -Vv)"
printf '%s\n' "$RUSTC_VV"

grep -Fq "release: ${EXPECTED_RUST_VERSION}" <<< "$RUSTC_VV" \
  || die "Expected rustc release ${EXPECTED_RUST_VERSION}, got:\n${RUSTC_VV}"
grep -Fq "LLVM version: ${EXPECTED_LLVM_VERSION}" <<< "$RUSTC_VV" \
  || die "Expected LLVM version ${EXPECTED_LLVM_VERSION}, got:\n${RUSTC_VV}"
grep -Fq "host: ${TARGET_TRIPLE}" <<< "$RUSTC_VV" \
  || die "Expected host ${TARGET_TRIPLE}, got:\n${RUSTC_VV}"
log "rustc ${EXPECTED_RUST_VERSION} with LLVM ${EXPECTED_LLVM_VERSION} (${TARGET_TRIPLE}) confirmed."

# 2. Verify core CLI tools
for tool in cargo rustdoc rustfmt cargo-fmt cargo-clippy clippy-driver rust-analyzer; do
  command -v "$tool" >/dev/null 2>&1 || die "Tool not found in PATH: $tool"
  ver="$("$tool" --version 2>&1 | head -n 1)"
  log "${tool}: ${ver}"
done

# 3. Verify sysroot, rust-src, and llvm-tools
SYSROOT="$(rustc --print sysroot)"
info "rustc sysroot: ${SYSROOT}"

if [[ -d "${SYSROOT}/lib/rustlib/src/rust/library/std" ]]; then
  log "rust-src present at ${SYSROOT}/lib/rustlib/src/rust/library"
else
  warn "rust-src not installed (OK if --without-src was used)"
fi

LLVM_BIN_DIR="${SYSROOT}/lib/rustlib/${TARGET_TRIPLE}/bin"
if [[ -x "${LLVM_BIN_DIR}/llvm-objdump" ]]; then
  LLVM_OBJDUMP_VER="$("${LLVM_BIN_DIR}/llvm-objdump" --version | grep -E 'LLVM version' | head -n 1 || true)"
  log "llvm-tools present (${LLVM_OBJDUMP_VER:-ok}) at ${LLVM_BIN_DIR}"
else
  die "llvm-tools missing at ${LLVM_BIN_DIR}"
fi

# 4. Optional rustup check
if command -v rustup >/dev/null 2>&1; then
  info "rustup detected: $(rustup --version 2>&1 | head -n 1)"
  rustup toolchain list || true
fi

# 5. Offline compile + link + execute test
if [[ "$SKIP_COMPILE" -eq 0 ]]; then
  if ! command -v cc >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1; then
    die "No C linker ('cc' or 'gcc') in PATH; cannot link test binary. Install gcc and glibc-devel on SLES 15 SP7."
  fi

  if [[ -n "$TMP_BASE" ]]; then
    mkdir -p "$TMP_BASE"
    TEST_DIR="$(mktemp -d "${TMP_BASE%/}/rust-verify.XXXXXX")"
  else
    TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rust-verify.XXXXXX")"
  fi
  trap 'rm -rf "$TEST_DIR"' EXIT

  info "Running offline cargo build + test + clippy + rustfmt check in ${TEST_DIR}..."
  mkdir -p "${TEST_DIR}/hello/src"
  cat > "${TEST_DIR}/hello/Cargo.toml" <<'EOF'
[package]
name = "offline_hello"
version = "0.1.0"
edition = "2024"
EOF
  cat > "${TEST_DIR}/hello/src/main.rs" <<'EOF'
fn main() {
    println!("Hello from Rust 1.100.1 (LLVM 23.1.5) offline toolchain!");
}

#[cfg(test)]
mod tests {
    #[test]
    fn sanity() {
        assert_eq!(2 + 2, 4);
    }
}
EOF

  (
    cd "${TEST_DIR}/hello"
    cargo fmt --check
    cargo clippy --offline -- -D warnings
    cargo test --offline
    OUT="$(cargo run --offline --quiet)"
    [[ "$OUT" == "Hello from Rust 1.100.1 (LLVM 23.1.5) offline toolchain!" ]] \
      || die "Unexpected binary output: $OUT"
    log "Offline cargo fmt / clippy / test / run succeeded: ${OUT}"
  )
fi

printf '\nAll verification checks passed!\n'

#!/usr/bin/env bash
set -euo pipefail

# Offline Rust 1.100.1 (LLVM 23.1.5) Installer for x86_64 SLES 15 SP7 (glibc 2.38)
# Supports both standalone prefix installation and offline rustup integration.

RUST_VERSION="1.100.1"
TARGET_TRIPLE="x86_64-unknown-linux-gnu"
TOOLCHAIN_NAME="${RUST_VERSION}-${TARGET_TRIPLE}"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PACKAGES_DIR="${SCRIPT_DIR}/packages"
CHECKSUM_FILE="${SCRIPT_DIR}/SHA256SUMS.components"

MODE="standalone"
PREFIX=""
SYSTEM_INSTALL=0
WITHOUT_DOCS=0
WITHOUT_SRC=0
VERIFY_ONLY=0
MODIFY_PATH=1
TMP_BASE=""
RUSTUP_HOME_ARG="${RUSTUP_HOME:-$HOME/.rustup}"
CARGO_HOME_ARG="${CARGO_HOME:-$HOME/.cargo}"

usage() {
  cat <<EOF
Rust ${RUST_VERSION} (LLVM 23.1.5) Offline Installer for x86_64 Linux / SLES 15 SP7

Usage:
  $(basename "$0") [OPTIONS]

Options:
  --mode <standalone|rustup>  Install mode (default: standalone)
                              standalone: install directly into --prefix
                              rustup:     install offline rustup-init + register
                                          ${TOOLCHAIN_NAME} as default toolchain
  --prefix <DIR>              Installation prefix (standalone mode default:
                              \$HOME/.local/rust-${RUST_VERSION}, or /opt/rust-${RUST_VERSION} with --system)
  --system                    System-wide standalone install (/opt/rust-${RUST_VERSION})
  --rustup-home <DIR>         Override RUSTUP_HOME in rustup mode (default: \$HOME/.rustup)
  --cargo-home <DIR>          Override CARGO_HOME in rustup mode (default: \$HOME/.cargo)
  --without-docs              Skip rust-docs and rust-docs-json-preview (faster & smaller)
  --without-src               Skip rust-src standard library sources
  --no-modify-path            Do not modify ~/.bashrc or ~/.profile
  --tmpdir <DIR>              Temporary extraction directory (useful if /tmp is noexec or small)
  --verify-only               Verify SHA-256 checksums of all bundled components and exit
  -h, --help                  Show this help message

Examples:
  # Default standalone install for current user (~/.local/rust-${RUST_VERSION})
  bash install.sh

  # System-wide standalone install (/opt/rust-${RUST_VERSION})
  sudo bash install.sh --system --no-modify-path

  # Offline rustup install (~/.rustup + ~/.cargo, default toolchain ${RUST_VERSION})
  bash install.sh --mode rustup

  # Verify bundle integrity without installing
  bash install.sh --verify-only
EOF
}

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      [[ $# -ge 2 ]] || die "--mode requires an argument (standalone or rustup)"
      MODE="$2"; shift 2 ;;
    --prefix)
      [[ $# -ge 2 ]] || die "--prefix requires a directory path"
      PREFIX="$2"; shift 2 ;;
    --system)
      SYSTEM_INSTALL=1; shift ;;
    --rustup-home)
      [[ $# -ge 2 ]] || die "--rustup-home requires a directory path"
      RUSTUP_HOME_ARG="$2"; shift 2 ;;
    --cargo-home)
      [[ $# -ge 2 ]] || die "--cargo-home requires a directory path"
      CARGO_HOME_ARG="$2"; shift 2 ;;
    --without-docs)
      WITHOUT_DOCS=1; shift ;;
    --without-src)
      WITHOUT_SRC=1; shift ;;
    --no-modify-path)
      MODIFY_PATH=0; shift ;;
    --tmpdir)
      [[ $# -ge 2 ]] || die "--tmpdir requires a directory path"
      TMP_BASE="$2"; shift 2 ;;
    --verify-only)
      VERIFY_ONLY=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      die "Unknown option: $1 (use --help for usage)" ;;
  esac
done

case "$MODE" in
  standalone|rustup) ;;
  *) die "Invalid --mode '$MODE': expected 'standalone' or 'rustup'" ;;
esac

# Basic platform sanity check
ARCH="$(uname -m)"
if [[ "$ARCH" != "x86_64" ]]; then
  die "Unsupported architecture: ${ARCH} (this offline bundle is built for x86_64)"
fi

for cmd in tar xz sha256sum mktemp sh; do
  command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
done

[[ -d "$PACKAGES_DIR" ]] || die "Packages directory not found: $PACKAGES_DIR"
[[ -f "$CHECKSUM_FILE" ]] || die "Checksum file not found: $CHECKSUM_FILE"

log "Verifying SHA-256 checksums of bundled components..."
(
  cd "$SCRIPT_DIR"
  sha256sum -c "$CHECKSUM_FILE"
) || die "SHA-256 verification failed! Bundle may be corrupted."
log "All bundled component checksums verified successfully."

if [[ "$VERIFY_ONLY" -eq 1 ]]; then
  exit 0
fi

# Resolve installation target paths
if [[ "$MODE" == "standalone" ]]; then
  if [[ -z "$PREFIX" ]]; then
    if [[ "$SYSTEM_INSTALL" -eq 1 || "$(id -u)" -eq 0 ]]; then
      PREFIX="/opt/rust-${RUST_VERSION}"
    else
      PREFIX="${HOME}/.local/rust-${RUST_VERSION}"
    fi
  fi
  INSTALL_TARGET="$PREFIX"
else
  if [[ -n "$PREFIX" ]]; then
    warn "--prefix is ignored in --mode rustup; toolchain installs into \$RUSTUP_HOME/toolchains/${TOOLCHAIN_NAME}"
  fi
  INSTALL_TARGET="${RUSTUP_HOME_ARG}/toolchains/${TOOLCHAIN_NAME}"
fi

# Create temporary workspace (prefer bundle dir or explicit --tmpdir to avoid small/noexec /tmp)
if [[ -n "$TMP_BASE" ]]; then
  mkdir -p "$TMP_BASE"
  WORK_DIR="$(mktemp -d "${TMP_BASE%/}/rust-offline.XXXXXX")"
elif [[ -w "$SCRIPT_DIR" ]]; then
  WORK_DIR="$(mktemp -d "${SCRIPT_DIR}/.work.XXXXXX")"
else
  WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rust-offline.XXXXXX")"
fi

cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

RUST_TARBALL="${PACKAGES_DIR}/rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz"
SRC_TARBALL="${PACKAGES_DIR}/rust-src-${RUST_VERSION}.tar.xz"
RUSTUP_BIN="${PACKAGES_DIR}/rustup-init"

[[ -f "$RUST_TARBALL" ]] || die "Missing tarball: $RUST_TARBALL"
[[ -f "$SRC_TARBALL" ]] || die "Missing tarball: $SRC_TARBALL"

log "Mode           : ${MODE}"
log "Install target : ${INSTALL_TARGET}"
log "Temp directory : ${WORK_DIR}"

mkdir -p "$INSTALL_TARGET"

# Step 1: Extract and install main Rust 1.100.1 monolithic toolchain
# Includes: rustc (LLVM 23.1.5), cargo, rust-std, rustdoc, clippy, rustfmt,
# rust-analyzer, llvm-tools, rust-docs, rust-docs-json, llvm-bitcode-linker
log "Extracting rust-${RUST_VERSION}-${TARGET_TRIPLE}.tar.xz ..."
tar -xJf "$RUST_TARBALL" -C "$WORK_DIR"

MAIN_INSTALL_ARGS=("--prefix=${INSTALL_TARGET}" "--disable-ldconfig")
if [[ "$WITHOUT_DOCS" -eq 1 ]]; then
  MAIN_INSTALL_ARGS+=("--without=rust-docs,rust-docs-json-preview")
  log "Skipping rust-docs and rust-docs-json-preview (--without-docs)."
fi

log "Installing Rust ${RUST_VERSION} core toolchain + clippy + rustfmt + rust-analyzer + llvm-tools..."
sh "${WORK_DIR}/rust-${RUST_VERSION}-${TARGET_TRIPLE}/install.sh" "${MAIN_INSTALL_ARGS[@]}"

# Step 2: Install rust-src (standard library source for rust-analyzer / debugging / -Zbuild-std)
if [[ "$WITHOUT_SRC" -eq 0 ]]; then
  log "Extracting rust-src-${RUST_VERSION}.tar.xz ..."
  tar -xJf "$SRC_TARBALL" -C "$WORK_DIR"
  log "Installing rust-src..."
  sh "${WORK_DIR}/rust-src-${RUST_VERSION}/install.sh" "--prefix=${INSTALL_TARGET}" "--disable-ldconfig"
else
  log "Skipping rust-src (--without-src)."
fi

# Step 3: Mode-specific setup (standalone env.sh vs offline rustup)
ENV_FILE=""
if [[ "$MODE" == "standalone" ]]; then
  ENV_FILE="${INSTALL_TARGET}/env.sh"
  cat > "$ENV_FILE" <<EOF
# Rust ${RUST_VERSION} (LLVM 23.1.5) offline environment
export RUST_HOME="${INSTALL_TARGET}"
case ":\${PATH}:" in
  *:"${INSTALL_TARGET}/bin":*) ;;
  *) export PATH="${INSTALL_TARGET}/bin:\${PATH}" ;;
esac
case ":\${PATH}:" in
  *:"${INSTALL_TARGET}/lib/rustlib/${TARGET_TRIPLE}/bin":*) ;;
  *) export PATH="\${PATH}:${INSTALL_TARGET}/lib/rustlib/${TARGET_TRIPLE}/bin" ;;
esac
if [ -d "${INSTALL_TARGET}/lib/rustlib/src/rust/library" ]; then
  export RUST_SRC_PATH="${INSTALL_TARGET}/lib/rustlib/src/rust/library"
fi
EOF
  chmod 0644 "$ENV_FILE"
  log "Generated environment script: ${ENV_FILE}"
else
  [[ -f "$RUSTUP_BIN" ]] || die "Missing rustup-init binary: $RUSTUP_BIN"
  mkdir -p "$RUSTUP_HOME_ARG" "$CARGO_HOME_ARG"

  # Copy rustup-init to an executable location inside CARGO_HOME in case the bundle is on a noexec mount
  RUSTUP_RUNNER="${CARGO_HOME_ARG}/rustup-init.offline"
  cp -f "$RUSTUP_BIN" "$RUSTUP_RUNNER"
  chmod 0755 "$RUSTUP_RUNNER"

  log "Initializing offline rustup in RUSTUP_HOME=${RUSTUP_HOME_ARG}, CARGO_HOME=${CARGO_HOME_ARG} ..."
  RUSTUP_HOME="$RUSTUP_HOME_ARG" CARGO_HOME="$CARGO_HOME_ARG" \
    "$RUSTUP_RUNNER" -y --default-toolchain none --no-modify-path --profile minimal
  rm -f "$RUSTUP_RUNNER"

  log "Setting default rustup toolchain to ${TOOLCHAIN_NAME} (fully offline)..."
  RUSTUP_HOME="$RUSTUP_HOME_ARG" CARGO_HOME="$CARGO_HOME_ARG" \
    "${CARGO_HOME_ARG}/bin/rustup" default "${RUST_VERSION}"

  ENV_FILE="${CARGO_HOME_ARG}/env"
  # Also write a companion env-offline.sh that preserves custom RUSTUP_HOME / CARGO_HOME and llvm-tools
  cat > "${CARGO_HOME_ARG}/env-offline.sh" <<EOF
# Rust ${RUST_VERSION} (LLVM 23.1.5) offline rustup environment
export RUSTUP_HOME="${RUSTUP_HOME_ARG}"
export CARGO_HOME="${CARGO_HOME_ARG}"
case ":\${PATH}:" in
  *:"${CARGO_HOME_ARG}/bin":*) ;;
  *) export PATH="${CARGO_HOME_ARG}/bin:\${PATH}" ;;
esac
case ":\${PATH}:" in
  *:"${INSTALL_TARGET}/lib/rustlib/${TARGET_TRIPLE}/bin":*) ;;
  *) export PATH="\${PATH}:${INSTALL_TARGET}/lib/rustlib/${TARGET_TRIPLE}/bin" ;;
esac
if [ -d "${INSTALL_TARGET}/lib/rustlib/src/rust/library" ]; then
  export RUST_SRC_PATH="${INSTALL_TARGET}/lib/rustlib/src/rust/library"
fi
EOF
  chmod 0644 "${CARGO_HOME_ARG}/env-offline.sh"
  ENV_FILE="${CARGO_HOME_ARG}/env-offline.sh"
fi

# Optionally append source line to user's shell rc files
if [[ "$MODIFY_PATH" -eq 1 && "$SYSTEM_INSTALL" -eq 0 ]]; then
  SOURCE_LINE="[ -f \"${ENV_FILE}\" ] && . \"${ENV_FILE}\""
  for rc in "${HOME}/.bashrc" "${HOME}/.profile"; do
    if [[ -f "$rc" ]]; then
      if ! grep -Fq "${ENV_FILE}" "$rc" 2>/dev/null; then
        printf '\n# Added by Rust %s offline installer\n%s\n' "${RUST_VERSION}" "${SOURCE_LINE}" >> "$rc"
        log "Updated ${rc} to load ${ENV_FILE}"
      fi
    fi
  done
elif [[ "$SYSTEM_INSTALL" -eq 1 && -d /etc/profile.d && -w /etc/profile.d ]]; then
  cp -f "$ENV_FILE" "/etc/profile.d/rust-${RUST_VERSION}.sh"
  chmod 0644 "/etc/profile.d/rust-${RUST_VERSION}.sh"
  log "Installed system profile hook: /etc/profile.d/rust-${RUST_VERSION}.sh"
fi

# Check system C linker availability (SLES 15 SP7 needs gcc + glibc-devel to link binaries)
if ! command -v cc >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1; then
  warn "No system C compiler/linker ('cc' or 'gcc') found in PATH."
  warn "To link Rust binaries on SLES 15 SP7, ensure gcc and glibc-devel are installed from your SLES media:"
  warn "  sudo zypper install gcc glibc-devel"
fi

cat <<EOF

========================================================================
Rust ${RUST_VERSION} (LLVM 23.1.5) offline installation completed!
========================================================================
Activate in current shell:
  source "${ENV_FILE}"

Verify installation:
  bash "${SCRIPT_DIR}/verify.sh" --env "${ENV_FILE}"

Quick check:
  rustc -Vv
  cargo --version
  rust-analyzer --version
========================================================================
EOF

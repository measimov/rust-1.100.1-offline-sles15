#!/usr/bin/env bash
set -euo pipefail

# Uninstall script for Rust 1.100.1 offline installation (standalone or rustup mode)

RUST_VERSION="1.100.1"
TARGET_TRIPLE="x86_64-unknown-linux-gnu"
TOOLCHAIN_NAME="${RUST_VERSION}-${TARGET_TRIPLE}"

MODE="standalone"
PREFIX=""
SYSTEM_INSTALL=0
RUSTUP_HOME_ARG="${RUSTUP_HOME:-$HOME/.rustup}"
CARGO_HOME_ARG="${CARGO_HOME:-$HOME/.cargo}"
PURGE_RUSTUP=0

usage() {
  cat <<EOF
Uninstall Rust ${RUST_VERSION} offline toolchain.

Usage:
  $(basename "$0") [OPTIONS]

Options:
  --mode <standalone|rustup>  Installation mode used originally (default: standalone)
  --prefix <DIR>              Standalone install prefix (default: ~/.local/rust-${RUST_VERSION} or /opt/rust-${RUST_VERSION})
  --system                    Uninstall system-wide install (/opt/rust-${RUST_VERSION})
  --rustup-home <DIR>         Override RUSTUP_HOME (default: ~/.rustup)
  --cargo-home <DIR>          Override CARGO_HOME (default: ~/.cargo)
  --purge-rustup              In rustup mode, also run 'rustup self uninstall -y'
  -h, --help                  Show this help message
EOF
}

log()  { printf '[INFO] %s\n' "$*"; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode)
      [[ $# -ge 2 ]] || die "--mode requires an argument"
      MODE="$2"; shift 2 ;;
    --prefix)
      [[ $# -ge 2 ]] || die "--prefix requires a path"
      PREFIX="$2"; shift 2 ;;
    --system)
      SYSTEM_INSTALL=1; shift ;;
    --rustup-home)
      [[ $# -ge 2 ]] || die "--rustup-home requires a path"
      RUSTUP_HOME_ARG="$2"; shift 2 ;;
    --cargo-home)
      [[ $# -ge 2 ]] || die "--cargo-home requires a path"
      CARGO_HOME_ARG="$2"; shift 2 ;;
    --purge-rustup)
      PURGE_RUSTUP=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      die "Unknown option: $1" ;;
  esac
done

if [[ "$MODE" == "standalone" ]]; then
  if [[ -z "$PREFIX" ]]; then
    if [[ "$SYSTEM_INSTALL" -eq 1 || "$(id -u)" -eq 0 ]]; then
      PREFIX="/opt/rust-${RUST_VERSION}"
    else
      PREFIX="${HOME}/.local/rust-${RUST_VERSION}"
    fi
  fi

  UNINSTALL_SH="${PREFIX}/lib/rustlib/uninstall.sh"
  if [[ -f "$UNINSTALL_SH" ]]; then
    log "Running upstream uninstaller: ${UNINSTALL_SH}"
    sh "$UNINSTALL_SH"
  fi
  rm -f "${PREFIX}/env.sh"
  if [[ -d "$PREFIX" ]]; then
    rm -rf "$PREFIX"
    log "Removed directory: ${PREFIX}"
  else
    log "Prefix does not exist: ${PREFIX}"
  fi

  if [[ "$SYSTEM_INSTALL" -eq 1 && -f "/etc/profile.d/rust-${RUST_VERSION}.sh" ]]; then
    rm -f "/etc/profile.d/rust-${RUST_VERSION}.sh"
    log "Removed /etc/profile.d/rust-${RUST_VERSION}.sh"
  fi
elif [[ "$MODE" == "rustup" ]]; then
  if [[ -x "${CARGO_HOME_ARG}/bin/rustup" ]]; then
    log "Removing toolchain ${TOOLCHAIN_NAME} via rustup..."
    RUSTUP_HOME="$RUSTUP_HOME_ARG" CARGO_HOME="$CARGO_HOME_ARG" \
      "${CARGO_HOME_ARG}/bin/rustup" toolchain uninstall "${TOOLCHAIN_NAME}" || true
    if [[ "$PURGE_RUSTUP" -eq 1 ]]; then
      log "Purging rustup itself..."
      RUSTUP_HOME="$RUSTUP_HOME_ARG" CARGO_HOME="$CARGO_HOME_ARG" \
        "${CARGO_HOME_ARG}/bin/rustup" self uninstall -y || true
      rm -f "${CARGO_HOME_ARG}/env-offline.sh"
    fi
  else
    rm -rf "${RUSTUP_HOME_ARG}/toolchains/${TOOLCHAIN_NAME}"
    log "Removed ${RUSTUP_HOME_ARG}/toolchains/${TOOLCHAIN_NAME}"
  fi
else
  die "Invalid --mode: $MODE"
fi

log "Uninstall complete. Remember to remove any rust-${RUST_VERSION} lines from ~/.bashrc or ~/.profile if present."

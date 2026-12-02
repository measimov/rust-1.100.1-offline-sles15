#!/usr/bin/env bash
set -euo pipefail

# Offline Cargo Crates Installer for Rust 1.100.1 (x86_64 SLES 15 SP7)
# Installs vendored crates directory and configures ~/.cargo/config.toml for offline builds.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
VENDOR_SRC="${SCRIPT_DIR}/vendor"
INDEX_SRC="${SCRIPT_DIR}/CRATES_INDEX.txt"

DEST=""
SYSTEM_INSTALL=0
CARGO_HOME_ARG="${CARGO_HOME:-$HOME/.cargo}"
CONFIG_ONLY=0
NO_CONFIG=0
VERIFY_ONLY=0

MARKER_BEGIN="# >>> rust-1.100.1-offline-crates >>>"
MARKER_END="# <<< rust-1.100.1-offline-crates <<<"

usage() {
  cat <<EOF
Offline Cargo Crates Installer (Rust 1.100.1 / x86_64 SLES 15 SP7)

Usage:
  $(basename "$0") [OPTIONS]

Options:
  --dest <DIR>         Destination directory for vendored crates
                       (default: \$CARGO_HOME/offline-vendor, or /opt/rust-crates-vendor with --system)
  --system             Install shared vendor directory to /opt/rust-crates-vendor (implies --no-config)
  --cargo-home <DIR>   Target CARGO_HOME whose config.toml will be updated (default: \$HOME/.cargo)
  --config-only        Only write Cargo config.toml pointing to --dest (skip copying crates)
  --no-config          Install crates to --dest without modifying config.toml
  --verify-only        Verify vendored crates count and checksum files, then exit
  -h, --help           Show this help message

Examples:
  # Default per-user install (~/.cargo/offline-vendor + ~/.cargo/config.toml)
  bash install-crates.sh

  # System-wide shared vendor (/opt/rust-crates-vendor), then per-user activation
  sudo bash install-crates.sh --system
  bash install-crates.sh --config-only --dest /opt/rust-crates-vendor

  # Custom CARGO_HOME (e.g. matching --mode rustup --cargo-home /data/cargo)
  bash install-crates.sh --cargo-home /data/cargo
EOF
}

log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dest)
      [[ $# -ge 2 ]] || die "--dest requires a directory path"
      DEST="$2"; shift 2 ;;
    --system)
      SYSTEM_INSTALL=1; NO_CONFIG=1; shift ;;
    --cargo-home)
      [[ $# -ge 2 ]] || die "--cargo-home requires a directory path"
      CARGO_HOME_ARG="$2"; shift 2 ;;
    --config-only)
      CONFIG_ONLY=1; shift ;;
    --no-config)
      NO_CONFIG=1; shift ;;
    --verify-only)
      VERIFY_ONLY=1; shift ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      die "Unknown option: $1 (use --help for usage)" ;;
  esac
done

if [[ -z "$DEST" ]]; then
  if [[ "$SYSTEM_INSTALL" -eq 1 ]]; then
    DEST="/opt/rust-crates-vendor"
  else
    DEST="${CARGO_HOME_ARG}/offline-vendor"
  fi
fi

# Normalize destination to absolute path if relative
case "$DEST" in
  /*) ;;
  *) DEST="$(pwd)/${DEST}" ;;
esac

if [[ "$CONFIG_ONLY" -eq 0 ]]; then
  [[ -d "$VENDOR_SRC" ]] || die "Vendor directory not found: $VENDOR_SRC"
  CRATE_COUNT="$(find "$VENDOR_SRC" -mindepth 1 -maxdepth 1 -type d | wc -l)"
  CHECKSUM_COUNT="$(find "$VENDOR_SRC" -mindepth 2 -maxdepth 2 -name '.cargo-checksum.json' | wc -l)"
  log "Bundled crates detected: ${CRATE_COUNT} packages (${CHECKSUM_COUNT} checksum manifests)"
  if [[ "$CRATE_COUNT" -eq 0 || "$CRATE_COUNT" -ne "$CHECKSUM_COUNT" ]]; then
    die "Vendor integrity check failed: ${CRATE_COUNT} dirs vs ${CHECKSUM_COUNT} .cargo-checksum.json files"
  fi
  if [[ "$VERIFY_ONLY" -eq 1 ]]; then
    log "Vendor directory integrity verified successfully."
    exit 0
  fi

  log "Installing ${CRATE_COUNT} vendored crate packages into ${DEST} ..."
  mkdir -p "$(dirname "$DEST")"
  TMP_DEST="${DEST}.installing.$$"
  rm -rf "$TMP_DEST"
  cp -a "$VENDOR_SRC" "$TMP_DEST"
  if [[ "$SYSTEM_INSTALL" -eq 1 ]]; then
    chmod -R a+rX "$TMP_DEST"
  fi
  rm -rf "$DEST"
  mv "$TMP_DEST" "$DEST"
  log "Vendored crates installed to: ${DEST}"

  if [[ -f "$INDEX_SRC" ]]; then
    INDEX_DEST="${DEST}.index.txt"
    cp -f "$INDEX_SRC" "$INDEX_DEST"
    [[ "$SYSTEM_INSTALL" -eq 1 ]] && chmod 0644 "$INDEX_DEST"
    log "Installed crate version index: ${INDEX_DEST}"
  fi
else
  [[ -d "$DEST" ]] || die "--config-only specified, but vendor directory does not exist: $DEST"
fi

write_config_block() {
  cat <<EOF
${MARKER_BEGIN}
[net]
offline = true

[source.crates-io]
replace-with = "offline-vendor"

[source.offline-vendor]
directory = "${DEST}"
${MARKER_END}
EOF
}

if [[ "$NO_CONFIG" -eq 0 ]]; then
  mkdir -p "$CARGO_HOME_ARG"
  CFG_FILE="${CARGO_HOME_ARG}/config.toml"

  if [[ -f "$CFG_FILE" ]]; then
    BACKUP="${CFG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
    cp -f "$CFG_FILE" "$BACKUP"
    log "Backed up existing Cargo config to: ${BACKUP}"

    if grep -Fq "$MARKER_BEGIN" "$CFG_FILE"; then
      TMP_CFG="${CFG_FILE}.tmp.$$"
      awk -v b="$MARKER_BEGIN" -v e="$MARKER_END" '
        $0 == b { skip=1; next }
        $0 == e { skip=0; next }
        !skip { print }
      ' "$CFG_FILE" > "$TMP_CFG"
      printf '\n' >> "$TMP_CFG"
      write_config_block >> "$TMP_CFG"
      mv "$TMP_CFG" "$CFG_FILE"
      log "Updated managed offline-vendor section in ${CFG_FILE}"
    elif grep -Eq '^[[:space:]]*\[source\.crates-io\]' "$CFG_FILE"; then
      ALT_CFG="${CARGO_HOME_ARG}/config.offline-crates.toml"
      write_config_block > "$ALT_CFG"
      warn "Existing [source.crates-io] section detected in ${CFG_FILE}; not overwritten."
      warn "Wrote standalone offline config snippet to: ${ALT_CFG}"
      warn "Please merge it manually into ${CFG_FILE}."
    else
      printf '\n' >> "$CFG_FILE"
      write_config_block >> "$CFG_FILE"
      log "Appended offline-vendor configuration to ${CFG_FILE}"
    fi
  else
    write_config_block > "$CFG_FILE"
    log "Created Cargo offline configuration: ${CFG_FILE}"
  fi
else
  log "Skipping Cargo config modification (--no-config / --system)."
  printf '\nAdd the following to each user'\''s ~/.cargo/config.toml (or run: bash install-crates.sh --config-only --dest "%s"):\n\n' "$DEST"
  write_config_block
fi

cat <<EOF

========================================================================
Offline Cargo crates setup completed!
========================================================================
Vendor directory : ${DEST}
Crate index      : ${DEST}.index.txt
Cargo config     : ${CARGO_HOME_ARG}/config.toml

Usage in any new offline Rust project:
  cargo new demo && cd demo
  # Add dependencies (check ${DEST}.index.txt for exact bundled versions)
  cargo build --offline

Verify offline crates now:
  bash "${SCRIPT_DIR}/verify-crates.sh"
========================================================================
EOF

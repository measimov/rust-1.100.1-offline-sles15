#!/usr/bin/env bash
set -euo pipefail

# Reproducible build script for the Rust 1.100.1 Common Third-Party Crates offline bundle.

RUST_VERSION="1.100.1"
BUNDLE_NAME="rust-${RUST_VERSION}-common-crates-offline"

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SEED_DIR="${REPO_ROOT}/crates-seed"
VENDOR_DIR="${VENDOR_DIR:-${REPO_ROOT}/build/vendor}"
OUT_DIR="${OUT_DIR:-${REPO_ROOT}/dist}"
STAGE_DIR="${REPO_ROOT}/build/stage/${BUNDLE_NAME}"

log() { printf '[CRATES-BUILD] %s\n' "$*"; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[[ -f "${SEED_DIR}/Cargo.toml" ]] || die "Missing ${SEED_DIR}/Cargo.toml"

if [[ ! -d "$VENDOR_DIR" ]]; then
  command -v cargo >/dev/null 2>&1 || die "cargo not found in PATH"
  log "Vendoring crates from ${SEED_DIR} into ${VENDOR_DIR} ..."
  mkdir -p "$(dirname "$VENDOR_DIR")"
  (
    cd "$SEED_DIR"
    SYNC_ARGS=()
    if [[ -f compat-sqlite/Cargo.toml ]]; then
      SYNC_ARGS+=(--sync compat-sqlite/Cargo.toml)
    fi
    if [[ -f Cargo.lock ]]; then
      cargo vendor --locked --versioned-dirs "${SYNC_ARGS[@]}" "$VENDOR_DIR" >/dev/null
    else
      cargo vendor --versioned-dirs "${SYNC_ARGS[@]}" "$VENDOR_DIR" >/dev/null
    fi
  )
else
  log "Reusing existing vendor directory: ${VENDOR_DIR}"
fi

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$OUT_DIR"

log "Staging vendor tree, scripts, lockfile, and crate index..."
cp -a "$VENDOR_DIR" "${STAGE_DIR}/vendor"
cp -f "${REPO_ROOT}/scripts/install-crates.sh" "${STAGE_DIR}/install-crates.sh"
cp -f "${REPO_ROOT}/scripts/verify-crates.sh" "${STAGE_DIR}/verify-crates.sh"
cp -f "${SEED_DIR}/Cargo.toml" "${STAGE_DIR}/seed-Cargo.toml"
[[ -f "${SEED_DIR}/Cargo.lock" ]] && cp -f "${SEED_DIR}/Cargo.lock" "${STAGE_DIR}/seed-Cargo.lock"
cp -f "${REPO_ROOT}/LICENSE" "${STAGE_DIR}/LICENSE"
chmod 0755 "${STAGE_DIR}/install-crates.sh" "${STAGE_DIR}/verify-crates.sh"

# Generate sorted human-readable crate version index from vendor directory
python3 - "$STAGE_DIR/vendor" "$STAGE_DIR/CRATES_INDEX.txt" "$REPO_ROOT/manifest/CRATES_INDEX.txt" <<'PYEOF'
import os, re, sys

vendor_dir, out1, out2 = sys.argv[1], sys.argv[2], sys.argv[3]
entries = []
for d in sorted(os.listdir(vendor_dir)):
    toml_path = os.path.join(vendor_dir, d, "Cargo.toml")
    if not os.path.isfile(toml_path):
        continue
    name = ver = None
    in_pkg = False
    with open(toml_path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if s.startswith("["):
                in_pkg = (s == "[package]")
                continue
            if in_pkg:
                m = re.match(r'^name\s*=\s*"([^"]+)"', s)
                if m and name is None:
                    name = m.group(1)
                m = re.match(r'^version\s*=\s*"([^"]+)"', s)
                if m and ver is None:
                    ver = m.group(1)
            if name and ver:
                break
    if name and ver:
        entries.append((name, ver, d))

entries.sort(key=lambda x: (x[0].lower(), x[1]))
header = [
    "# Offline Vendored Crates Index (Rust 1.100.1 / x86_64 SLES 15 SP7)",
    f"# Total vendored crate packages: {len(entries)}",
    "# Format: <crate_name> = \"<version>\"   # vendor/<dir>",
    "",
]
lines = header + [f'{n} = "{v}"' for n, v, _ in entries]
content = "\n".join(lines) + "\n"
for outp in (out1, out2):
    os.makedirs(os.path.dirname(outp), exist_ok=True)
    with open(outp, "w", encoding="utf-8") as f:
        f.write(content)
print(f"Generated crate index with {len(entries)} vendored packages.")
PYEOF

ARCHIVE_PATH="${OUT_DIR}/${BUNDLE_NAME}.tar.xz"
log "Compressing ${ARCHIVE_PATH} (xz -6 -T0)..."
tar -C "$(dirname "$STAGE_DIR")" -cf - "$BUNDLE_NAME" | xz -6 -T0 > "$ARCHIVE_PATH"

(
  cd "$OUT_DIR"
  sha256sum *.tar.xz > SHA256SUMS
)

log "Done!"
ls -lh "$ARCHIVE_PATH" "${OUT_DIR}/SHA256SUMS"
cat "${OUT_DIR}/SHA256SUMS"

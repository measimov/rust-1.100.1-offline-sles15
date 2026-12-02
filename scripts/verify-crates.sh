#!/usr/bin/env bash
set -euo pipefail

# Post-install verification for the Rust 1.100.1 offline crates bundle.
# Creates a fresh project WITHOUT Cargo.lock and compiles/runs offline against the local vendor source.

ENV_FILE=""
CARGO_HOME_ARG="${CARGO_HOME:-$HOME/.cargo}"
FULL_TEST=0
TMP_BASE=""

usage() {
  cat <<EOF
Verify offline Cargo crates resolution and compilation (zero network).

Usage:
  $(basename "$0") [OPTIONS]

Options:
  --env <FILE>         Source Rust toolchain env script first (e.g. ~/.local/rust-1.100.1/env.sh)
  --cargo-home <DIR>   Override CARGO_HOME containing config.toml (default: \$HOME/.cargo)
  --full               Also compile heavier crates across all 5 domains (tokio, axum, rusqlite, ndarray, tracing)
  --tmpdir <DIR>       Temporary workspace directory
  -h, --help           Show this help message
EOF
}

log()  { printf '[PASS] %s\n' "$*"; }
info() { printf '[INFO] %s\n' "$*"; }
die()  { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)
      [[ $# -ge 2 ]] || die "--env requires a file path"
      ENV_FILE="$2"; shift 2 ;;
    --cargo-home)
      [[ $# -ge 2 ]] || die "--cargo-home requires a directory path"
      CARGO_HOME_ARG="$2"; shift 2 ;;
    --full)
      FULL_TEST=1; shift ;;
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

export CARGO_HOME="$CARGO_HOME_ARG"

command -v cargo >/dev/null 2>&1 || die "cargo not found in PATH (pass --env <env.sh>)"
command -v rustc >/dev/null 2>&1 || die "rustc not found in PATH"
[[ -f "${CARGO_HOME}/config.toml" ]] || die "Cargo config not found: ${CARGO_HOME}/config.toml (run install-crates.sh first)"

info "Using $(rustc --version)"
info "Using CARGO_HOME=${CARGO_HOME}"

if [[ -n "$TMP_BASE" ]]; then
  mkdir -p "$TMP_BASE"
  WORK_DIR="$(mktemp -d "${TMP_BASE%/}/crates-verify.XXXXXX")"
else
  WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/crates-verify.XXXXXX")"
fi
trap 'rm -rf "$WORK_DIR"' EXIT

PROJ="${WORK_DIR}/offline_crates_smoke"
mkdir -p "${PROJ}/src"

if [[ "$FULL_TEST" -eq 0 ]]; then
  info "Running quick offline smoke build (serde, serde_json, anyhow, thiserror, regex, csv, uuid)..."
  cat > "${PROJ}/Cargo.toml" <<'EOF'
[package]
name = "offline_crates_smoke"
version = "0.1.0"
edition = "2024"

[dependencies]
anyhow = "1"
csv = "1"
regex = "1"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
thiserror = "2"
uuid = { version = "1", features = ["v4", "serde"] }

[dev-dependencies]
pretty_assertions = "1"
EOF

  cat > "${PROJ}/src/main.rs" <<'EOF'
use anyhow::Result;
use regex::Regex;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use uuid::Uuid;

#[derive(Debug, Error)]
enum DemoError {
    #[error("unexpected empty input")]
    Empty,
}

#[derive(Debug, Serialize, Deserialize, PartialEq, Eq)]
struct Record {
    id: Uuid,
    name: String,
    count: u32,
}

fn run() -> Result<String> {
    let rec = Record {
        id: Uuid::new_v4(),
        name: "sles15sp7-offline".to_string(),
        count: 42,
    };
    let json = serde_json::to_string(&rec)?;
    let decoded: Record = serde_json::from_str(&json)?;
    assert_eq!(rec, decoded);

    let re = Regex::new(r"^sles15sp7-[a-z]+$")?;
    if !re.is_match(&decoded.name) {
        return Err(DemoError::Empty.into());
    }

    let mut rdr = csv::Reader::from_reader("k,v\nrust,1.100.1\n".as_bytes());
    let row = rdr.records().next().transpose()?.unwrap();
    Ok(format!("OK {}={} count={}", &row[0], &row[1], decoded.count))
}

fn main() -> Result<()> {
    println!("{}", run()?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use pretty_assertions::assert_eq;

    #[test]
    fn smoke() {
        assert_eq!(run().unwrap(), "OK rust=1.100.1 count=42");
    }
}
EOF
else
  info "Running FULL 5-domain offline build (serde, tokio, clap, tracing, axum, rusqlite[bundled], ndarray, csv, pretty_assertions)..."
  cat > "${PROJ}/Cargo.toml" <<'EOF'
[package]
name = "offline_crates_smoke"
version = "0.1.0"
edition = "2024"

[dependencies]
anyhow = "1"
axum = "0.8"
chrono = { version = "0.4", features = ["serde"] }
clap = { version = "4", features = ["derive"] }
csv = "1"
ndarray = "0.17"
rayon = "1"
regex = "1"
rusqlite = { version = "0.43", features = ["bundled"] }
serde = { version = "1", features = ["derive"] }
serde_json = "1"
thiserror = "2"
tokio = { version = "1", features = ["full"] }
tracing = "0.1"
uuid = { version = "1", features = ["v4", "serde"] }

[dev-dependencies]
pretty_assertions = "1"
EOF

  cat > "${PROJ}/src/main.rs" <<'EOF'
use anyhow::Result;
use axum::{Router, routing::get};
use chrono::Utc;
use clap::Parser;
use ndarray::array;
use rayon::prelude::*;
use regex::Regex;
use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use tracing::info;
use uuid::Uuid;

#[derive(Debug, Error)]
enum SmokeError {
    #[error("invalid target name: {0}")]
    InvalidTarget(String),
}

#[derive(Parser)]
struct Cli {
    #[arg(default_value = "sles15sp7")]
    target: String,
}

#[derive(Debug, Serialize, Deserialize, PartialEq)]
struct Payload {
    id: Uuid,
    target: String,
    timestamp: String,
    sum: i64,
}

async fn run_all() -> Result<String> {
    let cli = Cli::try_parse_from(["smoke", "sles15sp7"])?;
    let re = Regex::new(r"^[a-z0-9_-]+$")?;
    if !re.is_match(&cli.target) {
        return Err(SmokeError::InvalidTarget(cli.target).into());
    }
    info!(target = %cli.target, "running 5-domain offline check");

    let _app: Router = Router::new().route("/health", get(|| async { "ok" }));

    // CSV parsing test
    let mut rdr = csv::Reader::from_reader("v\n10\n32\n".as_bytes());
    let csv_vals: Vec<i64> = rdr
        .records()
        .map(|r| r.unwrap()[0].parse::<i64>().unwrap())
        .collect();

    // SQLite bundled in-memory DB test
    let conn = Connection::open_in_memory()?;
    conn.execute("CREATE TABLE t (v INTEGER NOT NULL)", [])?;
    for v in &csv_vals {
        conn.execute("INSERT INTO t (v) VALUES (?1)", [v])?;
    }
    let db_sum: i64 = conn.query_row("SELECT SUM(v) FROM t", [], |r| r.get(0))?;

    // ndarray + rayon test
    let arr = array![1i64, 2, 3, 4];
    let par_sum: i64 = (1i64..=4).into_par_iter().sum();
    assert_eq!(arr.sum(), par_sum);

    let p = Payload {
        id: Uuid::new_v4(),
        target: cli.target,
        timestamp: Utc::now().to_rfc3339(),
        sum: db_sum + par_sum,
    };
    let s = serde_json::to_string(&p)?;
    let p2: Payload = serde_json::from_str(&s)?;
    assert_eq!(p, p2);
    Ok(format!("ALL-5-DOMAINS-OK sum={}", p2.sum))
}

#[tokio::main]
async fn main() -> Result<()> {
    println!("{}", run_all().await?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use pretty_assertions::assert_eq;

    #[tokio::test]
    async fn full_five_domain_test() {
        assert_eq!(run_all().await.unwrap(), "ALL-5-DOMAINS-OK sum=52");
    }
}
EOF
fi

(
  cd "$PROJ"
  cargo test --offline
  OUT="$(cargo run --offline --quiet)"
  log "Offline build & run output: ${OUT}"
)

printf '\nOffline crates verification passed!\n'

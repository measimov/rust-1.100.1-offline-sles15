# Rust 1.100.1 (LLVM 23.1.5) 离线安装包 — x86_64 SLES 15 SP7

面向 **完全离线（Air-Gapped）环境** 的 Rust 完整开发工具链离线安装包，专为 **x86_64 SLES 15 SP7（glibc 2.38）** 构建与验证。所有二进制组件均取自 Rust 官方发布源（`static.rust-lang.org`），未经修改，附带完整 SHA-256 校验、一键安装/校验/卸载脚本，并同时支持 **独立前缀安装** 与 **离线 `rustup` 模式**。

## 目标平台与工具链规格

| 项目 | 规格 |
| :--- | :--- |
| 目标系统 | SUSE Linux Enterprise Server (SLES) 15 SP7 (`x86_64`) |
| 目标 glibc | `glibc 2.38`（全部内置 ELF 实测最高仅依赖 **`GLIBC_2.17`**，无 `GLIBCXX` 依赖） |
| Target Triple | `x86_64-unknown-linux-gnu` |
| Rust 版本 | `rustc 1.100.1 (20ddd0171 2026-11-25)`（发布日期 `2026-11-27`） |
| 内置 LLVM 后端 | **`LLVM 23.1.5`**（`libLLVM.so.23.1-rust-1.100.1-stable`） |
| Cargo / Clippy / Rustfmt | `cargo 1.100.1` / `clippy 0.1.100` / `rustfmt 1.11.0-stable` |
| IDE 与源码支持 | `rust-analyzer 1.100.1` + `rust-src 1.100.1`（标准库源码） |
| LLVM 工具集 | `llvm-tools-preview`（`llvm-objdump`、`llvm-cov`、`llvm-profdata`、`llvm-strip`、`llvm-nm`、`llvm-ar`、`llvm-readobj`、`llvm-size`、`llc`、`opt` 等） |
| 文档与调试脚本 | `rust-docs`、`rust-docs-json-preview`、`rustdoc`、`rust-gdb`、`rust-lldb` |
| 可选离线 rustup | `rustup-init 1.29.3 (edbc831ce 2026-11-02)` |

---

## 一、获取离线安装包（GitHub Releases）

前往本仓库的 **[Releases 页面](https://github.com/measimov/rust-1.100.1-offline-sles15/releases)**，下载以下附件并传入离线机器：

- `rust-1.100.1-llvm-23.1.5-x86_64-sles15sp7-offline.tar.xz`（约 213.4 MiB，单文件完整 Rust 工具链离线包）
- `rust-1.100.1-common-crates-offline.tar.xz`（约 89 MiB，**915 个** 5 大领域常用第三方 crate 离线 vendor 套件）
- `SHA256SUMS`（安装包整体校验文件）
- `MANIFEST.txt` / `CRATES_INDEX.txt`（工具链审计清单与全量离线 crate 版本索引）

在离线机器上先校验文件完整性再解压（如仅下载了其中一个包，可加 `--ignore-missing`）：

```bash
sha256sum -c --ignore-missing SHA256SUMS
tar -xJf rust-1.100.1-llvm-23.1.5-x86_64-sles15sp7-offline.tar.xz
cd rust-1.100.1-llvm-23.1.5-x86_64-sles15sp7-offline
```

---

## 二、离线安装方式

`install.sh` 会在安装前自动校验全部内置组件的 SHA-256，全程**零网络请求**。

### 方式 A：独立前缀安装（默认，推荐）

直接安装到单个目录，不依赖 rustup 代理，最简洁稳妥：

```bash
# 当前用户安装（默认安装到 ~/.local/rust-1.100.1，自动写入 ~/.bashrc / ~/.profile）
bash install.sh

# 立即在当前终端生效
source ~/.local/rust-1.100.1/env.sh
```

如果需要系统级多用户共享安装（`/opt/rust-1.100.1`）：

```bash
sudo bash install.sh --system
source /opt/rust-1.100.1/env.sh
```

### 方式 B：离线 `rustup` 模式

如果项目使用了 `rust-toolchain.toml`（如 `channel = "1.100.1"`）或习惯使用 `rustup` / `cargo +1.100.1`：

```bash
# 完全离线初始化 rustup 1.29.3，并将 1.100.1-x86_64-unknown-linux-gnu 设为默认工具链
bash install.sh --mode rustup

# 立即生效
source ~/.cargo/env-offline.sh
```

支持自定义 `RUSTUP_HOME` 和 `CARGO_HOME`：

```bash
bash install.sh --mode rustup --rustup-home /data/rustup --cargo-home /data/cargo
```

### 常用可选参数

| 参数 | 说明 |
| :--- | :--- |
| `--prefix <DIR>` | 指定独立安装目录（仅 standalone 模式） |
| `--system` | 安装到 `/opt/rust-1.100.1`，若 `/etc/profile.d` 可写则自动注册全局环境脚本 |
| `--without-docs` | 跳过 `rust-docs` 与 `rust-docs-json-preview`（解压与安装更快、磁盘占用显著减少） |
| `--without-src` | 跳过 `rust-src` 标准库源码 |
| `--no-modify-path` | 不自动修改 `~/.bashrc` / `~/.profile` |
| `--tmpdir <DIR>` | 指定临时解压目录（若企业安全加固导致 `/tmp` 为 `noexec` 或空间不足，推荐指向有空间的目录） |
| `--verify-only` | 仅校验包内各组件 SHA-256，不执行安装 |

---

## 三、安装后一键验证

安装完成后，直接运行附带的验证脚本（会检查 `rustc -Vv`、`LLVM 23.1.5`、`cargo`、`clippy`、`rustfmt`、`rust-analyzer`、`rust-src`、`llvm-tools`，并在离线状态下实际编译、测试并运行一个 Rust 2024 示例程序）：

```bash
# 独立安装模式
bash verify.sh --env ~/.local/rust-1.100.1/env.sh

# 离线 rustup 模式
bash verify.sh --env ~/.cargo/env-offline.sh
```

预期关键输出：

```text
rustc 1.100.1 (20ddd0171 2026-11-25)
binary: rustc
commit-hash: 20ddd01716a87c0fcf06ae4752d85a4abc15bcdf
commit-date: 2026-11-25
host: x86_64-unknown-linux-gnu
release: 1.100.1
LLVM version: 23.1.5
```

---

## 四、SLES 15 SP7 离线环境注意事项

1. **系统 C 链接器前置依赖（用于链接编译产物）**
   - Rust 工具链本身仅依赖基础系统库（`glibc >= 2.17`、`libgcc_s.so.1`、`libz.so.1`），SLES 15 SP7 默认已满足；
   - 但使用 `cargo build` 链接最终 ELF 可执行文件时，仍需要系统存在 `cc`/`gcc` 驱动与 C 启动文件（`crt1.o` / `libc.so`）。若离线机精简安装未带开发包，请通过 SLES 15 SP7 离线镜像安装：
     ```bash
     sudo zypper install gcc glibc-devel
     ```
2. **IDE / `rust-analyzer` 离线配置**
   - `env.sh` 与 `env-offline.sh` 已自动导出 `RUST_SRC_PATH`，`rust-analyzer` 可直接离线跳转标准库源码；
   - 若使用 VS Code Remote-SSH，将 `rust-analyzer.server.path` 指向安装后的 `rust-analyzer` 路径（如 `~/.local/rust-1.100.1/bin/rust-analyzer` 或 `~/.cargo/bin/rust-analyzer`）即可避免插件联网下载。
3. **常用第三方 Crate 离线套件（915 个包，覆盖 5 大领域）**
   - 直接下载 Release 中的 `rust-1.100.1-common-crates-offline.tar.xz` 并解压安装，即可让任意新建 Rust 项目**无需联网、无需提前准备 `Cargo.lock`**，直接运行 `cargo build --offline` / `cargo test --offline`：
     ```bash
     tar -xJf rust-1.100.1-common-crates-offline.tar.xz
     cd rust-1.100.1-common-crates-offline

     # 当前用户安装（默认装到 ~/.cargo/offline-vendor 并自动配置 ~/.cargo/config.toml）
     bash install-crates.sh

     # 或系统级多用户共享安装（装到 /opt/rust-crates-vendor，各用户再执行 --config-only）
     sudo bash install-crates.sh --system
     bash install-crates.sh --config-only --dest /opt/rust-crates-vendor

     # 断网新建项目端到端编译验证（加 --full 可一次编译 5 大领域代表 crate）
     bash verify-crates.sh --env ~/.local/rust-1.100.1/env.sh
     bash verify-crates.sh --full --env ~/.local/rust-1.100.1/env.sh
     ```
   - **涵盖 5 大领域（共 205 个精选顶层 crate，含传递依赖共 915 个包）**：
     - **通用基础**：`serde` / `serde_json` / `toml` / `serde_yaml` / `config` / `figment`、`tokio` / `futures` / `rayon` / `crossbeam` / `parking_lot` / `dashmap` / `moka`、`clap` / `indicatif` / `dialoguer` / `tabled`、`anyhow` / `thiserror (1 & 2)` / `eyre` / `miette`、`tracing` / `tracing-subscriber` / `log` / `env_logger`、`regex` / `chrono` / `time` / `jiff` / `rand (0.8 & 0.9 & 0.10)` / `uuid` / `itertools` / `bytes`、`flate2` / `tar` / `zip` / `zstd` / `lz4_flex`、`sha2` / `blake3` / `aes-gcm` / `ed25519-dalek` / `jsonwebtoken`、`nix` / `rustix` / `libc` / `sysinfo` / `tempfile` / `walkdir` 等
     - **Web / HTTP / RPC**：`axum` / `axum-extra`、`hyper` / `tower` / `tower-http`、`reqwest (0.12 & 0.13, rustls)` / `ureq`、`rustls (ring)` / `tokio-rustls`、`tokio-tungstenite`、`tonic` / `tonic-prost` / `prost` / `hickory-resolver` / `url` / `http` / `validator`
     - **数据库与缓存**：`sqlx (postgres/mysql/sqlite + rustls-ring)`、`rusqlite (0.40 & 0.43, bundled)`、`redis`、`deadpool` / `deadpool-postgres` / `deadpool-redis` / `deadpool-sqlite`、`tokio-postgres`、`r2d2` / `r2d2_sqlite`、`sea-query`、`redb`
     - **数据处理与解析**：`csv`、`nom` / `winnow` / `pest` / `chumsky`、`ndarray` / `nalgebra` / `statrs` / `petgraph`、`bincode (1 & 2 & 3)` / `rmp-serde` / `postcard` / `ciborium`、`quick-xml` / `roxmltree` / `scraper`、`calamine` / `rust_xlsxwriter`、`image`、`arrow` / `parquet`
     - **测试 / 基准 / 过程宏**：`syn (2 & 3)` / `quote` / `proc-macro2` / `darling`、`criterion`、`proptest` / `quickcheck`、`pretty_assertions` / `rstest` / `mockall` / `wiremock` / `assert_cmd` / `predicates` / `insta` / `fake` / `serial_test` / `test-log`
   - 完整 915 个离线 crate 精确版本号索引见 [manifest/CRATES_INDEX.txt](manifest/CRATES_INDEX.txt)（安装后亦保存在 `~/.cargo/offline-vendor.index.txt`，离线开发时可直接 `grep` 查询可用版本）。
   - 若某项目需要本套件之外的额外 crate，可在联网机执行 `cargo vendor` 后补充带入离线机。
4. **二进制兼容性审计结果**
   - 详见 [manifest/MANIFEST.txt](manifest/MANIFEST.txt)（使用 [scripts/audit-elf.py](scripts/audit-elf.py) 对包内全部 37 个 ELF 逐一扫描，最高 `GLIBC_2.17 <= 2.38`，无 `libstdc++` 版本依赖）。

---

## 五、卸载

```bash
# 独立安装模式
bash uninstall.sh
# 或指定目录 / 系统级
bash uninstall.sh --prefix /your/custom/prefix
sudo bash uninstall.sh --system

# 离线 rustup 模式（仅卸载 1.100.1 工具链）
bash uninstall.sh --mode rustup
# 若连同 rustup 一并卸载
bash uninstall.sh --mode rustup --purge-rustup
```

---

## 六、可复现构建（在线机器）

本仓库仅托管脚本、种子依赖清单与审计文件（不含大体积二进制），可在任意联网 Linux 机器上复现构建完整离线包：

```bash
# 1. 构建 Rust 1.100.1 工具链离线包
bash scripts/build-bundle.sh

# 2. 构建 5 大领域常用第三方 crate 离线包（使用 crates-seed/Cargo.toml + Cargo.lock）
bash scripts/build-crates-bundle.sh
```

脚本会按固定校验值生成 `dist/` 下的 `.tar.xz` 离线包及 `SHA256SUMS`。

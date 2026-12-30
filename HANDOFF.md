# NASTRAN-95 (64-Bit Linux Port & Self-Tuning Runner) — Maintainer Handoff

## Overview
**NASTRAN-95** is the NASA COSMIC **NASTRAN-95** finite-element solver ported to **64-bit x86_64 Linux** (`gfortran` / GNU Autotools) with build-time host memory auto-sizing, automatic 50/50 Open Core & In-Memory Database partitioning, a built-in `--rebuild` cycle, and a post-run telemetry advisor.

- **Verification Status**: `130 PASS, 0 FAIL, 2 SKIP` across all 132 demonstration and multi-step checkpoint/restart decks (`./run_tests.sh`).

---

## Quick Start for Future Maintainers

### 1. Build & Install (Auto-Sizes to Host RAM)
Requires `make` and `gfortran` (`sudo apt-get install -y build-essential gfortran`):
```bash
./bin/nastran.sh --rebuild
```
- `scripts/configure_mem.sh` inspects `/proc/meminfo` (`MemTotal`) and sets `LENOPC` in `mds/nastrn.f` to **25% of physical RAM** (in 32-bit words, between `100,000,000` words = `400 MB` and `500,000,000` words = `2.0 GB` by default; override with `./bin/nastran.sh --rebuild <MAX_WORDS>`).
- Compiles with `-mcmodel=medium -fno-automatic -fno-range-check -fcray-pointer -finit-local-zero -ffixed-line-length-72 -std=legacy` and installs `nastran` and `nastran.sh` into `/usr/local/bin/`.

### 2. Run Any Problem From Any Directory
```bash
# Standard run (outputs written next to model.inp; alt/ DMAP alters linked automatically)
nastran.sh model.inp

# Multi-step checkpoint/restart run
nastran.sh -o step1.nptp -r step1.dic step2_restart.inp

# Optional manual memory ratio override (default is automatic 50% OCMEM / 50% DBMEM)
OCMEM=375000000 DBMEM=125000000 nastran.sh large_model.inp
```
After every run, `nastran.sh` dissects `<job>.out` and `<job>.log` and prints tailored `OCMEM`/`DBMEM` or `--rebuild` advice if the run hits open-core limits or heavy disk spill.

### 3. Run the Full Regression Suite
```bash
./run_tests.sh
```

---

## Summary of 64-Bit & Solver Fixes
- **64-Bit Pointer Arithmetic (`ISO_C_BINDING`)**: Updated `LOCFX` and open-core/DBM address variables to `INTEGER(KIND=C_INTPTR_T)` across `mds/` and `mis/`.
- **Card & Rigid-Format Parsers**: Fixed comma-delimiter swallowing in `mis/xdcode.f`, added blank-card lower-bound protection in `mis/xrcard.f`, and defaulted `mis/sdcomp.f` to the 1995 `SDCOMP` decomposition for `~10^-12` residual precision.
- **Checkpoint/Restart & File Inquiry**: Fixed unopened file size inquiry in `mds/dsinqr.f`, resolved duplicate `COMMON /DSNAME/` concatenation in `mds/gnfiat.f` and `mds/sgino.f`, and used `GET_ENVIRONMENT_VARIABLE` for `OPTPNM` in `mds/nastrn.f`.
- **Large-Model Scaling**: Raised per-file GINO block limit (`FCB(7,I)`) to `2,000,000,000` blocks (`~8 TB`), added `-mcmodel=medium`, and implemented automatic 50/50 Open Core + In-Memory DB partitioning in `mds/nastrn.f`.

# Reproducibility Guide & Environment Record — Phase 5C

## 1. Host Environment & Verified Tool Versions

Recorded directly on the evaluation host:

- **Kernel / OS:** `Linux sandbox 6.18.58.1-microsoft-standard-WSL2 #1 SMP PREEMPT_DYNAMIC Tue Oct 27 00:24:11 UTC 2026 x86_64`
- **CPU threads:** `12` (`nproc`)
- **Memory:** `2.8 GiB` RAM + `1.0 GiB` swap
- **Available disk:** `952 GiB` free on `<PROJECT_ROOT>` (`4.3 GiB` used)
- **Icarus Verilog:** `Icarus Verilog version 12.0 (stable)`
- **Verilator:** `Verilator 5.020 2024-01-01 rev (Debian 5.020-1)`
- **Yosys:** `Yosys 0.33 (git sha1 2584903a060)`
- **RISC-V Toolchain:** `riscv64-unknown-elf-gcc (13.2.0-11ubuntu1+12) 13.2.0`
- **Python:** `Python 3.12.3` (standard library only; `matplotlib` unavailable — SVG figures generated directly)
- **Physical-design tools:** Docker, OpenLane, SKY130 PDK, and standard-cell Liberty libraries are **not** installed.

## 2. Clean Upstream Repository Pins

| Repository | Expected & Verified Commit | Status |
| --- | --- | --- |
| `reference_upstream/` | `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb` | Clean |
| `third_party/picorv32/` | `ef203c2b0a3fb793280f5114941416c425c5b461` | Clean |

## 3. Exact Reproduction Commands

### Phase 5C Final Evaluation & Audit (Fast, Non-Destructive)
```bash
make final-eval
```
This runs `python3 scripts/phase5c_eval.py`, which:
- Verifies both upstream repositories are clean at exact pinned commits.
- Parses actual archived Yosys `.stat.txt`/`.yosys.log`/`.ltp.txt` files and writes `final_synthesis_comparison.csv`.
- Audits all `16` Phase 4E.2 + `80` Phase 5B.3 benchmark records (medians, CPE, speedup vs own CPU, improvement vs Phase 4E.2 and Config B, and exact suite-level MMIO counts without summing repeated rows) and writes `final_performance_comparison.csv`.
- Writes `final_latency_comparison.csv` from verified VCD rising-edge conventions.
- Audits archived verification logs (including reset-aborted transaction invariants `2779=2773+6`, `227=226+1`, `455=453+2`) and writes `verification_evidence.csv`.
- Generates SHA-256 manifest `artifact_integrity.sha256` (`117` frozen files).
- Generates all `8` pure-SVG figures under `reports/final_evaluation/figures/`.
- Exits nonzero on **any** integrity, arithmetic, or accounting mismatch.

### Verify Frozen File Checksums
```bash
sha256sum -c reports/final_evaluation/artifact_integrity.sha256
```

### Archived vs Newly Reproduced Evidence
- **Newly executed in Phase 5C:** `make final-eval` (Python stdlib audit of archived logs/CSVs + SHA-256 manifest + 8 SVG figures) and `make -n` dry-run verification of all existing targets.
- **Archived verified results (preserved untouched, NOT re-simulated in Phase 5C):** All Phase 1–5B.3 simulation runs, benchmark simulations, and Yosys synthesis runs. Note that `make -n` confirms target syntax/availability only and is **not** a simulation pass.

### Full Phase-by-Phase Targets (Available in `Makefile`)
- Baselines: `make baseline` (`baseline-alu`, `baseline-top`, `baseline-fp`)
- Standalone enhanced RTL: `make int-alu`, `make vec-alu`, `make fp32-add-sub`, `make fp32-mul`, `make fp32-to-int32`, `make fp32-div`, `make unified-alu`, `make vec-unified`
- Standalone Caravel wrapper & MMIO: `make caravel-wrapper`, `make mmio`
- Original Mini-SoC: `make soc-smoke`, `make soc-c-test`, `make soc-bench-test`
- Iterative divider & optimized integration: `make fp32-div-iter`, `make opt-integration`
- Fast-MMIO integration & benchmarks: `make fast-integration`
- Final evaluation audit: `make final-eval`

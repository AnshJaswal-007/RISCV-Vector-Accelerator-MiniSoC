# Reproduction Guide

All commands below must be executed from the **repository root** (`04_Research_Mini_SoC/`).

## 1. Verified Environment & Tool Versions

- OS: `Ubuntu 24.04.5 LTS` (WSL2, `x86_64`), `12` logical threads, `2.8 GiB` RAM + `1.0 GiB` swap
- `iverilog`: `12.0 (stable)` (with `vvp`)
- `verilator`: `5.020`
- `yosys`: `0.33` (bundled with `yosys-abc`)
- `riscv64-unknown-elf-gcc`: `13.2.0`
- `python3`: `3.12.3` (standard library only; no `matplotlib` required)
- `gtkwave`, GNU `make`, `git`

## 2. Pinned External Dependencies

| Dependency | Commit / Hash | License |
| --- | --- | --- |
| `reference_upstream/` | `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb` | Apache-2.0 |
| `third_party/picorv32/` | `ef203c2b0a3fb793280f5114941416c425c5b461` | ISC |
| `sky130_fd_sc_hd__tt_025C_1v80.lib` | `ORFS` @ `a0a81e028a051e8df9f52c947c507ae03c3646b9` (SHA-256 `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`) | Apache-2.0 |
| `sky130_fd_sc_hd_gls.v` | `google/skywater-pdk-libs-sky130_fd_sc_hd` @ `ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1` (SHA-256 `6be3e25b62b185f9d6ae081e447c6938ea5e5fc958381d4f53a03426e30d6ea9`) | Apache-2.0 |

## 3. Verification Status Legend

- **[RE-EXEC]** — Executed and passed in Phase 8 verification.
- **[ARCHIVED]** — Previously executed and passed in its respective phase (preserved intact; not re-run in Phase 8).
- **[DRY-RUN]** — Target syntax verified via `make -n` only (not a simulation pass).
- **[BLOCKED]** — Unavailable on this `2.8 GiB` WSL host without installing PnR/STA tools.

## 4. Exact Commands

### Integrity Manifests `[RE-EXEC]`
```bash
sha256sum -c reports/final_evaluation/artifact_integrity.sha256
sha256sum -c reports/physical/phase6/phase6_artifact_integrity.sha256
sha256sum -c reports/phase8_artifact_integrity.sha256
git -C reference_upstream status --short
git -C third_party/picorv32 status --short
```

### Phase 5C Final Comparative Audit & Figures `[RE-EXEC]`
```bash
make final-eval
```

### Phase 6 SKY130 Technology Mapping & GLS `[ARCHIVED / DRY-RUN]`
```bash
make -f physical/phase6/Makefile.phase6 verify-5c
make -f physical/phase6/Makefile.phase6 validate
make -f physical/phase6/Makefile.phase6 synth-sky130
make -f physical/phase6/Makefile.phase6 gls
make -f physical/phase6/Makefile.phase6 figures
make -f physical/phase6/Makefile.phase6 manifest
```

### Standalone RTL, Vector, Caravel Wrapper & MMIO Targets `[ARCHIVED / DRY-RUN]`
```bash
make baseline        # Phases 1 & 3A (upstream bug reproduction — expected nonzero exits)
make int-alu         # Phase 2A (lint, sim, synth)
make vec-alu         # Phase 2B
make fp32-add-sub    # Phase 3B (includes vector generation)
make fp32-mul        # Phase 3C
make fp32-to-int32   # Phase 3D
make fp32-div        # Phase 3E
make unified-alu     # Phase 3F.1
make vec-unified     # Phase 3F.2
make caravel-wrapper # Phase 4B (standalone LA+GPIO wrapper)
make mmio            # Phase 4C
```

### Mini-SoC Firmware, Benchmarks & Optimization Targets `[ARCHIVED / DRY-RUN]`
```bash
make soc-smoke        # Phase 4D (RV32I assembly smoke test)
make soc-c-test       # Phase 4E.1 (C driver + 16-op suites + 4 negative tests)
make soc-bench-test   # Phase 4E.2 (rdcycle benchmark suites)
make fp32-div-iter    # Phase 5B.1 (iterative divider lint, sim, synth)
make opt-integration  # Phase 5B.2 (Arch B end-to-end integration)
make fast-integration # Phase 5B.3 (Arch C fast-MMIO, C tests, 10 benchmark runs, check)
```

### Blocked / Deferred Commands `[BLOCKED]`
- OpenLane 2 / LibreLane RTL-to-GDSII, OpenROAD placement/CTS/routing, OpenSTA timing analysis, Magic/KLayout DRC, Netgen LVS, and Phase 7 FPGA synthesis/bitstream are **not** available in this environment.
- Clean-machine reproduction on a fresh OS instance has **not** been tested.

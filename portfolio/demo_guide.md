# Live Simulation Demonstration Guide (No FPGA Required)

A 10-minute walkthrough for professors or internship interviewers using already-verified artifacts and small focused VCD waveforms.

## 1. Suggested Flow
1. **Opening (1 min):** State the project title, reference paper (*IEEE ESL*, DOI: `10.1109/LES.2023.3267341`), and scope upfront (simulation + SKY130 mapping + GLS; no PnR/STA/FPGA/silicon).
2. **Architecture walkthrough (2 min):** Open [`docs/diagrams/diag_a_mini_soc.svg`](../docs/diagrams/diag_a_mini_soc.svg) and [`docs/diagrams/diag_b_vector_accel.svg`](../docs/diagrams/diag_b_vector_accel.svg). Point out PicoRV32, `16 KiB` RAM, memory map, 4 parallel lanes, `fp32_div_iterative`, and fast operand banks (`0x80–0xA0`).
3. **Integrity & reproducibility check (1 min):**
   ```bash
   sha256sum -c --quiet reports/final_evaluation/artifact_integrity.sha256
   sha256sum -c --quiet reports/physical/phase6/phase6_artifact_integrity.sha256
   ```
4. **Live pass / recovery demo in terminal (2 min):** Show archived logs (instant) or rerun fast smoke tests:
   - RV32I integer + FP32 PASS signature (`0x600D600D`): `cat reports/physical/fast/tb_fast_smoke.run.log`
   - Fast C 16-opcode suites: `cat reports/physical/fast/tb_fast_c_int.run.log reports/physical/fast/tb_fast_c_fp.run.log`
   - Negative bus-error / trap checks: `cat reports/physical/fast/tb_fast_neg_bus.run.log reports/physical/fast/tb_fast_neg_ill.run.log`
   - SKY130 GLS results: `cat reports/physical/phase6/logs/gls_fp32_div_iter.run.log reports/physical/phase6/logs/gls_unified_alu_opt.run.log`
5. **GTKWave waveform walkthrough (2 min):** Show the three verified waveforms below (exact timestamps derived from saved VCDs).
6. **Charts & honest trade-offs (2 min):** Open:
   - [`fig2_sky130_divider_area.svg`](../reports/physical/phase6/figures/fig2_sky130_divider_area.svg) (`-74.48%` SKY130 cell area)
   - [`fig1_sky130_area_comparison.svg`](../reports/physical/phase6/figures/fig1_sky130_area_comparison.svg) (Arch A vs B vs C)
   - [`fig4_speedup_vs_length.svg`](../reports/final_evaluation/figures/fig4_speedup_vs_length.svg) (`MUL_LO`/`DOT` vs `ADD`/`XOR` below `1.0×`)
   - [`fig6_isolated_improvements.svg`](../reports/final_evaluation/figures/fig6_isolated_improvements.svg) (SW-only vs fast-MMIO vs `FLAGS`-omission)

---

## 2. Exact GTKWave Screenshot Instructions (Verified Saved VCDs)

### Screenshot 1 — CPU-Driven Mixed-Latency `FDIV` via `FAST_EXEC`
- **File:** `sim/fast/soc_fast_exec.vcd`
- **Command:** `gtkwave sim/fast/soc_fast_exec.vcd &`
- **Zoom:** From **`56700 ns`** To **`57100 ns`** (`56700000 ps` – `57100000 ps`)
- **Signals:**
  - `tb_mini_soc_fast.dut.clk`
  - `tb_mini_soc_fast.dut.u_accel.mem_valid`
  - `tb_mini_soc_fast.dut.u_accel.mem_ready`
  - `tb_mini_soc_fast.dut.u_accel.mem_addr`
  - `tb_mini_soc_fast.dut.u_accel.mem_wdata`
  - `tb_mini_soc_fast.dut.u_accel.mem_wstrb`
  - `tb_mini_soc_fast.dut.u_accel.state_q`
  - `tb_mini_soc_fast.dut.u_accel.fast_op_q`
  - `tb_mini_soc_fast.dut.u_accel.fast_mode_q`
  - `tb_mini_soc_fast.dut.u_accel.fast_a_mask_q`
  - `tb_mini_soc_fast.dut.u_accel.fast_b_mask_q`
  - `tb_mini_soc_fast.dut.u_accel.vec_exec_valid`
  - `tb_mini_soc_fast.dut.u_accel.vec_exec_ready`
  - `tb_mini_soc_fast.dut.u_accel.vec_resp_valid`
  - `tb_mini_soc_fast.dut.u_accel.u_vector_unified_alu_opt.done_mask_q`
  - `tb_mini_soc_fast.dut.u_accel.res_snap_q`
  - `tb_mini_soc_fast.dut.u_accel.exc_snap_q`
  - `tb_mini_soc_fast.dut.u_accel.done_q`
  - `tb_mini_soc_fast.dut.u_accel.proto_err_q`
- **What to point out:** `FAST_EXEC=2` accepted at `56705 ns` (`masks 0xf → 0x0`, `state_q 0 → 2 → 3 → 4 → 5`), early div-by-zero lane 3 completes at `56765 ns` (`done_mask_q=0x8`), remaining finite lanes finish at `57045 ns` (`0xf`), atomic snapshot & `mem_ready=1` at `57055 ns` (`res_snap_q=0x7f800000_3eaaaaab_c0400000_40400000`, `exc_snap_q=0x8`, `proto_err_q=0`, `35` elapsed / `36` incl. edges).

### Screenshot 2 — Standalone Mixed-Latency `FDIV` Staging + Execution
- **File:** `sim/fast/tb_vector_accel_mmio_fast.vcd`
- **Command:** `gtkwave sim/fast/tb_vector_accel_mmio_fast.vcd &`
- **Zoom:** From **`50 ns`** To **`600 ns`**
- **Signals:** `tb_vector_accel_mmio_fast.clk`, `tb_vector_accel_mmio_fast.dut.{mem_valid,mem_ready,mem_addr,mem_wdata,mem_wstrb,mem_rdata,state_q,fast_op_q,fast_mode_q,fast_a_mask_q,fast_b_mask_q,vec_exec_valid,vec_exec_ready,vec_resp_valid,res_snap_q,exc_snap_q,done_q,proto_err_q}`, `tb_vector_accel_mmio_fast.dut.u_vector_unified_alu_opt.done_mask_q`.
- **What to point out:** Fresh-word masks step `0x1 → 0x3 → 0x7 → 0xf` (`55–195 ns`), consumed at `215 ns`, early special lanes 1 & 2 hit `done_mask_q=0x6` (`275 ns`), finite lanes complete at `555 ns`, `mem_ready=1` at `565 ns` (`res_snap_q=0x3eaaaaab_7fc00000_7f800000_40400000`, `exc_snap_q=0x6`).

### Screenshot 3 — Rejected Incomplete `FAST_EXEC` + Recovery `ADD`
- **File:** `sim/fast/tb_vector_accel_mmio_fast.vcd`
- **Zoom:** From **`700 ns`** To **`1020 ns`** (or **`1055 ns`** to include final `STATUS` readback)
- **Signals:** Same list as Screenshot 2.
- **What to point out:** At `845 ns`, `FAST_EXEC` with `A_mask=0x7` is rejected (`proto_err_q=1`, masks and previous snapshot preserved), `CLEAR_STATUS` clears `proto_err_q` at `905 ns`, missing `FAST_A_W3=0x4` completes mask `0xf` at `925 ns`, and recovery `ADD` finishes at `995 ns` (`res_snap_q=0x00000044_00000033_00000022_00000011`, `done_q=1`, `proto_err_q=0`, `5` elapsed / `6` incl. edges).

## 3. Closing Limitations Mention
Always close by stating that results are simulation + SKY130 pre-layout mapping + selected GLS (no STA/Fmax/power/PnR/GDSII/DRC/LVS/FPGA/silicon).

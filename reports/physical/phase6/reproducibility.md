# Phase 6 Reproducibility Guide

## 1. Prerequisites & Provenance
No `sudo`, Docker, Nix, or system-package installations are required for the
completed Route C flow.

- **Tools used (pre-installed):**
  - `yosys 0.33` + `yosys-abc`
  - `iverilog 12.0` / `vvp`
  - `verilator 5.020`
  - `python3 3.12.3` (standard library only)
- **Official SKY130 HD files downloaded (Apache-2.0):**
  - `physical/phase6/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib` (`12,800,135` B, SHA-256 `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`) from `The-OpenROAD-Project/OpenROAD-flow-scripts` @ `a0a81e028a051e8df9f52c947c507ae03c3646b9`.
  - `physical/phase6/pdk/sky130_fd_sc_hd_gls.v` (`122,615` B, SHA-256 `6be3e25b62b185f9d6ae081e447c6938ea5e5fc958381d4f53a03426e30d6ea9`, `4` UDPs + `69` base/sized cells) assembled from `google/skywater-pdk-libs-sky130_fd_sc_hd` @ `ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1`.

## 2. Reproducible Commands (Separate Phase 6 Makefile)
```bash
# Verify Phase 5C frozen manifest (117 files) and clean upstream repos
make -f physical/phase6/Makefile.phase6 verify-5c

# Phase 6A independent counter4 RTL validation & lint
make -f physical/phase6/Makefile.phase6 validate

# Phase 6B uniform SKY130 HD synthesis (+strash;dretime;map, tt_025C_1v80)
make -f physical/phase6/Makefile.phase6 synth-sky130

# Phase 6B SKY130 HD mapped-netlist gate-level simulation (GLS)
make -f physical/phase6/Makefile.phase6 gls

# Regenerate Phase 6 pure-SVG comparison figures
make -f physical/phase6/Makefile.phase6 figures

# Regenerate verification_evidence.csv and phase6_artifact_integrity.sha256
make -f physical/phase6/Makefile.phase6 manifest

# Verify Phase 6 artifact checksums
sha256sum -c reports/physical/phase6/phase6_artifact_integrity.sha256
```

*(Note: `physical/phase6/Makefile.phase6` keeps the frozen root `Makefile` completely untouched. Arch A/B comparison synthesis tops `vector_accel_mmio` and `vector_accel_mmio_opt` use the exact same `synth_sky130_uniform.py` flow via `physical/phase6/scripts/<mod>.uniform.ys`.)*

## 3. Re-enabling Blocked Stages (Future Route A)
STA, floorplanning, placement, CTS, routing, GDSII, DRC, and LVS require tools
not installed on this `2.8 GiB` WSL machine (`openroad`, `sta`, `magic`, `netgen`,
`klayout`). To execute full PnR later, increase `.wslconfig` memory to `>= 8 GiB`
(`16 GiB` recommended) and install OpenLane 2 (`ghcr.io/efabless/openlane2:2.3.10`,
Volare `sky130A` `0fe599b2afb6708d281543108caf8310912f54af`) or LibreLane `2.4.0+`.

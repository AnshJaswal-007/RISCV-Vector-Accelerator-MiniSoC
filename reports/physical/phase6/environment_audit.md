# Phase 6A — Environment & Resource Feasibility Audit

**Date:** `2026-12-30`  
**Project:** `~/VLSI_Projects/04_Research_Mini_SoC`  
**Target Frozen Architecture:** Architecture C (`mini_soc_top_fast`, `vector_accel_mmio_fast`, `vector_unified_alu_opt`, `unified_alu_opt`, `fp32_div_iterative`, unmodified PicoRV32 `RV32I`, `16 KiB` RAM)

---

## 1. Phase 5C Integrity Gate (PASSED)

| Check | Result |
| --- | --- |
| Manifest self-hash (`reports/final_evaluation/artifact_integrity.sha256`) | `b5537821ac111ec79cfce6966608ad00bf1fa2335366db6056c5f9088d44cea0` |
| `sha256sum -c --quiet reports/final_evaluation/artifact_integrity.sha256` | **PASS** (`117 / 117` files `OK`) |
| `reference_upstream/` | Clean @ `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb` |
| `third_party/picorv32/` | Clean @ `ef203c2b0a3fb793280f5114941416c425c5b461` |

---

## 2. Fresh Host & System Audit

| Resource | Measured Value |
| --- | --- |
| OS | `Ubuntu 24.04.5 LTS` (`noble`), `x86_64` |
| Kernel / WSL | `Linux sandbox 6.18.58.1-microsoft-standard-WSL2` |
| CPU | `AMD Ryzen 5 5500U with Radeon Graphics` (6 cores / 12 logical threads) |
| RAM | **`2.8 GiB` total** (`749 MiB` used, **`2.0 GiB` available**) |
| Swap | **`1.0 GiB` total** (`/dev/sdc`, `0 B` used) |
| Disk (`<PROJECT_ROOT>`) | `1007 G` total, `4.3 G` used, **`952 G` free** (`1%` used) |
| User / Permissions | `uid=1000(aj_007)` (`sudo` binary present; not invoked) |
| Outbound network (standard sandbox) | **Blocked** (requires explicit approval / unsandboxed download) |

---

## 3. Installed EDA Tools & APT Availability

| Tool / Infrastructure | Status | Version / Path / Ubuntu 24.04 APT Candidate |
| --- | --- | --- |
| `yosys` | Installed | `0.33` (`/usr/bin/yosys`) |
| `yosys-abc` | Installed | `/usr/bin/yosys-abc` (bundled with `yosys 0.33`) |
| `verilator` | Installed | `5.020` (`/usr/bin/verilator`) |
| `iverilog` / `vvp` | Installed | `12.0` (`/usr/bin/iverilog`, `/usr/bin/vvp`) |
| `gtkwave` | Installed | `/usr/bin/gtkwave` |
| `riscv64-unknown-elf-gcc` | Installed | `13.2.0` (`/usr/bin/riscv64-unknown-elf-gcc`) |
| `make`, `git`, `python3`, `pip3`, `curl`, `wget` | Installed | `python3 3.12.3` (`click 8.1.6`, `PyYAML 6.0.1`) |
| `openroad` | **NOT INSTALLED** | **Not in Ubuntu 24.04 default apt** |
| `sta` (OpenSTA) | **NOT INSTALLED** | **Not in Ubuntu 24.04 default apt** |
| `openlane` / `librelane` | **NOT INSTALLED** | Not installed via pip/Nix/Docker |
| `magic` | **NOT INSTALLED** | apt candidate `8.3.105+ds.1-1.1` |
| `netgen` | **NOT INSTALLED** | apt candidate `6.2.2401+dfsg1-1.1build3` |
| `klayout` | **NOT INSTALLED** | apt candidate `0.28.16-0ubuntu0.24.04.1` |
| `docker` / `podman` / `nix` | **NOT INSTALLED** | apt: `docker.io 29.1.3`, `podman 4.9.3`, `nix-bin 2.18.1` |
| `conda` / `mamba` / `eqy` / `sby` | **NOT INSTALLED** | — |
| Real PDK / Liberty / LEF files | **NONE FOUND** | Only Yosys toy `/usr/share/yosys/cells.lib` (not valid for ASIC area/timing) |

---

## 4. Official Route Evaluation

| Route | Key Requirements (Official Docs) | Feasibility on This Machine (`2.8 GiB` RAM) | Download / Disk |
| --- | --- | --- | --- |
| **A. OpenLane 2 (`2.3.10`) / LibreLane (`2.4.0+`)** (pinned `sky130A`: Volare hash `0fe599b2afb6708d281543108caf8310912f54af`) | Official minimum: **`8 GiB` RAM** (`16 GiB` recommended), Nix or Docker | **HIGH OOM RISK / BLOCKED** without raising `.wslconfig` memory (`2.8 GiB` << `8 GiB` minimum) | `~5–6 GB` download, `~20 GB` disk (`~13 GB` `/nix/store` + `~2 GB` PDK) |
| **B. Lightweight standalone flow (Yosys + OpenSTA/OpenROAD + SKY130)** | `openroad` and `opensta` not in Ubuntu 24.04 apt; requires Nix/Docker or compiling from source | **IMPRACTICAL** to compile C++ OpenROAD on `2.8 GiB` RAM; container/Nix still needs heavy runtime | Multi-GB toolchain + PDK |
| **C. Technology-mapped Yosys 0.33 (`yosys-abc`) + genuine SKY130 Liberty (`sky130_fd_sc_hd__tt_025C_1v80.lib`)** | Uses **already installed** `yosys 0.33` + `yosys-abc` (`dfflibmap` + `abc -liberty` + `stat -liberty`) | **RECOMMENDED — FEASIBLE** within `2.8 GiB` RAM, zero `sudo`, zero Docker/Nix | **`~12.8 MB`** single official Liberty file |

### Compatibility & Pinned References
- **OpenLane 2 stable pinned reference:** `ghcr.io/efabless/openlane2:2.3.10` / Volare `sky130A` commit `0fe599b2afb6708d281543108caf8310912f54af` (transitioned to **LibreLane** `2.4.0+` under FOSSi Foundation using Ciel PDK manager).
- **Standalone SKY130 HD Liberty file:** `sky130_fd_sc_hd__tt_025C_1v80.lib` (~`12.8 MB`, nominal `tt`, `25 °C`, `1.80 V`) from the official `skywater-pdk-libs-sky130_fd_sc_hd` repository (`google/skywater-pdk-libs-sky130_fd_sc_hd`).

---

## 5. Recommendation & Approval Gate

**Recommended route: Route C first** (download only the official `sky130_fd_sc_hd__tt_025C_1v80.lib` ~`12.8 MB` file after user approval), execute genuine SKY130 technology-mapped synthesis (`dfflibmap` + `abc -liberty` + `stat -liberty`) and mapped-netlist checks across Priorities 1–4 (`fp32_div_iterative`, `fp32_div`, `fp32_add_sub`, `fp32_to_int32`, `fp32_mul`, `integer_alu`, `unified_alu_opt`, `unified_alu`, `vector_unified_alu_opt`, `vector_accel_mmio_fast`), and leave full `mini_soc_top_fast` unflattened (no SRAM macro available).

With Route C alone, STA (`opensta`/`openroad`), Floorplanning, Placement, CTS, Routing, GDSII, DRC (`magic`/`klayout`), and LVS (`netgen`) remain honestly reported as **`BLOCKED`** unless the user approves Route A and increases `.wslconfig` memory to `≥ 8 GiB` separately.

# Third-Party Notices and Attribution

This repository contains original RTL, firmware, testbenches, scripts, figures,
and documentation authored for the research project *"Design, Verification and
Optimization of a RISC-V Mini-SoC with a Four-Lane Integer and Floating-Point
Vector Accelerator"*, licensed under the Apache License, Version 2.0 (see
[`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

**External third-party repositories, PDK libraries, and the copyrighted IEEE
reference paper PDF are intentionally NOT bundled in this publication
repository.** No third-party or upstream-derived code is relicensed. Fetch each
external component directly from its official upstream source at the pinned
commit listed below.

## 1. Upstream-Derived Files Included in This Repository

### `rtl/caravel/user_defines.v`
- **Upstream origin:** `reference_upstream/verilog/rtl/user_defines.v` (from
  Efabless Corporation's Caravel user project template).
- **Copyright:** `Copyright 2022 Efabless Corporation`
- **License:** Apache License 2.0 (preserved; not relicensed).
- **Modifications:** Mode macro values are copied verbatim from upstream; GPIO
  assignments were modified for the Phase 4B standalone wrapper (`GPIO 15:12`
  `Operation`, `GPIO 16` `i_operand_sel`, `GPIO 17` `clk`, `GPIO 18` `i_rst`,
  `GPIO 19` `iCE`, `GPIO 23:20` `Overflow`, `GPIO 27:24` `Exception`,
  `GPIO 31:28` `Underflow`, remaining GPIOs `GPIO_MODE_USER_STD_INPUT_NOPULL`).

### `rtl/caravel/user_project_wrapper.v`
- **Upstream origin:** Caravel `user_project_wrapper.v` interface template
  (`reference_upstream/verilog/rtl/user_project_wrapper.v`, Efabless
  Corporation).
- **Copyright:** `Copyright 2020 Efabless Corporation`
- **License:** Apache License 2.0 (preserved; not relicensed).
- **Modifications:** Replaced the upstream `Top_Module_4_ALU` instantiation
  with the project's `vector_unified_alu`, remapped flags to `io_out[31:20]`
  with explicit `io_oeb` directions, and deterministically tied unused
  digital, interrupt, and Wishbone outputs to zero (Wishbone unsupported).

## 2. Reference Paper and Upstream RTL Inspiration (Not Bundled)

- **Paper:** *"Vector Accelerator Unit for Caravel"*, *IEEE Embedded Systems
  Letters*, vol. 16, no. 1, 2024, DOI: `10.1109/LES.2023.3267341`.
  - The IEEE PDF is **excluded** from this repository. Obtain it via IEEE
    Xplore or institutional access.
- **Upstream repository:** `https://github.com/Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel.git`
  - **Pinned commit:** `ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb`
  - **License:** Apache License 2.0 (retained unmodified upstream).
  - **Local path expected by `Makefile`:** `reference_upstream/`
  - **Fetch command:**
    ```bash
    git clone https://github.com/Baungarten-CINVESTAV/vector_accelerator_unit_for_caravel.git reference_upstream
    git -C reference_upstream checkout ec8196fc709a9a4744e3ed1dd65c2c6ab7187fbb
    ```

## 3. PicoRV32 RISC-V Processor Core (Not Bundled)

- **Upstream repository:** `https://github.com/YosysHQ/picorv32`
  - **Pinned commit:** `ef203c2b0a3fb793280f5114941416c425c5b461`
  - **Copyright:** `Copyright (C) 2015 - 2021 Claire Xenia Wolf <claire@yosyshq.com>`
  - **License:** ISC License (retained unmodified upstream; see `COPYING` in the
    cloned upstream repository).
  - **Local path expected by `Makefile`:** `third_party/picorv32/`
  - **Fetch command:**
    ```bash
    git clone https://github.com/YosysHQ/picorv32.git third_party/picorv32
    git -C third_party/picorv32 checkout ef203c2b0a3fb793280f5114941416c425c5b461
    ```

## 4. SkyWater SKY130 HD Standard-Cell Liberty Timing Library (Not Bundled)

- **File:** `physical/phase6/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib` (`12,800,135` bytes)
- **SHA-256:** `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`
- **Upstream repository:** `https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts`
- **Pinned commit:** `a0a81e028a051e8df9f52c947c507ae03c3646b9`
- **License:** Apache License 2.0.
- Not bundled due to size (`~12.8 MB`); place at the path above before
  running `physical/phase6/Makefile.phase6`.

## 5. SkyWater SKY130 HD Behavioral Verilog Models (GLS, Not Bundled)

- **File:** `physical/phase6/pdk/sky130_fd_sc_hd_gls.v` (`122,615` bytes)
- **SHA-256:** `6be3e25b62b185f9d6ae081e447c6938ea5e5fc958381d4f53a03426e30d6ea9`
- **Upstream repository:** `https://github.com/google/skywater-pdk-libs-sky130_fd_sc_hd`
- **Pinned commit:** `ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1`
- **License:** Apache License 2.0.
- Reconstruct via `python3 physical/phase6/scripts/fetch_sky130_gls_models.py`
  after fetching the required upstream sources.

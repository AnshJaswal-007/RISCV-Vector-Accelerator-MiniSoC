# Licensing Scope and Notes

Original contributions authored for this project (RTL, firmware, testbenches,
scripts, SVG diagrams, and documentation) are licensed under the **Apache
License, Version 2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).

## Scope Boundaries

1. **Apache-2.0 applies only to original project contributions** that the author
   has the rights to license.
2. **Third-party and upstream-derived files are NOT relicensed:**
   - `rtl/caravel/user_defines.v` — modified from Efabless Corporation's
     Caravel `user_defines.v` (Apache License 2.0, `SPDX-FileCopyrightText:
     2022 Efabless Corporation`).
   - `rtl/caravel/user_project_wrapper.v` — modified from Efabless
     Corporation's Caravel `user_project_wrapper.v` template (Apache License
     2.0, `SPDX-FileCopyrightText: 2020 Efabless Corporation`).
   - `reference_upstream/` (not bundled; fetch separately) — Apache License 2.0.
   - `third_party/picorv32/` (not bundled; fetch separately) — ISC License
     (Copyright 2015 - 2021 Claire Xenia Wolf).
   - SkyWater SKY130 HD Liberty & Verilog models (not bundled; fetch
     separately) — Apache License 2.0.
3. **Reference paper excluded:** The copyrighted IEEE paper PDF
   (*"Vector Accelerator Unit for Caravel"*, `DOI: 10.1109/LES.2023.3267341`)
   is intentionally excluded from this repository and its Git history.

See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for full upstream URLs,
pinned commits, copyright notices, and fetch instructions.

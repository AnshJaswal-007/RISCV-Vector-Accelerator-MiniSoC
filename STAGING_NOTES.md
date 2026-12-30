# Publication Staging Notes

This directory (`release/mini_soc_portfolio/`) is a clean, lightweight staging
snapshot prepared from the full working research workspace during Phase 8.

## Excluded Items

- Upstream clones (`reference_upstream/`, `third_party/picorv32/`) — fetch
  from official repositories per `THIRD_PARTY_NOTICES.md`.
- Copyrighted reference paper PDF (`docs/reference/`) and Windows
  `:Zone.Identifier` sidecar files.
- Large binaries and regenerable artifacts (`sim/`, `*.vvp`, `*.vcd`, `*.elf`,
  `*.bin`, `*.map`, `*.dis`, `__pycache__/`, `physical/phase6/netlists/`,
  `physical/phase6/pdk/*.lib`, `physical/phase6/pdk/gls_cache/`).
- Verbose raw Phase 6 Yosys logs (`reports/physical/phase6/logs/`) containing
  local host absolute paths; summary CSVs, markdown reports, and SVG figures
  are retained.

## Path Sanitization in Staged Copies

Only local filesystem prefixes (`/home/.../04_Research_Mini_SoC`) were
rewritten to portable repository-relative links or `<PROJECT_ROOT>` inside
this staging copy. No numerical data, code, or original archived files were
modified. Because these staged copies have portable paths, the archived
`artifact_integrity.sha256` and `phase6_artifact_integrity.sha256` manifests
match the original working workspace directly, not the link-sanitized copies
below:

- `docs/vector_accel_driver.md`
- `reports/final_evaluation/phase5c_final_evaluation.md`
- `reports/final_evaluation/reproducibility.md`
- `reports/physical/phase6/environment_audit.md`
- `reports/physical/phase6/phase6_physical_design_report.md`

## Before Public Release

1. Select and add a `LICENSE` file for original project files.
2. Review `README.md`, `portfolio/`, and `reports/final_project_report.md`.
3. Optionally test a fresh clone + upstream fetch on another machine.

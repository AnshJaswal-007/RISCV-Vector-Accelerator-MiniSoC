// Phase 4B standalone Caravel-compatible netlist include file.
// Uses only locally verified files.
//
// UNRESOLVED DEPENDENCIES:
//   - Gate-level (GL) netlists are NOT generated yet (no OpenLane/Sky130 run).
//   - USE_POWER_PINS is NOT defined here because vector_unified_alu does not
//     yet declare vccd1/vssd1 ports.

`include "defines.v"

`ifdef GL
    // Gate-level netlists do not exist yet; do not guess filenames.
    `default_nettype wire
    // PLACEHOLDER: include hardened gl/user_project_wrapper.v and macro GL
    // netlists here after OpenLane hardening is completed.
`else
    `include "integer_alu.v"
    `include "fp32_add_sub.v"
    `include "fp32_mul.v"
    `include "fp32_div.v"
    `include "fp32_to_int32.v"
    `include "unified_alu.v"
    `include "vector_unified_alu.v"
    `include "caravel/user_project_wrapper.v"
`endif

# Reproducible Makefile for Phase 1 baseline, Phase 2A integer ALU,
# and Phase 2B 4-lane vector integer ALU.
# Keeps reference_upstream/ strictly read-only.

IVERILOG  ?= iverilog
VVP       ?= vvp
VERILATOR ?= verilator
YOSYS     ?= yosys

UPSTREAM_RTL_DIR := reference_upstream/verilog/rtl
UPSTREAM_ALU_DIR := $(UPSTREAM_RTL_DIR)/ALU
TB_DIR           := tb/baseline
SIM_DIR          := sim/baseline
REPORT_DIR       := reports/baseline

IVERILOG_FLAGS := -Wall -I $(UPSTREAM_ALU_DIR)

ALU_TB     := $(TB_DIR)/tb_alu_int_baseline.v
ALU_VVP    := $(SIM_DIR)/tb_alu_int_baseline.vvp
ALU_VCD    := $(SIM_DIR)/tb_alu_int_baseline.vcd
ALU_CLOG   := $(REPORT_DIR)/tb_alu_int_baseline.compile.log
ALU_RLOG   := $(REPORT_DIR)/tb_alu_int_baseline.run.log

TOP_TB     := $(TB_DIR)/tb_top_4alu_baseline.v
TOP_VVP    := $(SIM_DIR)/tb_top_4alu_baseline.vvp
TOP_VCD    := $(SIM_DIR)/tb_top_4alu_baseline.vcd
TOP_CLOG   := $(REPORT_DIR)/tb_top_4alu_baseline.compile.log
TOP_RLOG   := $(REPORT_DIR)/tb_top_4alu_baseline.run.log

# Phase 3A: standalone floating-point baseline characterization (upstream ALU)
FP_TB      := $(TB_DIR)/tb_alu_fp_baseline.v
FP_VVP     := $(SIM_DIR)/tb_alu_fp_baseline.vvp
FP_VCD     := $(SIM_DIR)/tb_alu_fp_baseline.vcd
FP_CLOG    := $(REPORT_DIR)/tb_alu_fp_baseline.compile.log
FP_RLOG    := $(REPORT_DIR)/tb_alu_fp_baseline.run.log

# Phase 2A: enhanced standalone 32-bit integer ALU
INT_ALU_RTL        := rtl/integer_alu.v
INT_ALU_TB         := tb/tb_integer_alu.v
INT_ALU_SIM_DIR    := sim/integer_alu
INT_ALU_REPORT_DIR := reports/integer_alu
INT_ALU_VVP        := $(INT_ALU_SIM_DIR)/tb_integer_alu.vvp
INT_ALU_VCD        := $(INT_ALU_SIM_DIR)/tb_integer_alu.vcd
INT_ALU_LINT_LOG   := $(INT_ALU_REPORT_DIR)/integer_alu.lint.log
INT_ALU_CLOG       := $(INT_ALU_REPORT_DIR)/tb_integer_alu.compile.log
INT_ALU_RLOG       := $(INT_ALU_REPORT_DIR)/tb_integer_alu.run.log
INT_ALU_SYNTH_LOG  := $(INT_ALU_REPORT_DIR)/integer_alu.yosys.log

# Phase 2B: 4-lane 128-bit SIMD integer vector accelerator
VEC_ALU_RTL        := rtl/integer_alu.v rtl/vector_integer_alu.v
VEC_ALU_TB         := tb/tb_vector_integer_alu.v
VEC_ALU_SIM_DIR    := sim/vector_integer_alu
VEC_ALU_REPORT_DIR := reports/vector_integer_alu
VEC_ALU_VVP        := $(VEC_ALU_SIM_DIR)/tb_vector_integer_alu.vvp
VEC_ALU_VCD        := $(VEC_ALU_SIM_DIR)/tb_vector_integer_alu.vcd
VEC_ALU_LINT_LOG   := $(VEC_ALU_REPORT_DIR)/vector_integer_alu.lint.log
VEC_ALU_CLOG       := $(VEC_ALU_REPORT_DIR)/tb_vector_integer_alu.compile.log
VEC_ALU_RLOG       := $(VEC_ALU_REPORT_DIR)/tb_vector_integer_alu.run.log
VEC_ALU_SYNTH_LOG  := $(VEC_ALU_REPORT_DIR)/vector_integer_alu.yosys.log
VEC_ALU_STAT_TXT   := $(VEC_ALU_REPORT_DIR)/vector_integer_alu.stat.txt

# Phase 3B: standalone IEEE-754 binary32 add/sub (RNE)
FP_ADDSUB_RTL        := rtl/fp32_add_sub.v
FP_ADDSUB_TB         := tb/tb_fp32_add_sub.v
FP_ADDSUB_GEN        := tb/gen_fp32_add_sub_vectors.py
FP_ADDSUB_VEC        := tb/fp32_add_sub_vectors.hex
FP_ADDSUB_SIM_DIR    := sim/fp32_add_sub
FP_ADDSUB_REPORT_DIR := reports/fp32_add_sub
FP_ADDSUB_VVP        := $(FP_ADDSUB_SIM_DIR)/tb_fp32_add_sub.vvp
FP_ADDSUB_VCD        := $(FP_ADDSUB_SIM_DIR)/tb_fp32_add_sub.vcd
FP_ADDSUB_LINT_LOG   := $(FP_ADDSUB_REPORT_DIR)/fp32_add_sub.lint.log
FP_ADDSUB_CLOG       := $(FP_ADDSUB_REPORT_DIR)/tb_fp32_add_sub.compile.log
FP_ADDSUB_RLOG       := $(FP_ADDSUB_REPORT_DIR)/tb_fp32_add_sub.run.log
FP_ADDSUB_SYNTH_LOG  := $(FP_ADDSUB_REPORT_DIR)/fp32_add_sub.yosys.log
FP_ADDSUB_STAT_TXT   := $(FP_ADDSUB_REPORT_DIR)/fp32_add_sub.stat.txt

# Phase 3C: standalone IEEE-754 binary32 multiplier (RNE)
FP_MUL_RTL        := rtl/fp32_mul.v
FP_MUL_TB         := tb/tb_fp32_mul.v
FP_MUL_GEN        := tb/gen_fp32_mul_vectors.py
FP_MUL_VEC        := tb/fp32_mul_vectors.hex
FP_MUL_SIM_DIR    := sim/fp32_mul
FP_MUL_REPORT_DIR := reports/fp32_mul
FP_MUL_VVP        := $(FP_MUL_SIM_DIR)/tb_fp32_mul.vvp
FP_MUL_VCD        := $(FP_MUL_SIM_DIR)/tb_fp32_mul.vcd
FP_MUL_LINT_LOG   := $(FP_MUL_REPORT_DIR)/fp32_mul.lint.log
FP_MUL_CLOG       := $(FP_MUL_REPORT_DIR)/tb_fp32_mul.compile.log
FP_MUL_RLOG       := $(FP_MUL_REPORT_DIR)/tb_fp32_mul.run.log
FP_MUL_SYNTH_LOG  := $(FP_MUL_REPORT_DIR)/fp32_mul.yosys.log
FP_MUL_STAT_TXT   := $(FP_MUL_REPORT_DIR)/fp32_mul.stat.txt

# Phase 3D: standalone FP32-to-signed-INT32 converter (RTZ)
FP_CVT_RTL        := rtl/fp32_to_int32.v
FP_CVT_TB         := tb/tb_fp32_to_int32.v
FP_CVT_GEN        := tb/gen_fp32_to_int32_vectors.py
FP_CVT_VEC        := tb/fp32_to_int32_vectors.hex
FP_CVT_SIM_DIR    := sim/fp32_to_int32
FP_CVT_REPORT_DIR := reports/fp32_to_int32
FP_CVT_VVP        := $(FP_CVT_SIM_DIR)/tb_fp32_to_int32.vvp
FP_CVT_VCD        := $(FP_CVT_SIM_DIR)/tb_fp32_to_int32.vcd
FP_CVT_LINT_LOG   := $(FP_CVT_REPORT_DIR)/fp32_to_int32.lint.log
FP_CVT_CLOG       := $(FP_CVT_REPORT_DIR)/tb_fp32_to_int32.compile.log
FP_CVT_RLOG       := $(FP_CVT_REPORT_DIR)/tb_fp32_to_int32.run.log
FP_CVT_SYNTH_LOG  := $(FP_CVT_REPORT_DIR)/fp32_to_int32.yosys.log
FP_CVT_STAT_TXT   := $(FP_CVT_REPORT_DIR)/fp32_to_int32.stat.txt

# Phase 3E: standalone IEEE-754 binary32 restoring divider (RNE)
FP_DIV_RTL        := rtl/fp32_div.v
FP_DIV_TB         := tb/tb_fp32_div.v
FP_DIV_GEN        := tb/gen_fp32_div_vectors.py
FP_DIV_VEC        := tb/fp32_div_vectors.hex
FP_DIV_SIM_DIR    := sim/fp32_div
FP_DIV_REPORT_DIR := reports/fp32_div
FP_DIV_VVP        := $(FP_DIV_SIM_DIR)/tb_fp32_div.vvp
FP_DIV_VCD        := $(FP_DIV_SIM_DIR)/tb_fp32_div.vcd
FP_DIV_LINT_LOG   := $(FP_DIV_REPORT_DIR)/fp32_div.lint.log
FP_DIV_CLOG       := $(FP_DIV_REPORT_DIR)/tb_fp32_div.compile.log
FP_DIV_RLOG       := $(FP_DIV_REPORT_DIR)/tb_fp32_div.run.log
FP_DIV_SYNTH_LOG  := $(FP_DIV_REPORT_DIR)/fp32_div.yosys.log
FP_DIV_STAT_TXT   := $(FP_DIV_REPORT_DIR)/fp32_div.stat.txt

# Phase 3F.1: standalone unified 32-bit integer + FP32 ALU
UNI_ALU_RTL        := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_div.v rtl/fp32_to_int32.v rtl/unified_alu.v
UNI_ALU_TB         := tb/tb_unified_alu.v
UNI_ALU_GEN        := tb/gen_unified_alu_vectors.py
UNI_ALU_VEC        := tb/unified_alu_vectors.hex
UNI_ALU_SIM_DIR    := sim/unified_alu
UNI_ALU_REPORT_DIR := reports/unified_alu
UNI_ALU_VVP        := $(UNI_ALU_SIM_DIR)/tb_unified_alu.vvp
UNI_ALU_VCD        := $(UNI_ALU_SIM_DIR)/tb_unified_alu.vcd
UNI_ALU_LINT_LOG   := $(UNI_ALU_REPORT_DIR)/unified_alu.lint.log
UNI_ALU_CLOG       := $(UNI_ALU_REPORT_DIR)/tb_unified_alu.compile.log
UNI_ALU_RLOG       := $(UNI_ALU_REPORT_DIR)/tb_unified_alu.run.log
UNI_ALU_SYNTH_LOG  := $(UNI_ALU_REPORT_DIR)/unified_alu.yosys.log
UNI_ALU_STAT_TXT   := $(UNI_ALU_REPORT_DIR)/unified_alu.stat.txt

# Phase 3F.2: 4-lane 128-bit unified integer + FP32 SIMD vector accelerator
VUNI_ALU_RTL        := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_div.v rtl/fp32_to_int32.v rtl/unified_alu.v rtl/vector_unified_alu.v
VUNI_ALU_TB         := tb/tb_vector_unified_alu.v
VUNI_ALU_GEN        := tb/gen_vector_unified_alu_vectors.py
VUNI_ALU_VEC        := tb/vector_unified_alu_vectors.hex
VUNI_ALU_SIM_DIR    := sim/vector_unified_alu
VUNI_ALU_REPORT_DIR := reports/vector_unified_alu
VUNI_ALU_VVP        := $(VUNI_ALU_SIM_DIR)/tb_vector_unified_alu.vvp
VUNI_ALU_VCD        := $(VUNI_ALU_SIM_DIR)/tb_vector_unified_alu.vcd
VUNI_ALU_LINT_LOG   := $(VUNI_ALU_REPORT_DIR)/vector_unified_alu.lint.log
VUNI_ALU_CLOG       := $(VUNI_ALU_REPORT_DIR)/tb_vector_unified_alu.compile.log
VUNI_ALU_RLOG       := $(VUNI_ALU_REPORT_DIR)/tb_vector_unified_alu.run.log
VUNI_ALU_SYNTH_LOG  := $(VUNI_ALU_REPORT_DIR)/vector_unified_alu.yosys.log
VUNI_ALU_STAT_TXT   := $(VUNI_ALU_REPORT_DIR)/vector_unified_alu.stat.txt

# Phase 4B: standalone Caravel-compatible user_project_wrapper
CW_DEFS       := reference_upstream/verilog/rtl/defines.v
CW_RTL        := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_div.v rtl/fp32_to_int32.v rtl/unified_alu.v rtl/vector_unified_alu.v rtl/caravel/user_project_wrapper.v
CW_TB         := tb/tb_user_project_wrapper.v
CW_FLIST      := rtl/caravel/caravel_wrapper.f
CW_SIM_DIR    := sim/caravel_wrapper
CW_REPORT_DIR := reports/caravel_wrapper
CW_VVP        := $(CW_SIM_DIR)/tb_user_project_wrapper.vvp
CW_VCD        := $(CW_SIM_DIR)/tb_user_project_wrapper.vcd
CW_LINT_LOG   := $(CW_REPORT_DIR)/user_project_wrapper.lint.log
CW_CLOG       := $(CW_REPORT_DIR)/tb_user_project_wrapper.compile.log
CW_RLOG       := $(CW_REPORT_DIR)/tb_user_project_wrapper.run.log

# Phase 4C: PicoRV32-compatible MMIO peripheral wrapping vector_unified_alu
MMIO_RTL        := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_div.v rtl/fp32_to_int32.v rtl/unified_alu.v rtl/vector_unified_alu.v rtl/vector_accel_mmio.v
MMIO_TB         := tb/tb_vector_accel_mmio.v
MMIO_GEN        := tb/gen_vector_accel_mmio_vectors.py
MMIO_VEC        := tb/vector_accel_mmio_vectors.hex
MMIO_SIM_DIR    := sim/mmio
MMIO_REPORT_DIR := reports/mmio
MMIO_VVP        := $(MMIO_SIM_DIR)/tb_vector_accel_mmio.vvp
MMIO_VCD        := $(MMIO_SIM_DIR)/tb_vector_accel_mmio.vcd
MMIO_LINT_LOG   := $(MMIO_REPORT_DIR)/vector_accel_mmio.lint.log
MMIO_CLOG       := $(MMIO_REPORT_DIR)/tb_vector_accel_mmio.compile.log
MMIO_RLOG       := $(MMIO_REPORT_DIR)/tb_vector_accel_mmio.run.log
MMIO_SYNTH_LOG  := $(MMIO_REPORT_DIR)/vector_accel_mmio.yosys.log
MMIO_STAT_TXT   := $(MMIO_REPORT_DIR)/vector_accel_mmio.stat.txt

# Phase 4D: PicoRV32 + vector_accel_mmio mini-SoC
RISCV_PREFIX   ?= riscv64-unknown-elf-
RISCV_GCC      := $(RISCV_PREFIX)gcc
RISCV_OBJCOPY  := $(RISCV_PREFIX)objcopy
RISCV_OBJDUMP  := $(RISCV_PREFIX)objdump
RISCV_SIZE     := $(RISCV_PREFIX)size
RISCV_FLAGS    := -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding -O2 -Wl,-T,firmware/link.ld

PICORV32_RTL   := third_party/picorv32/picorv32.v
SOC_OWN_RTL    := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_div.v rtl/fp32_to_int32.v rtl/unified_alu.v rtl/vector_unified_alu.v rtl/vector_accel_mmio.v rtl/soc/mini_soc_ram.v rtl/soc/mini_soc_top.v
SOC_RTL        := $(PICORV32_RTL) $(SOC_OWN_RTL)
SOC_TB         := tb/soc/tb_mini_soc.v
SOC_FW_DIR     := firmware
SOC_SIM_DIR    := sim/soc
SOC_REPORT_DIR := reports/soc

SOC_POS_ELF    := $(SOC_SIM_DIR)/smoke.elf
SOC_POS_BIN    := $(SOC_SIM_DIR)/smoke.bin
SOC_POS_HEX    := $(SOC_SIM_DIR)/smoke.hex
SOC_POS_DIS    := $(SOC_SIM_DIR)/smoke.dis
SOC_NEG_ELF    := $(SOC_SIM_DIR)/smoke_neg.elf
SOC_NEG_BIN    := $(SOC_SIM_DIR)/smoke_neg.bin
SOC_NEG_HEX    := $(SOC_SIM_DIR)/smoke_neg.hex
SOC_NEG_DIS    := $(SOC_SIM_DIR)/smoke_neg.dis
SOC_FW_LOG     := $(SOC_REPORT_DIR)/soc_firmware.log

SOC_LINT_OWN_LOG := $(SOC_REPORT_DIR)/mini_soc_own.lint.log
SOC_LINT_FULL_LOG := $(SOC_REPORT_DIR)/mini_soc_full.lint.log
SOC_POS_VVP    := $(SOC_SIM_DIR)/tb_mini_soc_pos.vvp
SOC_POS_VCD    := $(SOC_SIM_DIR)/tb_mini_soc.vcd
SOC_POS_CLOG   := $(SOC_REPORT_DIR)/tb_mini_soc_pos.compile.log
SOC_POS_RLOG   := $(SOC_REPORT_DIR)/tb_mini_soc_pos.run.log
SOC_NEG_VVP    := $(SOC_SIM_DIR)/tb_mini_soc_neg.vvp
SOC_NEG_VCD    := $(SOC_SIM_DIR)/tb_mini_soc_neg.vcd
SOC_NEG_CLOG   := $(SOC_REPORT_DIR)/tb_mini_soc_neg.compile.log
SOC_NEG_RLOG   := $(SOC_REPORT_DIR)/tb_mini_soc_neg.run.log
SOC_CHECK_LOG  := $(SOC_REPORT_DIR)/mini_soc.yosys_check.log
SOC_CHECK_STAT := $(SOC_REPORT_DIR)/mini_soc.yosys_stat.txt

# Phase 4E.1: Bare-metal C firmware & comprehensive HW-SW verification
SOC_C_DIR        := sim/soc_c
SOC_C_REPORT_DIR := reports/soc
SOC_C_FLAGS      := -march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin -fno-common -msmall-data-limit=0 -O2 -Wall -Wextra -Werror -Ifirmware/driver -Ifirmware/tests -Wl,-T,firmware/c_link.ld -Wl,--gc-sections -Wl,--no-relax
SOC_C_START      := firmware/c_start.S
SOC_C_DRV        := firmware/driver/vector_accel.c
SOC_C_TB         := tb/soc/tb_mini_soc_c.v

SOC_C_INT_SRC    := firmware/tests/test_suite_int.c
SOC_C_FP_SRC     := firmware/tests/test_suite_fp.c
SOC_C_NEG_BUS    := firmware/tests/neg_bus_err.c
SOC_C_NEG_ILL    := firmware/tests/neg_illegal_insn.c
SOC_C_NEG_MIS    := firmware/tests/neg_misalign.c
SOC_C_NEG_COR    := firmware/tests/neg_corrupt_expect.c

SOC_C_FW_LOG     := $(SOC_C_REPORT_DIR)/soc_c_firmware.log
SOC_C_INT_EXP    := tb/soc/c_expected_int.hex
SOC_C_FP_EXP     := tb/soc/c_expected_fp.hex

SOC_C_INT_RLOG   := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_int.run.log
SOC_C_FP_RLOG    := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_fp.run.log
SOC_C_NEGB_RLOG  := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_bus.run.log
SOC_C_NEGI_RLOG  := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_ill.run.log
SOC_C_NEGM_RLOG  := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_mis.run.log
SOC_C_NEGC_RLOG  := $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_cor.run.log

# Opcode coverage masks:
#   INT+RSVD (4,5,6,7,8,10,11,12,13,14,15) = 0xFDF0
#   FP       (0,1,2,3,9)                   = 0x020F
#   Combined                               = 0xFFFF
INT_OP_MASK      := 16'hFDF0
FP_OP_MASK       := 16'h020F

# Phase 4E.2: Application demos & CPU-vs-Accelerator benchmarking
BENCH_SIM_DIR    := sim/bench
BENCH_REPORT_DIR := reports/benchmark
BENCH_FLAGS      := -march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin -fno-common -msmall-data-limit=0 -O2 -Wall -Wextra -Werror -Ifirmware/driver -Ifirmware/bench -Wl,-T,firmware/bench/bench_link.ld -Wl,--gc-sections -Wl,--no-relax
BENCH_START      := firmware/c_start.S
BENCH_DRV        := firmware/driver/vector_accel.c
BENCH_TB         := tb/soc/tb_mini_soc_bench.v
BENCH_FW_LOG     := $(BENCH_REPORT_DIR)/bench_firmware.log

# Phase 5B.1: Standalone iterative FP32 divider (area-oriented optimization)
FP_DIVI_RTL        := rtl/fp32_div_iterative.v
FP_DIVI_REF_RTL    := rtl/fp32_div.v
FP_DIVI_TB         := tb/tb_fp32_div_iterative.v
FP_DIVI_SIM_DIR    := sim/fp32_div_iterative
FP_DIVI_REPORT_DIR := reports/physical/fp32_div_iterative
FP_DIVI_VVP        := $(FP_DIVI_SIM_DIR)/tb_fp32_div_iterative.vvp
FP_DIVI_VCD        := $(FP_DIVI_SIM_DIR)/tb_fp32_div_iterative.vcd
FP_DIVI_LINT_LOG   := $(FP_DIVI_REPORT_DIR)/fp32_div_iterative.lint.log
FP_DIVI_CLOG       := $(FP_DIVI_REPORT_DIR)/tb_fp32_div_iterative.compile.log
FP_DIVI_RLOG       := $(FP_DIVI_REPORT_DIR)/tb_fp32_div_iterative.run.log
FP_DIVI_SYNTH_LOG  := $(FP_DIVI_REPORT_DIR)/fp32_div_iterative.yosys.log
FP_DIVI_STAT_TXT   := $(FP_DIVI_REPORT_DIR)/fp32_div_iterative.stat.txt
FP_DIVI_LTP_TXT    := $(FP_DIVI_REPORT_DIR)/fp32_div_iterative.ltp.txt

# Phase 5B.2: Optimized 4-lane vector accelerator & PicoRV32 Mini-SoC
OPT_SIM_DIR        := sim/optimized
OPT_REPORT_DIR     := reports/physical/optimized
OPT_LEAF_RTL       := rtl/integer_alu.v rtl/fp32_add_sub.v rtl/fp32_mul.v rtl/fp32_to_int32.v rtl/fp32_div_iterative.v
OPT_ALU_RTL        := $(OPT_LEAF_RTL) rtl/optimized/unified_alu_opt.v
OPT_VEC_RTL        := $(OPT_ALU_RTL) rtl/optimized/vector_unified_alu_opt.v
OPT_MMIO_RTL       := $(OPT_VEC_RTL) rtl/optimized/vector_accel_mmio_opt.v
OPT_SOC_OWN_RTL    := $(OPT_MMIO_RTL) rtl/soc/mini_soc_ram.v rtl/optimized/mini_soc_top_opt.v
OPT_SOC_RTL        := $(PICORV32_RTL) $(OPT_SOC_OWN_RTL)

.PHONY: baseline baseline-alu baseline-top baseline-fp baseline-check-upstream baseline-clean \
        int-alu int-alu-lint int-alu-sim int-alu-synth int-alu-clean \
        vec-alu vec-alu-lint vec-alu-sim vec-alu-synth vec-alu-clean \
        fp32-add-sub fp32-add-sub-vec fp32-add-sub-lint fp32-add-sub-sim fp32-add-sub-synth fp32-add-sub-clean \
        fp32-mul fp32-mul-vec fp32-mul-lint fp32-mul-sim fp32-mul-synth fp32-mul-clean \
        fp32-to-int32 fp32-to-int32-vec fp32-to-int32-lint fp32-to-int32-sim fp32-to-int32-synth fp32-to-int32-clean \
        fp32-div fp32-div-vec fp32-div-lint fp32-div-sim fp32-div-synth fp32-div-clean \
        unified-alu unified-alu-vec unified-alu-lint unified-alu-sim unified-alu-synth unified-alu-clean \
        vec-unified vec-unified-vec vec-unified-lint vec-unified-sim vec-unified-synth vec-unified-clean \
        caravel-wrapper caravel-wrapper-lint caravel-wrapper-sim caravel-wrapper-clean \
        mmio mmio-vec mmio-lint mmio-sim mmio-synth mmio-clean \
        soc-firmware soc-lint soc-sim soc-check soc-smoke soc-clean \
        soc-c-firmware soc-c-sim soc-c-negative soc-c-test soc-c-clean \
        soc-bench-firmware soc-bench-sim soc-bench-test soc-bench-clean \
        fp32-div-iter fp32-div-iter-lint fp32-div-iter-sim fp32-div-iter-synth fp32-div-iter-clean \
        opt-alu-lint opt-alu-sim opt-alu-synth opt-vector-lint opt-vector-sim opt-vector-synth \
        opt-mmio-lint opt-mmio-sim opt-mmio-synth opt-soc-smoke opt-soc-c-test opt-integration opt-clean

baseline: baseline-check-upstream
	@$(MAKE) --no-print-directory baseline-alu; alu_rc=$$?; \
	 $(MAKE) --no-print-directory baseline-top; top_rc=$$?; \
	 echo "======================================================================"; \
	 echo "Baseline run complete (exit codes: alu=$$alu_rc top=$$top_rc)."; \
	 echo "Non-zero exit codes reflect reproduced upstream bug FAIL checks."; \
	 echo "Logs: $(REPORT_DIR)/   Waveforms: $(SIM_DIR)/"; \
	 echo "======================================================================"

baseline-alu: | $(SIM_DIR) $(REPORT_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $(ALU_VVP) $(UPSTREAM_ALU_DIR)/ALU.v $(ALU_TB) > $(ALU_CLOG) 2>&1
	@cat $(ALU_CLOG)
	$(VVP) $(ALU_VVP) > $(ALU_RLOG) 2>&1; rc=$$?; cat $(ALU_RLOG); exit $$rc

baseline-top: | $(SIM_DIR) $(REPORT_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $(TOP_VVP) $(UPSTREAM_ALU_DIR)/ALU.v $(UPSTREAM_RTL_DIR)/Top_Module_4_ALU.v $(TOP_TB) > $(TOP_CLOG) 2>&1
	@cat $(TOP_CLOG)
	$(VVP) $(TOP_VVP) > $(TOP_RLOG) 2>&1; rc=$$?; cat $(TOP_RLOG); exit $$rc

baseline-fp: | $(SIM_DIR) $(REPORT_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $(FP_VVP) $(UPSTREAM_ALU_DIR)/ALU.v $(FP_TB) > $(FP_CLOG) 2>&1
	@cat $(FP_CLOG)
	$(VVP) $(FP_VVP) > $(FP_RLOG) 2>&1; rc=$$?; cat $(FP_RLOG); exit $$rc

baseline-check-upstream:
	@echo "Upstream commit: $$(git -C reference_upstream rev-parse HEAD)"
	@echo "Upstream short status (empty = clean):"
	@git -C reference_upstream status --short

baseline-clean:
	rm -rf $(SIM_DIR)

# --- Phase 2A Targets ---
int-alu: int-alu-lint int-alu-sim int-alu-synth

int-alu-lint: | $(INT_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(INT_ALU_RTL) > $(INT_ALU_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module integer_alu $(INT_ALU_RTL) >> $(INT_ALU_LINT_LOG) 2>&1
	@cat $(INT_ALU_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

int-alu-sim: | $(INT_ALU_SIM_DIR) $(INT_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(INT_ALU_VVP) $(INT_ALU_RTL) $(INT_ALU_TB) > $(INT_ALU_CLOG) 2>&1
	@cat $(INT_ALU_CLOG)
	$(VVP) $(INT_ALU_VVP) > $(INT_ALU_RLOG) 2>&1; rc=$$?; cat $(INT_ALU_RLOG); exit $$rc

int-alu-synth: | $(INT_ALU_REPORT_DIR)
	$(YOSYS) -l $(INT_ALU_SYNTH_LOG) -p "read_verilog $(INT_ALU_RTL); hierarchy -check -top integer_alu; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(INT_ALU_SYNTH_LOG)"

int-alu-clean:
	rm -rf $(INT_ALU_SIM_DIR)

# --- Phase 2B Targets ---
vec-alu: vec-alu-lint vec-alu-sim vec-alu-synth

vec-alu-lint: | $(VEC_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(VEC_ALU_RTL) > $(VEC_ALU_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_integer_alu $(VEC_ALU_RTL) >> $(VEC_ALU_LINT_LOG) 2>&1
	@cat $(VEC_ALU_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

vec-alu-sim: | $(VEC_ALU_SIM_DIR) $(VEC_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(VEC_ALU_VVP) $(VEC_ALU_RTL) $(VEC_ALU_TB) > $(VEC_ALU_CLOG) 2>&1
	@cat $(VEC_ALU_CLOG)
	$(VVP) $(VEC_ALU_VVP) > $(VEC_ALU_RLOG) 2>&1; rc=$$?; cat $(VEC_ALU_RLOG); exit $$rc

vec-alu-synth: | $(VEC_ALU_REPORT_DIR)
	$(YOSYS) -l $(VEC_ALU_SYNTH_LOG) -p "read_verilog $(VEC_ALU_RTL); hierarchy -check -top vector_integer_alu; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(VEC_ALU_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(VEC_ALU_SYNTH_LOG)  Stats: $(VEC_ALU_STAT_TXT)"

vec-alu-clean:
	rm -rf $(VEC_ALU_SIM_DIR)

# --- Phase 3B Targets ---
fp32-add-sub: fp32-add-sub-vec fp32-add-sub-lint fp32-add-sub-sim fp32-add-sub-synth

fp32-add-sub-vec:
	python3 $(FP_ADDSUB_GEN)

fp32-add-sub-lint: | $(FP_ADDSUB_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FP_ADDSUB_RTL) > $(FP_ADDSUB_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module fp32_add_sub $(FP_ADDSUB_RTL) >> $(FP_ADDSUB_LINT_LOG) 2>&1
	@cat $(FP_ADDSUB_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

fp32-add-sub-sim: | $(FP_ADDSUB_SIM_DIR) $(FP_ADDSUB_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FP_ADDSUB_VVP) $(FP_ADDSUB_RTL) $(FP_ADDSUB_TB) > $(FP_ADDSUB_CLOG) 2>&1
	@cat $(FP_ADDSUB_CLOG)
	$(VVP) $(FP_ADDSUB_VVP) > $(FP_ADDSUB_RLOG) 2>&1; rc=$$?; cat $(FP_ADDSUB_RLOG); exit $$rc

fp32-add-sub-synth: | $(FP_ADDSUB_REPORT_DIR)
	$(YOSYS) -l $(FP_ADDSUB_SYNTH_LOG) -p "read_verilog $(FP_ADDSUB_RTL); hierarchy -check -top fp32_add_sub; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FP_ADDSUB_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(FP_ADDSUB_SYNTH_LOG)  Stats: $(FP_ADDSUB_STAT_TXT)"

fp32-add-sub-clean:
	rm -rf $(FP_ADDSUB_SIM_DIR)

# --- Phase 3C Targets ---
fp32-mul: fp32-mul-vec fp32-mul-lint fp32-mul-sim fp32-mul-synth

fp32-mul-vec:
	python3 $(FP_MUL_GEN)

fp32-mul-lint: | $(FP_MUL_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FP_MUL_RTL) > $(FP_MUL_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module fp32_mul $(FP_MUL_RTL) >> $(FP_MUL_LINT_LOG) 2>&1
	@cat $(FP_MUL_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

fp32-mul-sim: | $(FP_MUL_SIM_DIR) $(FP_MUL_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FP_MUL_VVP) $(FP_MUL_RTL) $(FP_MUL_TB) > $(FP_MUL_CLOG) 2>&1
	@cat $(FP_MUL_CLOG)
	$(VVP) $(FP_MUL_VVP) > $(FP_MUL_RLOG) 2>&1; rc=$$?; cat $(FP_MUL_RLOG); exit $$rc

fp32-mul-synth: | $(FP_MUL_REPORT_DIR)
	$(YOSYS) -l $(FP_MUL_SYNTH_LOG) -p "read_verilog $(FP_MUL_RTL); hierarchy -check -top fp32_mul; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FP_MUL_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(FP_MUL_SYNTH_LOG)  Stats: $(FP_MUL_STAT_TXT)"

fp32-mul-clean:
	rm -rf $(FP_MUL_SIM_DIR)

# --- Phase 3D Targets ---
fp32-to-int32: fp32-to-int32-vec fp32-to-int32-lint fp32-to-int32-sim fp32-to-int32-synth

fp32-to-int32-vec:
	python3 $(FP_CVT_GEN)

fp32-to-int32-lint: | $(FP_CVT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FP_CVT_RTL) > $(FP_CVT_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module fp32_to_int32 $(FP_CVT_RTL) >> $(FP_CVT_LINT_LOG) 2>&1
	@cat $(FP_CVT_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

fp32-to-int32-sim: | $(FP_CVT_SIM_DIR) $(FP_CVT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FP_CVT_VVP) $(FP_CVT_RTL) $(FP_CVT_TB) > $(FP_CVT_CLOG) 2>&1
	@cat $(FP_CVT_CLOG)
	$(VVP) $(FP_CVT_VVP) > $(FP_CVT_RLOG) 2>&1; rc=$$?; cat $(FP_CVT_RLOG); exit $$rc

fp32-to-int32-synth: | $(FP_CVT_REPORT_DIR)
	$(YOSYS) -l $(FP_CVT_SYNTH_LOG) -p "read_verilog $(FP_CVT_RTL); hierarchy -check -top fp32_to_int32; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FP_CVT_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(FP_CVT_SYNTH_LOG)  Stats: $(FP_CVT_STAT_TXT)"

fp32-to-int32-clean:
	rm -rf $(FP_CVT_SIM_DIR)

# --- Phase 3E Targets ---
fp32-div: fp32-div-vec fp32-div-lint fp32-div-sim fp32-div-synth

fp32-div-vec:
	python3 $(FP_DIV_GEN)

fp32-div-lint: | $(FP_DIV_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FP_DIV_RTL) > $(FP_DIV_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module fp32_div $(FP_DIV_RTL) >> $(FP_DIV_LINT_LOG) 2>&1
	@cat $(FP_DIV_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

fp32-div-sim: | $(FP_DIV_SIM_DIR) $(FP_DIV_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FP_DIV_VVP) $(FP_DIV_RTL) $(FP_DIV_TB) > $(FP_DIV_CLOG) 2>&1
	@cat $(FP_DIV_CLOG)
	$(VVP) $(FP_DIV_VVP) > $(FP_DIV_RLOG) 2>&1; rc=$$?; cat $(FP_DIV_RLOG); exit $$rc

fp32-div-synth: | $(FP_DIV_REPORT_DIR)
	$(YOSYS) -l $(FP_DIV_SYNTH_LOG) -p "read_verilog $(FP_DIV_RTL); hierarchy -check -top fp32_div; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FP_DIV_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(FP_DIV_SYNTH_LOG)  Stats: $(FP_DIV_STAT_TXT)"

fp32-div-clean:
	rm -rf $(FP_DIV_SIM_DIR)

# --- Phase 3F.1 Targets ---
unified-alu: unified-alu-vec unified-alu-lint unified-alu-sim unified-alu-synth

unified-alu-vec:
	python3 $(UNI_ALU_GEN)

unified-alu-lint: | $(UNI_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(UNI_ALU_RTL) > $(UNI_ALU_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module unified_alu $(UNI_ALU_RTL) >> $(UNI_ALU_LINT_LOG) 2>&1
	@cat $(UNI_ALU_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

unified-alu-sim: | $(UNI_ALU_SIM_DIR) $(UNI_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(UNI_ALU_VVP) $(UNI_ALU_RTL) $(UNI_ALU_TB) > $(UNI_ALU_CLOG) 2>&1
	@cat $(UNI_ALU_CLOG)
	$(VVP) $(UNI_ALU_VVP) > $(UNI_ALU_RLOG) 2>&1; rc=$$?; cat $(UNI_ALU_RLOG); exit $$rc

unified-alu-synth: | $(UNI_ALU_REPORT_DIR)
	$(YOSYS) -l $(UNI_ALU_SYNTH_LOG) -p "read_verilog $(UNI_ALU_RTL); hierarchy -check -top unified_alu; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(UNI_ALU_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(UNI_ALU_SYNTH_LOG)  Stats: $(UNI_ALU_STAT_TXT)"

unified-alu-clean:
	rm -rf $(UNI_ALU_SIM_DIR)

# --- Phase 3F.2 Targets ---
vec-unified: vec-unified-vec vec-unified-lint vec-unified-sim vec-unified-synth

vec-unified-vec:
	python3 $(VUNI_ALU_GEN)

vec-unified-lint: | $(VUNI_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(VUNI_ALU_RTL) > $(VUNI_ALU_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_unified_alu $(VUNI_ALU_RTL) >> $(VUNI_ALU_LINT_LOG) 2>&1
	@cat $(VUNI_ALU_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

vec-unified-sim: | $(VUNI_ALU_SIM_DIR) $(VUNI_ALU_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(VUNI_ALU_VVP) $(VUNI_ALU_RTL) $(VUNI_ALU_TB) > $(VUNI_ALU_CLOG) 2>&1
	@cat $(VUNI_ALU_CLOG)
	$(VVP) $(VUNI_ALU_VVP) > $(VUNI_ALU_RLOG) 2>&1; rc=$$?; cat $(VUNI_ALU_RLOG); exit $$rc

vec-unified-synth: | $(VUNI_ALU_REPORT_DIR)
	$(YOSYS) -l $(VUNI_ALU_SYNTH_LOG) -p "read_verilog $(VUNI_ALU_RTL); hierarchy -check -top vector_unified_alu; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(VUNI_ALU_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(VUNI_ALU_SYNTH_LOG)  Stats: $(VUNI_ALU_STAT_TXT)"

vec-unified-clean:
	rm -rf $(VUNI_ALU_SIM_DIR)

# --- Phase 4B Targets ---
caravel-wrapper: caravel-wrapper-lint caravel-wrapper-sim

caravel-wrapper-lint: | $(CW_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null -f $(CW_FLIST) > $(CW_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall -Wno-EOFNEWLINE --language 1364-2001 --top-module user_project_wrapper $(CW_DEFS) $(CW_RTL) >> $(CW_LINT_LOG) 2>&1
	@cat $(CW_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall -Wno-EOFNEWLINE for upstream defines.v)."

caravel-wrapper-sim: | $(CW_SIM_DIR) $(CW_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(CW_VVP) -f $(CW_FLIST) $(CW_TB) > $(CW_CLOG) 2>&1
	@cat $(CW_CLOG)
	$(VVP) $(CW_VVP) > $(CW_RLOG) 2>&1; rc=$$?; cat $(CW_RLOG); exit $$rc

caravel-wrapper-clean:
	rm -rf $(CW_SIM_DIR)

# --- Phase 4C Targets ---
mmio: mmio-vec mmio-lint mmio-sim mmio-synth

mmio-vec:
	python3 $(MMIO_GEN)

mmio-lint: | $(MMIO_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(MMIO_RTL) > $(MMIO_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_accel_mmio $(MMIO_RTL) >> $(MMIO_LINT_LOG) 2>&1
	@cat $(MMIO_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

mmio-sim: | $(MMIO_SIM_DIR) $(MMIO_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(MMIO_VVP) $(MMIO_RTL) $(MMIO_TB) > $(MMIO_CLOG) 2>&1
	@cat $(MMIO_CLOG)
	$(VVP) $(MMIO_VVP) > $(MMIO_RLOG) 2>&1; rc=$$?; cat $(MMIO_RLOG); exit $$rc

mmio-synth: | $(MMIO_REPORT_DIR)
	$(YOSYS) -l $(MMIO_SYNTH_LOG) -p "read_verilog $(MMIO_RTL); hierarchy -check -top vector_accel_mmio; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(MMIO_STAT_TXT) stat; check -assert"
	@echo "Yosys synthesis complete. Log: $(MMIO_SYNTH_LOG)  Stats: $(MMIO_STAT_TXT)"

mmio-clean:
	rm -rf $(MMIO_SIM_DIR)

# --- Phase 4D Targets ---
soc-smoke: soc-firmware soc-lint soc-sim soc-check

soc-firmware: | $(SOC_SIM_DIR) $(SOC_REPORT_DIR)
	$(RISCV_GCC) $(RISCV_FLAGS) -o $(SOC_POS_ELF) $(SOC_FW_DIR)/smoke.S > $(SOC_FW_LOG) 2>&1
	$(RISCV_OBJCOPY) -O binary $(SOC_POS_ELF) $(SOC_POS_BIN) >> $(SOC_FW_LOG) 2>&1
	python3 $(SOC_FW_DIR)/bin2hex.py $(SOC_POS_BIN) $(SOC_POS_HEX) 4096 >> $(SOC_FW_LOG) 2>&1
	$(RISCV_OBJDUMP) -d -M no-aliases,numeric $(SOC_POS_ELF) > $(SOC_POS_DIS)
	$(RISCV_GCC) $(RISCV_FLAGS) -o $(SOC_NEG_ELF) $(SOC_FW_DIR)/smoke_neg.S >> $(SOC_FW_LOG) 2>&1
	$(RISCV_OBJCOPY) -O binary $(SOC_NEG_ELF) $(SOC_NEG_BIN) >> $(SOC_FW_LOG) 2>&1
	python3 $(SOC_FW_DIR)/bin2hex.py $(SOC_NEG_BIN) $(SOC_NEG_HEX) 4096 >> $(SOC_FW_LOG) 2>&1
	$(RISCV_OBJDUMP) -d -M no-aliases,numeric $(SOC_NEG_ELF) > $(SOC_NEG_DIS)
	$(RISCV_SIZE) $(SOC_POS_ELF) $(SOC_NEG_ELF) >> $(SOC_FW_LOG) 2>&1
	@cat $(SOC_FW_LOG)

soc-lint: | $(SOC_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(SOC_RTL) > $(SOC_LINT_FULL_LOG) 2>&1; \
	 irc=$$?; echo "=== iverilog exit code: $$irc ===" >> $(SOC_LINT_FULL_LOG); \
	 echo "=== Verilator lint (full SoC including third_party/picorv32) ===" >> $(SOC_LINT_FULL_LOG); \
	 $(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module mini_soc_top $(SOC_RTL) >> $(SOC_LINT_FULL_LOG) 2>&1; \
	 vrc=$$?; echo "Full SoC verilator exit code: $$vrc" >> $(SOC_LINT_FULL_LOG)
	$(IVERILOG) -g2001 -Wall -t null rtl/soc/mini_soc_ram.v > $(SOC_LINT_OWN_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module mini_soc_ram rtl/soc/mini_soc_ram.v >> $(SOC_LINT_OWN_LOG) 2>&1
	@echo "--- Our mini_soc_ram.v lint ---"
	@cat $(SOC_LINT_OWN_LOG)
	@echo "--- Full SoC lint summary (see $(SOC_LINT_FULL_LOG)) ---"
	@grep -E "Warning|Error|exit code" $(SOC_LINT_FULL_LOG) || echo "No warnings/errors in full SoC lint."

soc-sim: soc-firmware | $(SOC_SIM_DIR) $(SOC_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -DFW_HEX=\"$(SOC_POS_HEX)\" -DVCD_FILE=\"$(SOC_POS_VCD)\" -o $(SOC_POS_VVP) $(SOC_RTL) $(SOC_TB) > $(SOC_POS_CLOG) 2>&1
	@cat $(SOC_POS_CLOG)
	$(VVP) $(SOC_POS_VVP) > $(SOC_POS_RLOG) 2>&1; rc=$$?; cat $(SOC_POS_RLOG); exit $$rc
	$(IVERILOG) -g2001 -Wall -DFW_HEX=\"$(SOC_NEG_HEX)\" -DVCD_FILE=\"$(SOC_NEG_VCD)\" -o $(SOC_NEG_VVP) $(SOC_RTL) $(SOC_TB) > $(SOC_NEG_CLOG) 2>&1
	@cat $(SOC_NEG_CLOG)
	@$(VVP) $(SOC_NEG_VVP) > $(SOC_NEG_RLOG) 2>&1; rc=$$?; \
	 cat $(SOC_NEG_RLOG); \
	 if [ $$rc -eq 0 ]; then \
	   echo "ERROR: Negative smoke test unexpectedly PASSED (exit 0)!"; exit 1; \
	 else \
	   echo "OK: Negative smoke test correctly FAILED with exit code $$rc."; \
	 fi

soc-check: | $(SOC_REPORT_DIR)
	$(YOSYS) -l $(SOC_CHECK_LOG) -p "read_verilog -DSYNTHESIS $(SOC_RTL); hierarchy -check -top mini_soc_top; proc; opt; check -assert; tee -o $(SOC_CHECK_STAT) stat"
	@echo "Yosys hierarchical structural check complete (RAM preserved as memory). Log: $(SOC_CHECK_LOG)  Stats: $(SOC_CHECK_STAT)"

soc-clean:
	rm -rf $(SOC_SIM_DIR)

# --- Phase 4E.1 Targets ---
soc-c-test: soc-c-firmware soc-c-sim soc-c-negative

soc-c-firmware: | $(SOC_C_DIR) $(SOC_C_REPORT_DIR)
	python3 firmware/gen_c_test_vectors.py > $(SOC_C_FW_LOG) 2>&1
	@set -e; \
	for pair in \
	  "test_suite_int:$(SOC_C_INT_SRC)" \
	  "test_suite_fp:$(SOC_C_FP_SRC)" \
	  "neg_bus_err:$(SOC_C_NEG_BUS)" \
	  "neg_illegal_insn:$(SOC_C_NEG_ILL)" \
	  "neg_misalign:$(SOC_C_NEG_MIS)" \
	  "neg_corrupt_expect:$(SOC_C_NEG_COR)"; do \
	  name=$${pair%%:*}; src=$${pair#*:}; \
	  $(RISCV_GCC) $(SOC_C_FLAGS) -Wl,-Map,$(SOC_C_DIR)/$$name.map -o $(SOC_C_DIR)/$$name.elf $(SOC_C_START) $(SOC_C_DRV) $$src >> $(SOC_C_FW_LOG) 2>&1; \
	  $(RISCV_OBJCOPY) -O binary $(SOC_C_DIR)/$$name.elf $(SOC_C_DIR)/$$name.bin >> $(SOC_C_FW_LOG) 2>&1; \
	  python3 firmware/bin2hex.py $(SOC_C_DIR)/$$name.bin $(SOC_C_DIR)/$$name.hex 4096 >> $(SOC_C_FW_LOG) 2>&1; \
	  $(RISCV_OBJDUMP) -d -M no-aliases,numeric $(SOC_C_DIR)/$$name.elf > $(SOC_C_DIR)/$$name.dis; \
	done
	$(RISCV_SIZE) $(SOC_C_DIR)/test_suite_int.elf $(SOC_C_DIR)/test_suite_fp.elf $(SOC_C_DIR)/neg_bus_err.elf $(SOC_C_DIR)/neg_illegal_insn.elf $(SOC_C_DIR)/neg_misalign.elf $(SOC_C_DIR)/neg_corrupt_expect.elf >> $(SOC_C_FW_LOG) 2>&1
	@cat $(SOC_C_FW_LOG)

soc-c-sim: soc-c-firmware | $(SOC_C_DIR) $(SOC_C_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"INT_AND_PROTO\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/test_suite_int.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_int.vcd\" \
	  -DEXP_HEX=\"$(SOC_C_INT_EXP)\" \
	  -DEXP_COUNT=88 \
	  "-DEXP_OP_MASK=$(INT_OP_MASK)" \
	  -DEXPECT_MODE=0 \
	  -DALLOW_PROTO_ERR=1 \
	  -DMAX_CYCLES=300000 \
	  -o $(SOC_C_DIR)/tb_int.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_int.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_int.vvp > $(SOC_C_INT_RLOG) 2>&1; rc=$$?; cat $(SOC_C_INT_RLOG); exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"FP32_AND_SEP\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/test_suite_fp.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_fp.vcd\" \
	  -DEXP_HEX=\"$(SOC_C_FP_EXP)\" \
	  -DEXP_COUNT=40 \
	  "-DEXP_OP_MASK=$(FP_OP_MASK)" \
	  -DEXPECT_MODE=0 \
	  -DALLOW_PROTO_ERR=1 \
	  -DMAX_CYCLES=300000 \
	  -o $(SOC_C_DIR)/tb_fp.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_fp.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_fp.vvp > $(SOC_C_FP_RLOG) 2>&1; rc=$$?; cat $(SOC_C_FP_RLOG); exit $$rc

soc-c-negative: soc-c-firmware | $(SOC_C_DIR) $(SOC_C_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"NEG_BUS_ERR\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/neg_bus_err.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_neg_bus.vcd\" \
	  -DEXPECT_MODE=1 -DMAX_CYCLES=20000 \
	  -o $(SOC_C_DIR)/tb_neg_bus.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_bus.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_neg_bus.vvp > $(SOC_C_NEGB_RLOG) 2>&1; rc=$$?; cat $(SOC_C_NEGB_RLOG); exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"NEG_ILLEGAL_INSN\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/neg_illegal_insn.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_neg_ill.vcd\" \
	  -DEXPECT_MODE=2 -DMAX_CYCLES=20000 \
	  -o $(SOC_C_DIR)/tb_neg_ill.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_ill.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_neg_ill.vvp > $(SOC_C_NEGI_RLOG) 2>&1; rc=$$?; cat $(SOC_C_NEGI_RLOG); exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"NEG_MISALIGN\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/neg_misalign.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_neg_mis.vcd\" \
	  -DEXPECT_MODE=3 -DMAX_CYCLES=20000 \
	  -o $(SOC_C_DIR)/tb_neg_mis.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_mis.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_neg_mis.vvp > $(SOC_C_NEGM_RLOG) 2>&1; rc=$$?; cat $(SOC_C_NEGM_RLOG); exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"NEG_CORRUPT_EXPECT\" \
	  -DFW_HEX=\"$(SOC_C_DIR)/neg_corrupt_expect.hex\" \
	  -DVCD_FILE=\"$(SOC_C_DIR)/tb_mini_soc_c_neg_cor.vcd\" \
	  -DEXPECT_MODE=4 -DMAX_CYCLES=20000 \
	  -o $(SOC_C_DIR)/tb_neg_cor.vvp $(SOC_RTL) $(SOC_C_TB) > $(SOC_C_REPORT_DIR)/tb_mini_soc_c_neg_cor.compile.log 2>&1
	$(VVP) $(SOC_C_DIR)/tb_neg_cor.vvp > $(SOC_C_NEGC_RLOG) 2>&1; rc=$$?; cat $(SOC_C_NEGC_RLOG); exit $$rc

soc-c-clean:
	rm -rf $(SOC_C_DIR)

# --- Phase 4E.2 Targets ---
soc-bench-test: soc-bench-firmware soc-bench-sim

soc-bench-firmware: | $(BENCH_SIM_DIR) $(BENCH_REPORT_DIR)
	python3 firmware/bench/gen_demo_vectors.py > $(BENCH_FW_LOG) 2>&1
	@set -e; \
	for name in bench_add_xor bench_mul_dot bench_demo_apps bench_rep_wave; do \
	  $(RISCV_GCC) $(BENCH_FLAGS) -Wl,-Map,$(BENCH_SIM_DIR)/$$name.map -o $(BENCH_SIM_DIR)/$$name.elf $(BENCH_START) $(BENCH_DRV) firmware/bench/$$name.c -lgcc >> $(BENCH_FW_LOG) 2>&1; \
	  $(RISCV_OBJCOPY) -O binary $(BENCH_SIM_DIR)/$$name.elf $(BENCH_SIM_DIR)/$$name.bin >> $(BENCH_FW_LOG) 2>&1; \
	  python3 firmware/bin2hex.py $(BENCH_SIM_DIR)/$$name.bin $(BENCH_SIM_DIR)/$$name.hex 4096 >> $(BENCH_FW_LOG) 2>&1; \
	  $(RISCV_OBJDUMP) -d -M no-aliases,numeric $(BENCH_SIM_DIR)/$$name.elf > $(BENCH_SIM_DIR)/$$name.dis; \
	done
	$(RISCV_SIZE) $(BENCH_SIM_DIR)/bench_add_xor.elf $(BENCH_SIM_DIR)/bench_mul_dot.elf $(BENCH_SIM_DIR)/bench_demo_apps.elf $(BENCH_SIM_DIR)/bench_rep_wave.elf >> $(BENCH_FW_LOG) 2>&1
	@cat $(BENCH_FW_LOG)

soc-bench-sim: soc-bench-firmware | $(BENCH_SIM_DIR) $(BENCH_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"BENCH_ADD_XOR\" \
	  -DFW_HEX=\"$(BENCH_SIM_DIR)/bench_add_xor.hex\" \
	  -DEXP_SUITE_ID=1 -DEXP_ENTRIES=8 -DEXP_EXECS=510 -DMAX_CYCLES=5000000 \
	  -o $(BENCH_SIM_DIR)/tb_bench_add_xor.vvp $(SOC_RTL) $(BENCH_TB) > $(BENCH_REPORT_DIR)/bench_add_xor.compile.log 2>&1
	$(VVP) $(BENCH_SIM_DIR)/tb_bench_add_xor.vvp > $(BENCH_REPORT_DIR)/bench_add_xor.run.log 2>&1; rc=$$?; cat $(BENCH_REPORT_DIR)/bench_add_xor.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"BENCH_MUL_DOT\" \
	  -DFW_HEX=\"$(BENCH_SIM_DIR)/bench_mul_dot.hex\" \
	  -DEXP_SUITE_ID=2 -DEXP_ENTRIES=8 -DEXP_EXECS=510 -DMAX_CYCLES=8000000 \
	  -o $(BENCH_SIM_DIR)/tb_bench_mul_dot.vvp $(SOC_RTL) $(BENCH_TB) > $(BENCH_REPORT_DIR)/bench_mul_dot.compile.log 2>&1
	$(VVP) $(BENCH_SIM_DIR)/tb_bench_mul_dot.vvp > $(BENCH_REPORT_DIR)/bench_mul_dot.run.log 2>&1; rc=$$?; cat $(BENCH_REPORT_DIR)/bench_mul_dot.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DSUITE_NAME=\"BENCH_DEMO_APPS\" \
	  -DFW_HEX=\"$(BENCH_SIM_DIR)/bench_demo_apps.hex\" \
	  -DEXP_SUITE_ID=3 -DEXP_ENTRIES=2 -DEXP_EXECS=17 -DMAX_CYCLES=500000 \
	  -o $(BENCH_SIM_DIR)/tb_bench_demo_apps.vvp $(SOC_RTL) $(BENCH_TB) > $(BENCH_REPORT_DIR)/bench_demo_apps.compile.log 2>&1
	$(VVP) $(BENCH_SIM_DIR)/tb_bench_demo_apps.vvp > $(BENCH_REPORT_DIR)/bench_demo_apps.run.log 2>&1; rc=$$?; cat $(BENCH_REPORT_DIR)/bench_demo_apps.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall \
	  -DDUMP_VCD \
	  -DSUITE_NAME=\"BENCH_REP_WAVE\" \
	  -DFW_HEX=\"$(BENCH_SIM_DIR)/bench_rep_wave.hex\" \
	  -DVCD_FILE=\"$(BENCH_SIM_DIR)/bench_rep_wave.vcd\" \
	  -DEXP_SUITE_ID=4 -DEXP_ENTRIES=2 -DEXP_EXECS=8 -DMAX_CYCLES=500000 \
	  -o $(BENCH_SIM_DIR)/tb_bench_rep_wave.vvp $(SOC_RTL) $(BENCH_TB) > $(BENCH_REPORT_DIR)/bench_rep_wave.compile.log 2>&1
	$(VVP) $(BENCH_SIM_DIR)/tb_bench_rep_wave.vvp > $(BENCH_REPORT_DIR)/bench_rep_wave.run.log 2>&1; rc=$$?; cat $(BENCH_REPORT_DIR)/bench_rep_wave.run.log; exit $$rc
	python3 firmware/bench/parse_bench_csv.py

soc-bench-clean:
	rm -rf $(BENCH_SIM_DIR)

# --- Phase 5B.1 Targets ---
fp32-div-iter: fp32-div-iter-lint fp32-div-iter-sim fp32-div-iter-synth

fp32-div-iter-lint: | $(FP_DIVI_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FP_DIVI_RTL) > $(FP_DIVI_LINT_LOG) 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module fp32_div_iterative $(FP_DIVI_RTL) >> $(FP_DIVI_LINT_LOG) 2>&1
	@cat $(FP_DIVI_LINT_LOG)
	@echo "Lint PASSED (iverilog -g2001 -Wall + verilator --lint-only -Wall)."

fp32-div-iter-sim: | $(FP_DIVI_SIM_DIR) $(FP_DIVI_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FP_DIVI_VVP) $(FP_DIVI_RTL) $(FP_DIVI_REF_RTL) $(FP_DIVI_TB) > $(FP_DIVI_CLOG) 2>&1
	@cat $(FP_DIVI_CLOG)
	$(VVP) $(FP_DIVI_VVP) > $(FP_DIVI_RLOG) 2>&1; rc=$$?; cat $(FP_DIVI_RLOG); exit $$rc

fp32-div-iter-synth: | $(FP_DIVI_REPORT_DIR)
	$(YOSYS) -l $(FP_DIVI_SYNTH_LOG) -p "read_verilog $(FP_DIVI_RTL); hierarchy -check -top fp32_div_iterative; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FP_DIVI_STAT_TXT) stat; check -assert; flatten; opt; tee -o $(FP_DIVI_LTP_TXT) ltp -noff"
	@echo "Yosys synthesis complete. Log: $(FP_DIVI_SYNTH_LOG)  Stats: $(FP_DIVI_STAT_TXT)  LTP: $(FP_DIVI_LTP_TXT)"

fp32-div-iter-clean:
	rm -rf $(FP_DIVI_SIM_DIR)

# --- Phase 5B.2 Targets ---
opt-integration: opt-alu-lint opt-alu-sim opt-alu-synth opt-vector-lint opt-vector-sim opt-vector-synth opt-mmio-lint opt-mmio-sim opt-mmio-synth opt-soc-smoke opt-soc-c-test opt-soc-check

opt-alu-lint: | $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(OPT_ALU_RTL) > $(OPT_REPORT_DIR)/unified_alu_opt.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module unified_alu_opt $(OPT_ALU_RTL) >> $(OPT_REPORT_DIR)/unified_alu_opt.lint.log 2>&1
	@cat $(OPT_REPORT_DIR)/unified_alu_opt.lint.log
	@echo "opt-alu-lint PASSED."

opt-alu-sim: | $(OPT_SIM_DIR) $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(OPT_SIM_DIR)/tb_unified_alu_opt.vvp $(OPT_ALU_RTL) tb/optimized/tb_unified_alu_opt.v > $(OPT_REPORT_DIR)/tb_unified_alu_opt.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_unified_alu_opt.vvp > $(OPT_REPORT_DIR)/tb_unified_alu_opt.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_unified_alu_opt.run.log; exit $$rc

opt-alu-synth: | $(OPT_REPORT_DIR)
	$(YOSYS) -l $(OPT_REPORT_DIR)/unified_alu_opt.yosys.log -p "read_verilog $(OPT_ALU_RTL); hierarchy -check -top unified_alu_opt; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(OPT_REPORT_DIR)/unified_alu_opt.stat.txt stat; check -assert"
	@echo "opt-alu-synth complete."

opt-vector-lint: | $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(OPT_VEC_RTL) > $(OPT_REPORT_DIR)/vector_unified_alu_opt.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_unified_alu_opt $(OPT_VEC_RTL) >> $(OPT_REPORT_DIR)/vector_unified_alu_opt.lint.log 2>&1
	@cat $(OPT_REPORT_DIR)/vector_unified_alu_opt.lint.log
	@echo "opt-vector-lint PASSED."

opt-vector-sim: | $(OPT_SIM_DIR) $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(OPT_SIM_DIR)/tb_vector_unified_alu_opt.vvp $(OPT_VEC_RTL) tb/optimized/tb_vector_unified_alu_opt.v > $(OPT_REPORT_DIR)/tb_vector_unified_alu_opt.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_vector_unified_alu_opt.vvp > $(OPT_REPORT_DIR)/tb_vector_unified_alu_opt.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_vector_unified_alu_opt.run.log; exit $$rc

opt-vector-synth: | $(OPT_REPORT_DIR)
	$(YOSYS) -l $(OPT_REPORT_DIR)/vector_unified_alu_opt.yosys.log -p "read_verilog $(OPT_VEC_RTL); hierarchy -check -top vector_unified_alu_opt; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(OPT_REPORT_DIR)/vector_unified_alu_opt.stat.txt stat; check -assert"
	@echo "opt-vector-synth complete."

opt-mmio-lint: | $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(OPT_MMIO_RTL) > $(OPT_REPORT_DIR)/vector_accel_mmio_opt.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_accel_mmio_opt $(OPT_MMIO_RTL) >> $(OPT_REPORT_DIR)/vector_accel_mmio_opt.lint.log 2>&1
	@cat $(OPT_REPORT_DIR)/vector_accel_mmio_opt.lint.log
	@echo "opt-mmio-lint PASSED."

opt-mmio-sim: | $(OPT_SIM_DIR) $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(OPT_SIM_DIR)/tb_vector_accel_mmio_opt.vvp $(OPT_MMIO_RTL) tb/optimized/tb_vector_accel_mmio_opt.v > $(OPT_REPORT_DIR)/tb_vector_accel_mmio_opt.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_vector_accel_mmio_opt.vvp > $(OPT_REPORT_DIR)/tb_vector_accel_mmio_opt.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_vector_accel_mmio_opt.run.log; exit $$rc

opt-mmio-synth: | $(OPT_REPORT_DIR)
	$(YOSYS) -l $(OPT_REPORT_DIR)/vector_accel_mmio_opt.yosys.log -p "read_verilog $(OPT_MMIO_RTL); hierarchy -check -top vector_accel_mmio_opt; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(OPT_REPORT_DIR)/vector_accel_mmio_opt.stat.txt stat; check -assert"
	@echo "opt-mmio-synth complete."

opt-soc-smoke: | $(OPT_SIM_DIR) $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_SMOKE\" -DFW_HEX=\"sim/soc/smoke.hex\" -DEXP_COUNT=0 -DEXPECT_MODE=0 -DMAX_CYCLES=50000 -o $(OPT_SIM_DIR)/tb_opt_smoke.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_smoke.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_smoke.vvp > $(OPT_REPORT_DIR)/tb_opt_smoke.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_smoke.run.log; exit $$rc

opt-soc-c-test: | $(OPT_SIM_DIR) $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_C_INT\" -DFW_HEX=\"sim/soc_c/test_suite_int.hex\" -DEXP_HEX=\"tb/soc/c_expected_int.hex\" -DEXP_COUNT=88 "-DEXP_OP_MASK=16'hFDF0" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(OPT_SIM_DIR)/tb_opt_c_int.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_c_int.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_c_int.vvp > $(OPT_REPORT_DIR)/tb_opt_c_int.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_c_int.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DDUMP_CPU_FDIV_VCD -DVCD_FILE=\"$(OPT_SIM_DIR)/soc_cpu_fdiv.vcd\" -DSUITE_NAME=\"OPT_C_FP\" -DFW_HEX=\"sim/soc_c/test_suite_fp.hex\" -DEXP_HEX=\"tb/soc/c_expected_fp.hex\" -DEXP_COUNT=40 "-DEXP_OP_MASK=16'h020F" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(OPT_SIM_DIR)/tb_opt_c_fp.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_c_fp.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_c_fp.vvp > $(OPT_REPORT_DIR)/tb_opt_c_fp.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_c_fp.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_NEG_BUS\" -DFW_HEX=\"sim/soc_c/neg_bus_err.hex\" -DEXPECT_MODE=1 -DMAX_CYCLES=20000 -o $(OPT_SIM_DIR)/tb_opt_neg_bus.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_neg_bus.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_neg_bus.vvp > $(OPT_REPORT_DIR)/tb_opt_neg_bus.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_neg_bus.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_NEG_ILL\" -DFW_HEX=\"sim/soc_c/neg_illegal_insn.hex\" -DEXPECT_MODE=2 -DMAX_CYCLES=20000 -o $(OPT_SIM_DIR)/tb_opt_neg_ill.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_neg_ill.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_neg_ill.vvp > $(OPT_REPORT_DIR)/tb_opt_neg_ill.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_neg_ill.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_NEG_MIS\" -DFW_HEX=\"sim/soc_c/neg_misalign.hex\" -DEXPECT_MODE=3 -DMAX_CYCLES=20000 -o $(OPT_SIM_DIR)/tb_opt_neg_mis.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_neg_mis.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_neg_mis.vvp > $(OPT_REPORT_DIR)/tb_opt_neg_mis.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_neg_mis.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_NEG_COR\" -DFW_HEX=\"sim/soc_c/neg_corrupt_expect.hex\" -DEXPECT_MODE=4 -DMAX_CYCLES=20000 -o $(OPT_SIM_DIR)/tb_opt_neg_cor.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_neg_cor.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_neg_cor.vvp > $(OPT_REPORT_DIR)/tb_opt_neg_cor.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_neg_cor.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"OPT_FP32_DEMO\" -DFW_HEX=\"sim/bench/bench_demo_apps.hex\" -DEXPECT_MODE=5 -DMAX_CYCLES=500000 -o $(OPT_SIM_DIR)/tb_opt_demo.vvp $(OPT_SOC_RTL) tb/optimized/tb_mini_soc_opt.v > $(OPT_REPORT_DIR)/tb_opt_demo.compile.log 2>&1
	$(VVP) $(OPT_SIM_DIR)/tb_opt_demo.vvp > $(OPT_REPORT_DIR)/tb_opt_demo.run.log 2>&1; rc=$$?; cat $(OPT_REPORT_DIR)/tb_opt_demo.run.log; exit $$rc

opt-soc-check: | $(OPT_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(OPT_SOC_RTL) > $(OPT_REPORT_DIR)/mini_soc_top_opt.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module mini_soc_top_opt $(OPT_SOC_RTL) >> $(OPT_REPORT_DIR)/mini_soc_top_opt.lint.log 2>&1; \
	 vrc=$$?; echo "Full opt SoC verilator exit code: $$vrc" >> $(OPT_REPORT_DIR)/mini_soc_top_opt.lint.log
	$(YOSYS) -l $(OPT_REPORT_DIR)/mini_soc_top_opt.yosys_check.log -p "read_verilog -DSYNTHESIS $(OPT_SOC_RTL); hierarchy -check -top mini_soc_top_opt; proc; opt; check -assert; tee -o $(OPT_REPORT_DIR)/mini_soc_top_opt.yosys_stat.txt stat"
	@echo "opt-soc-check complete."

opt-clean:
	rm -rf $(OPT_SIM_DIR)

$(SIM_DIR) $(REPORT_DIR) $(INT_ALU_SIM_DIR) $(INT_ALU_REPORT_DIR) $(VEC_ALU_SIM_DIR) $(VEC_ALU_REPORT_DIR) $(FP_ADDSUB_SIM_DIR) $(FP_ADDSUB_REPORT_DIR) $(FP_MUL_SIM_DIR) $(FP_MUL_REPORT_DIR) $(FP_CVT_SIM_DIR) $(FP_CVT_REPORT_DIR) $(FP_DIV_SIM_DIR) $(FP_DIV_REPORT_DIR) $(UNI_ALU_SIM_DIR) $(UNI_ALU_REPORT_DIR) $(VUNI_ALU_SIM_DIR) $(VUNI_ALU_REPORT_DIR) $(CW_SIM_DIR) $(CW_REPORT_DIR) $(MMIO_SIM_DIR) $(MMIO_REPORT_DIR) $(SOC_SIM_DIR) $(SOC_REPORT_DIR) $(SOC_C_DIR) $(BENCH_SIM_DIR) $(BENCH_REPORT_DIR) $(FP_DIVI_SIM_DIR) $(FP_DIVI_REPORT_DIR) $(OPT_SIM_DIR) $(OPT_REPORT_DIR):
	mkdir -p $@

# ============================================================================
# Phase 5B.3 Targets (Additive — preserves all prior targets untouched)
# ============================================================================
FAST_SIM_DIR    := sim/fast
FAST_REPORT_DIR := reports/physical/fast
FAST_BENCH_DIR  := reports/benchmark/phase5b3

FAST_MMIO_RTL    := $(OPT_VEC_RTL) rtl/optimized/vector_accel_mmio_fast.v
FAST_SOC_OWN_RTL := $(FAST_MMIO_RTL) rtl/soc/mini_soc_ram.v rtl/optimized/mini_soc_top_fast.v
FAST_SOC_RTL     := $(PICORV32_RTL) $(FAST_SOC_OWN_RTL)

FAST_C_FLAGS     := -march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin -fno-common -msmall-data-limit=0 -O2 -Wall -Wextra -Werror -Ifirmware/driver -Ifirmware/tests -Wl,-T,firmware/c_link.ld -Wl,--gc-sections -Wl,--no-relax
FAST_B_FLAGS     := -march=rv32i -mabi=ilp32 -ffreestanding -nostdlib -nostartfiles -fno-builtin -fno-common -msmall-data-limit=0 -O2 -Wall -Wextra -Werror -Ifirmware/driver -Ifirmware/bench -Wl,-T,firmware/bench/bench_link.ld -Wl,--gc-sections -Wl,--no-relax
FAST_DRV_SRCS    := firmware/driver/vector_accel.c firmware/driver/vector_accel_fast.c
FAST_SOC_TB      := tb/optimized/tb_mini_soc_fast.v

.PHONY: fast-integration fast-mmio-lint fast-mmio-sim fast-mmio-synth fast-soc-smoke fast-soc-c-test fast-bench-firmware fast-bench-sim fast-soc-check fast-clean

$(FAST_SIM_DIR) $(FAST_REPORT_DIR) $(FAST_BENCH_DIR):
	mkdir -p $@

fast-integration: fast-mmio-lint fast-mmio-sim fast-mmio-synth fast-soc-smoke fast-soc-c-test fast-bench-firmware fast-bench-sim fast-soc-check

fast-mmio-lint: | $(FAST_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FAST_MMIO_RTL) > $(FAST_REPORT_DIR)/vector_accel_mmio_fast.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module vector_accel_mmio_fast $(FAST_MMIO_RTL) >> $(FAST_REPORT_DIR)/vector_accel_mmio_fast.lint.log 2>&1
	@cat $(FAST_REPORT_DIR)/vector_accel_mmio_fast.lint.log
	@echo "fast-mmio-lint PASSED."

fast-mmio-sim: | $(FAST_SIM_DIR) $(FAST_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -o $(FAST_SIM_DIR)/tb_vector_accel_mmio_fast.vvp $(FAST_MMIO_RTL) tb/optimized/tb_vector_accel_mmio_fast.v > $(FAST_REPORT_DIR)/tb_vector_accel_mmio_fast.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_vector_accel_mmio_fast.vvp > $(FAST_REPORT_DIR)/tb_vector_accel_mmio_fast.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_vector_accel_mmio_fast.run.log; exit $$rc

fast-mmio-synth: | $(FAST_REPORT_DIR)
	$(YOSYS) -l $(FAST_REPORT_DIR)/vector_accel_mmio_fast.yosys.log -p "read_verilog $(FAST_MMIO_RTL); hierarchy -check -top vector_accel_mmio_fast; proc; opt; check -assert; fsm; opt; memory; opt; techmap; opt; tee -o $(FAST_REPORT_DIR)/vector_accel_mmio_fast.stat.txt stat; check -assert"
	@echo "fast-mmio-synth complete."

fast-soc-smoke: | $(FAST_SIM_DIR) $(FAST_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_SMOKE\" -DFW_HEX=\"sim/soc/smoke.hex\" -DEXPECT_MODE=0 -DMAX_CYCLES=50000 -o $(FAST_SIM_DIR)/tb_fast_smoke.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_smoke.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_smoke.vvp > $(FAST_REPORT_DIR)/tb_fast_smoke.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_smoke.run.log; exit $$rc

fast-soc-c-test: | $(FAST_SIM_DIR) $(FAST_REPORT_DIR)
	@set -e; \
	for name in test_fast_int test_fast_fp; do \
	  $(RISCV_GCC) $(FAST_C_FLAGS) -Wl,-Map,$(FAST_SIM_DIR)/$$name.map -o $(FAST_SIM_DIR)/$$name.elf $(SOC_C_START) $(FAST_DRV_SRCS) firmware/tests_fast/$$name.c > $(FAST_REPORT_DIR)/$$name.compile_fw.log 2>&1; \
	  $(RISCV_OBJCOPY) -O binary $(FAST_SIM_DIR)/$$name.elf $(FAST_SIM_DIR)/$$name.bin >> $(FAST_REPORT_DIR)/$$name.compile_fw.log 2>&1; \
	  python3 firmware/bin2hex.py $(FAST_SIM_DIR)/$$name.bin $(FAST_SIM_DIR)/$$name.hex 4096 >> $(FAST_REPORT_DIR)/$$name.compile_fw.log 2>&1; \
	  $(RISCV_OBJDUMP) -d -M no-aliases,numeric $(FAST_SIM_DIR)/$$name.elf > $(FAST_SIM_DIR)/$$name.dis; \
	done
	$(RISCV_SIZE) $(FAST_SIM_DIR)/test_fast_int.elf $(FAST_SIM_DIR)/test_fast_fp.elf > $(FAST_REPORT_DIR)/fast_c_sizes.txt
	@cat $(FAST_REPORT_DIR)/fast_c_sizes.txt
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_LEGACY_C_INT\" -DFW_HEX=\"sim/soc_c/test_suite_int.hex\" -DEXP_HEX=\"tb/soc/c_expected_int.hex\" -DEXP_COUNT=88 "-DEXP_OP_MASK=16'hFDF0" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(FAST_SIM_DIR)/tb_fast_leg_int.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_leg_int.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_leg_int.vvp > $(FAST_REPORT_DIR)/tb_fast_leg_int.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_leg_int.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_LEGACY_C_FP\" -DFW_HEX=\"sim/soc_c/test_suite_fp.hex\" -DEXP_HEX=\"tb/soc/c_expected_fp.hex\" -DEXP_COUNT=40 "-DEXP_OP_MASK=16'h020F" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(FAST_SIM_DIR)/tb_fast_leg_fp.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_leg_fp.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_leg_fp.vvp > $(FAST_REPORT_DIR)/tb_fast_leg_fp.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_leg_fp.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_C_INT\" -DFW_HEX=\"$(FAST_SIM_DIR)/test_fast_int.hex\" -DEXP_HEX=\"tb/soc/c_expected_int.hex\" -DEXP_COUNT=88 "-DEXP_OP_MASK=16'hFDF0" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(FAST_SIM_DIR)/tb_fast_c_int.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_c_int.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_c_int.vvp > $(FAST_REPORT_DIR)/tb_fast_c_int.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_c_int.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DDUMP_FAST_VCD -DVCD_FILE=\"$(FAST_SIM_DIR)/soc_fast_exec.vcd\" -DSUITE_NAME=\"FAST_C_FP\" -DFW_HEX=\"$(FAST_SIM_DIR)/test_fast_fp.hex\" -DEXP_HEX=\"tb/soc/c_expected_fp.hex\" -DEXP_COUNT=40 "-DEXP_OP_MASK=16'h020F" -DEXPECT_MODE=0 -DALLOW_PROTO_ERR=1 -DMAX_CYCLES=400000 -o $(FAST_SIM_DIR)/tb_fast_c_fp.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_c_fp.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_c_fp.vvp > $(FAST_REPORT_DIR)/tb_fast_c_fp.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_c_fp.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_NEG_BUS\" -DFW_HEX=\"sim/soc_c/neg_bus_err.hex\" -DEXPECT_MODE=1 -DMAX_CYCLES=20000 -o $(FAST_SIM_DIR)/tb_fast_neg_bus.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_neg_bus.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_neg_bus.vvp > $(FAST_REPORT_DIR)/tb_fast_neg_bus.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_neg_bus.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_NEG_ILL\" -DFW_HEX=\"sim/soc_c/neg_illegal_insn.hex\" -DEXPECT_MODE=2 -DMAX_CYCLES=20000 -o $(FAST_SIM_DIR)/tb_fast_neg_ill.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_neg_ill.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_neg_ill.vvp > $(FAST_REPORT_DIR)/tb_fast_neg_ill.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_neg_ill.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_NEG_MIS\" -DFW_HEX=\"sim/soc_c/neg_misalign.hex\" -DEXPECT_MODE=3 -DMAX_CYCLES=20000 -o $(FAST_SIM_DIR)/tb_fast_neg_mis.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_neg_mis.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_neg_mis.vvp > $(FAST_REPORT_DIR)/tb_fast_neg_mis.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_neg_mis.run.log; exit $$rc
	$(IVERILOG) -g2001 -Wall -DSUITE_NAME=\"FAST_NEG_COR\" -DFW_HEX=\"sim/soc_c/neg_corrupt_expect.hex\" -DEXPECT_MODE=4 -DMAX_CYCLES=20000 -o $(FAST_SIM_DIR)/tb_fast_neg_cor.vvp $(FAST_SOC_RTL) $(FAST_SOC_TB) > $(FAST_REPORT_DIR)/tb_fast_neg_cor.compile.log 2>&1
	$(VVP) $(FAST_SIM_DIR)/tb_fast_neg_cor.vvp > $(FAST_REPORT_DIR)/tb_fast_neg_cor.run.log 2>&1; rc=$$?; cat $(FAST_REPORT_DIR)/tb_fast_neg_cor.run.log; exit $$rc

fast-bench-firmware: | $(FAST_SIM_DIR) $(FAST_BENCH_DIR)
	@set -e; \
	for spec in \
	  "cfgC_chk_add_xor:0:bench_fast_add_xor.c" \
	  "cfgC_chk_mul_dot:0:bench_fast_mul_dot.c" \
	  "cfgC_res_add_xor:1:bench_fast_add_xor.c" \
	  "cfgC_res_mul_dot:1:bench_fast_mul_dot.c" \
	  "cfgD_chk_add_xor:2:bench_fast_add_xor.c" \
	  "cfgD_chk_mul_dot:2:bench_fast_mul_dot.c" \
	  "cfgE_res_add_xor:3:bench_fast_add_xor.c" \
	  "cfgE_res_mul_dot:3:bench_fast_mul_dot.c"; do \
	  name=$$(echo $$spec | cut -d: -f1); \
	  var=$$(echo $$spec | cut -d: -f2); \
	  src=$$(echo $$spec | cut -d: -f3); \
	  $(RISCV_GCC) $(FAST_B_FLAGS) -DBENCH_VARIANT=$$var -Wl,-Map,$(FAST_SIM_DIR)/$$name.map -o $(FAST_SIM_DIR)/$$name.elf $(BENCH_START) $(FAST_DRV_SRCS) firmware/bench_fast/$$src -lgcc > $(FAST_BENCH_DIR)/$$name.fw.log 2>&1; \
	  $(RISCV_OBJCOPY) -O binary $(FAST_SIM_DIR)/$$name.elf $(FAST_SIM_DIR)/$$name.bin >> $(FAST_BENCH_DIR)/$$name.fw.log 2>&1; \
	  python3 firmware/bin2hex.py $(FAST_SIM_DIR)/$$name.bin $(FAST_SIM_DIR)/$$name.hex 4096 >> $(FAST_BENCH_DIR)/$$name.fw.log 2>&1; \
	  $(RISCV_OBJDUMP) -d -M no-aliases,numeric $(FAST_SIM_DIR)/$$name.elf > $(FAST_SIM_DIR)/$$name.dis; \
	done
	$(RISCV_SIZE) $(FAST_SIM_DIR)/cfgC_chk_add_xor.elf $(FAST_SIM_DIR)/cfgC_chk_mul_dot.elf $(FAST_SIM_DIR)/cfgC_res_add_xor.elf $(FAST_SIM_DIR)/cfgC_res_mul_dot.elf $(FAST_SIM_DIR)/cfgD_chk_add_xor.elf $(FAST_SIM_DIR)/cfgD_chk_mul_dot.elf $(FAST_SIM_DIR)/cfgE_res_add_xor.elf $(FAST_SIM_DIR)/cfgE_res_mul_dot.elf > $(FAST_BENCH_DIR)/fast_bench_sizes.txt
	@cat $(FAST_BENCH_DIR)/fast_bench_sizes.txt

fast-bench-sim: fast-bench-firmware | $(FAST_SIM_DIR) $(FAST_BENCH_DIR)
	@set -e; \
	for spec in \
	  "cfgB_add_xor:OPT:sim/bench/bench_add_xor.hex:1:5000000" \
	  "cfgB_mul_dot:OPT:sim/bench/bench_mul_dot.hex:2:8000000" \
	  "cfgC_chk_add_xor:OPT:$(FAST_SIM_DIR)/cfgC_chk_add_xor.hex:1:5000000" \
	  "cfgC_chk_mul_dot:OPT:$(FAST_SIM_DIR)/cfgC_chk_mul_dot.hex:2:8000000" \
	  "cfgC_res_add_xor:OPT:$(FAST_SIM_DIR)/cfgC_res_add_xor.hex:1:5000000" \
	  "cfgC_res_mul_dot:OPT:$(FAST_SIM_DIR)/cfgC_res_mul_dot.hex:2:8000000" \
	  "cfgD_chk_add_xor:FAST:$(FAST_SIM_DIR)/cfgD_chk_add_xor.hex:1:5000000" \
	  "cfgD_chk_mul_dot:FAST:$(FAST_SIM_DIR)/cfgD_chk_mul_dot.hex:2:8000000" \
	  "cfgE_res_add_xor:FAST:$(FAST_SIM_DIR)/cfgE_res_add_xor.hex:1:5000000" \
	  "cfgE_res_mul_dot:FAST:$(FAST_SIM_DIR)/cfgE_res_mul_dot.hex:2:8000000"; do \
	  name=$$(echo $$spec | cut -d: -f1); \
	  top=$$(echo $$spec | cut -d: -f2); \
	  hex=$$(echo $$spec | cut -d: -f3); \
	  sid=$$(echo $$spec | cut -d: -f4); \
	  maxc=$$(echo $$spec | cut -d: -f5); \
	  if [ "$$top" = "OPT" ]; then rtldef="-DUSE_5B2_TOP"; srcs="$(OPT_SOC_RTL)"; else rtldef=""; srcs="$(FAST_SOC_RTL)"; fi; \
	  $(IVERILOG) -g2001 -Wall $$rtldef -DSUITE_NAME=\"$$name\" -DFW_HEX=\"$$hex\" -DEXPECT_MODE=5 -DEXP_SUITE_ID=$$sid -DEXP_ENTRIES=8 -DEXP_EXECS=510 -DMAX_CYCLES=$$maxc -o $(FAST_SIM_DIR)/tb_$$name.vvp $$srcs $(FAST_SOC_TB) > $(FAST_BENCH_DIR)/$$name.compile.log 2>&1; \
	  $(VVP) $(FAST_SIM_DIR)/tb_$$name.vvp > $(FAST_BENCH_DIR)/$$name.run.log 2>&1; rc=$$?; cat $(FAST_BENCH_DIR)/$$name.run.log; if [ $$rc -ne 0 ]; then exit $$rc; fi; \
	done
	python3 firmware/bench_fast/parse_phase5b3_csv.py

fast-soc-check: | $(FAST_REPORT_DIR)
	$(IVERILOG) -g2001 -Wall -t null $(FAST_SOC_RTL) > $(FAST_REPORT_DIR)/mini_soc_top_fast.lint.log 2>&1
	$(VERILATOR) --lint-only -Wall --language 1364-2001 --top-module mini_soc_top_fast $(FAST_SOC_RTL) >> $(FAST_REPORT_DIR)/mini_soc_top_fast.lint.log 2>&1; \
	 vrc=$$?; echo "Full fast SoC verilator exit code: $$vrc" >> $(FAST_REPORT_DIR)/mini_soc_top_fast.lint.log
	$(YOSYS) -l $(FAST_REPORT_DIR)/mini_soc_top_fast.yosys_check.log -p "read_verilog -DSYNTHESIS $(FAST_SOC_RTL); hierarchy -check -top mini_soc_top_fast; proc; opt; check -assert; tee -o $(FAST_REPORT_DIR)/mini_soc_top_fast.yosys_stat.txt stat"
	@echo "fast-soc-check complete."

fast-clean:
	rm -rf $(FAST_SIM_DIR)

# ============================================================================
# Phase 5C Final Evaluation Target (Additive — preserves all prior targets)
# ============================================================================
.PHONY: final-eval

final-eval:
	python3 scripts/phase5c_eval.py

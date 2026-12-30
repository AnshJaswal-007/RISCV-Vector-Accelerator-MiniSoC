# Mini-SoC Architecture and Memory Map (Phase 4D)

This document describes the lightweight RV32I mini-SoC integrating the verified
`vector_accel_mmio` peripheral with an unmodified upstream PicoRV32 processor,
16 KiB synchronous RAM, a mutually exclusive valid/ready bus decoder, and a
debug signature register.

> **Scope note:** This mini-SoC is a standalone simulation/verification vehicle.
> It does **not** claim full Caravel SoC integration, physical silicon area,
> measured timing/Fmax, power, or silicon performance.

## 1. Block Diagram

```mermaid
flowchart LR
    CPU["PicoRV32 (u_cpu)<br/>RV32I, 32 regs, no M/C/IRQ/PCPI<br/>resetn = ~rst"]
    DEC["Mutually Exclusive<br/>Bus Decoder<br/>(mini_soc_top)"]
    RAM["mini_soc_ram (u_ram)<br/>16 KiB (4096 x 32b)<br/>Byte strobes + $readmemh"]
    ACC["vector_accel_mmio (u_accel)<br/>0x4000_0000 - 0x4000_00FF<br/>Data-only MMIO"]
    VEC["vector_unified_alu<br/>4-lane 128-bit SIMD<br/>(INT + FP32)"]
    DBG["Debug Signature Reg<br/>0x5000_0000<br/>Aligned full-word R/W"]
    ERR["Bus Error Responder<br/>1-cycle ack, rdata=0,<br/>sticky bus_err"]

    CPU -->|"mem_valid, mem_instr,<br/>mem_addr, mem_wdata, mem_wstrb"| DEC
    DEC -->|"sel_ram"| RAM
    DEC -->|"sel_accel (!mem_instr)"| ACC
    DEC -->|"sel_dbg (!mem_instr)"| DBG
    DEC -->|"sel_bus_err"| ERR
    ACC --> VEC
    RAM -->|"ram_ready, ram_rdata"| DEC
    ACC -->|"accel_ready, accel_rdata"| DEC
    DBG -->|"dbg_ready_q, dbg_rdata_q"| DEC
    ERR -->|"err_ready_q, 0"| DEC
    DEC -->|"mem_ready, mem_rdata"| CPU
```

## 2. Hierarchy and Source Files

| Instance / Module | File | Source Origin |
| --- | --- | --- |
| `mini_soc_top` | `rtl/soc/mini_soc_top.v` | Project RTL (Phase 4D) |
| `u_cpu` (`picorv32`) | `third_party/picorv32/picorv32.v` | Upstream YosysHQ PicoRV32 (unmodified, ISC license, commit `ef203c2b0a3fb793280f5114941416c425c5b461`) |
| `u_ram` (`mini_soc_ram`) | `rtl/soc/mini_soc_ram.v` | Project RTL (Phase 4D) |
| `u_accel` (`vector_accel_mmio`) | `rtl/vector_accel_mmio.v` | Project RTL (Phase 4C, unmodified) |
| `u_vector_unified_alu` (`vector_unified_alu`) | `rtl/vector_unified_alu.v` | Project RTL (Phase 3F.2, unmodified) |
| `gen_lane[0..3].u_alu` (`unified_alu`) | `rtl/unified_alu.v` | Project RTL (Phase 3F.1, unmodified) |
| Leaf arithmetic modules | `rtl/integer_alu.v`, `rtl/fp32_add_sub.v`, `rtl/fp32_mul.v`, `rtl/fp32_div.v`, `rtl/fp32_to_int32.v` | Project RTL (Phases 2A, 3B–3E, unmodified) |

## 3. PicoRV32 Configuration

| Parameter | Value | Rationale |
| --- | --- | --- |
| `ENABLE_COUNTERS` | `1` | Standard RV32I cycle/instret counters |
| `ENABLE_COUNTERS64` | `0` | Minimal 32-bit configuration |
| `ENABLE_REGS_16_31` | `1` | Full 32 architectural integer registers (RV32I) |
| `ENABLE_REGS_DUALPORT` | `1` | Standard dual-port register file |
| `COMPRESSED_ISA` | `0` | RV32I only (no RVC) |
| `ENABLE_MUL` / `ENABLE_FAST_MUL` / `ENABLE_DIV` | `0` / `0` / `0` | Hardware M extension disabled |
| `ENABLE_PCPI` | `0` | No coprocessor interface |
| `ENABLE_IRQ` / `ENABLE_IRQ_QREGS` / `ENABLE_IRQ_TIMER` | `0` / `0` / `0` | Interrupts disabled |
| `ENABLE_TRACE` | `0` | Trace port disabled |
| `CATCH_ILLINSN` | `1` | Illegal instructions trigger `trap` |
| `CATCH_MISALIGN` | `1` | Misaligned accesses trigger `trap` |
| `REGS_INIT_ZERO` | `1` | Deterministic simulation register init |
| `PROGADDR_RESET` | `32'h0000_0000` | Starts executing from base of RAM |
| `STACKADDR` | `32'h0000_4000` | Top of 16 KiB RAM |

## 4. System Memory Map

| Address Range | Size | Target | Instr Fetch | Data Access | Notes |
| --- | --- | --- | --- | --- | --- |
| `0x0000_0000` – `0x0000_3FFF` | 16 KiB | `mini_soc_ram` | Allowed | Byte/halfword/word R/W (`mem_wstrb[3:0]`, word-aligned `mem_addr[1:0] == 2'b00`) | Zero-initialized then loaded via `$readmemh` in simulation |
| `0x4000_0000` – `0x4000_00FF` | 256 B | `vector_accel_mmio` | **Denied** (sets `bus_err`) | Aligned 32-bit R (`0000`) / W (`1111`) | In-range invalid accesses handled by peripheral `proto_err` |
| `0x5000_0000` | 4 B | Debug signature reg | **Denied** (sets `bus_err`) | Aligned 32-bit R (`0000`) / W (`1111`) | Pulses `debug_sig_valid` for 1 cycle on write; smoke test writes `0x600D600D` on pass |
| All other addresses / invalid decode | — | Bus error responder | Sets `bus_err` | Sets `bus_err` | 1-cycle `mem_ready`, `mem_rdata = 0`, never modifies valid state |

### Bus Decode Equations (`rtl/soc/mini_soc_top.v`)

- `sel_ram = mem_valid && (mem_addr[31:14] == 18'd0) && (mem_addr[1:0] == 2'b00)`
- `sel_accel = mem_valid && !mem_instr && (mem_addr[31:8] == 24'h400000)`
- `sel_dbg = mem_valid && !mem_instr && (mem_addr == 32'h5000_0000) && ((mem_wstrb == 4'b0000) || (mem_wstrb == 4'b1111))`
- `sel_bus_err = mem_valid && !(sel_ram || sel_accel || sel_dbg)`

Because `sel_bus_err` is the complement of the first three terms, and the address windows are disjoint, **exactly one** responder is selected for every valid transaction. Response `mem_ready` is the OR of all four slave ready pulses and `mem_rdata` selects only the active responder.

### Handshake Timing

- **RAM (`mini_soc_ram`)**: 1-cycle registered `mem_ready` pulse after sampling `mem_valid && !mem_ready` (2 cycles per back-to-back transaction; zero duplicate writes).
- **Debug signature / bus error**: 1-cycle registered `ready` pulse (`dbg_ready_q` / `err_ready_q`) after sampling `sel_* && !ready_q`.
- **Accelerator (`vector_accel_mmio`)**: 2 cycles for ordinary R/W, `CLEAR_STATUS`, or in-range protocol errors; 3 cycles for `LOAD_A`, `LOAD_B`, and `EXEC` (`iCE` pulsed for exactly one clock edge on `LOAD_A`/`LOAD_B`).

## 5. Vector Accelerator Register Map (Base `0x4000_0000`)

Preserved unchanged from Phase 4C (`rtl/vector_accel_mmio.v`):

| Offset | Name | Access | Description |
| --- | --- | --- | --- |
| `0x00`–`0x0C` | `OPERAND_W0`–`OPERAND_W3` | R/W | 128-bit operand staging (`W0=[31:0]`, `W3=[127:96]`) |
| `0x10` | `OPCODE` | R/W | Low 4 bits select `Operation[3:0]`; valid write clears `status.done` |
| `0x14` | `CMD` | W (RD=`0`) | `1=LOAD_A`, `2=LOAD_B`, `4=EXEC`, `8=CLEAR_STATUS`; others set `proto_err` |
| `0x18` | `STATUS` | RO | Bit 0: `done`; bit 1: sticky `proto_err`; `[31:2]=0` |
| `0x20`–`0x2C` | `RESULT_W0`–`RESULT_W3` | RO | Captured 128-bit result snapshot |
| `0x30` | `FLAGS` | RO | `[3:0]=Overflow`, `[7:4]=Exception`, `[11:8]=Underflow`, `[31:12]=0` |

## 6. Clock and Reset Architecture

- Single global clock `clk` shared across all modules (no gated or generated clocks).
- Top-level active-high `rst`:
  - `picorv32` receives `.resetn(~rst)` (upstream synchronous active-low reset).
  - `mini_soc_ram` uses synchronous active-high `rst` on `mem_ready`/`mem_rdata` and write qualification (the `mem` array itself has no reset so it remains inferable as memory).
  - `mini_soc_top` debug/error registers, `vector_accel_mmio`, and `vector_unified_alu` use asynchronous active-high `rst`.
- Verilator intentionally reports a single `SYNCASYNCNET` warning on `rst` in `mini_soc_top.v` documenting this mixed reset domain. Unifying reset style/adding a reset synchronizer is noted as future work before FPGA/ASIC implementation.

## 7. Firmware Build Flow

1. Assemble/link bare-metal RV32I assembly with `riscv64-unknown-elf-gcc -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding -O2 -Wl,-T,firmware/link.ld`.
2. Extract flat raw binary via `riscv64-unknown-elf-objcopy -O binary`.
3. Pack little-endian 32-bit words (zero-padded to `4096` words / `16 KiB`) with `firmware/bin2hex.py` for `$readmemh`.
4. Generate disassembly via `riscv64-unknown-elf-objdump -d -M no-aliases,numeric` and report section sizes via `riscv64-unknown-elf-size`.

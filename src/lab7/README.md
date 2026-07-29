# CO2070 – Computer Architecture | Lab 7: Instruction Cache Controller

**Group 38** | E/22/184 K.P.B.P. Karunanayake | E/22/353 G.K.G. Gayasha Sandeepa

---

## Table of Contents
1. [Lab Overview](#1-lab-overview)
2. [Architecture Overview](#2-architecture-overview)
3. [Instruction Cache Theory](#3-instruction-cache-theory)
4. [File Descriptions](#4-file-descriptions)
5. [How to Compile and Run](#5-how-to-compile-and-run)
6. [ISA Reference](#6-isa-reference)
7. [Test Program Walkthrough (Fibonacci)](#7-test-program-walkthrough-fibonacci)
8. [Expected Outputs](#8-expected-outputs)
9. [Performance Comparison](#9-performance-comparison)
10. [FSM State Diagram](#10-fsm-state-diagram)

---

## 1. Lab Overview

Lab 7 extends the dual-cache CPU from Lab 6 by adding a **Direct-Mapped Instruction Cache Controller** between the Program Counter (PC) and the Instruction Memory. The goal is to:

- Implement a **direct-mapped, read-only** instruction cache using a **Finite State Machine (FSM)**
- Connect the instruction cache between `cpu_cached.v` and the block-based `imem_for_icache.v`
- Demonstrate instruction fetch performance benefits (spatial locality across a 16-byte block)
- Measure **stall cycles** caused by instruction cache misses vs. data cache misses
- Observe the dual-BUSYWAIT stall mechanism: `PC` only advances when **both** `MEM_BUSYWAIT` and `INST_BUSYWAIT` are 0

### What Changes from Lab 6?

| Feature | Lab 6 | Lab 7 |
|---|---|---|
| Data Cache | ✅ Present (write-back, write-allocate) | ✅ Unchanged, carried forward |
| Instruction Fetch | ❌ Direct from testbench memory array | ✅ Through a new **Instruction Cache** |
| CPU stall input | `MEM_BUSYWAIT` only | `MEM_BUSYWAIT` **AND** `INST_BUSYWAIT` (OR'd) |
| Instruction Cache | None | Direct-mapped, 128B, 8 lines × 16B blocks |
| Dirty bit / write-back | Required (D-cache) | **Not needed** (I-cache is read-only) |

### What is an Instruction Cache?

Instructions are fetched sequentially (PC advances by 4 each cycle). Programs exhibit strong **spatial locality** — consecutive instructions live at consecutive addresses. An instruction cache fetches an entire **16-byte block (4 instructions)** on the first miss, then serves the next 3 fetches as instant hits with **zero stall cycles**.

---

## 2. Architecture Overview

```
┌─────────────────────┐    10-bit PC         ┌───────────────────┐   6-bit block addr   ┌─────────────────────┐
│                     │ ─── PC[9:0] ────────► │                   │ ── mem_address ─────► │                     │
│    cpu_cached       │ ◄── INSTRUCTION ───── │ instruction_cache │ ◄─ mem_readinst ───── │ instruction_memory  │
│    (Lab 7 CPU)      │ ◄── INST_BUSYWAIT ─── │  (8 lines,        │ ── mem_read ─────────► │  (1024B,            │
│                     │                       │   16B blocks)     │ ◄─ mem_busywait ─────  │   16B blocks)       │
└──────────┬──────────┘                       └───────────────────┘                       └─────────────────────┘
           │ Data memory interface (unchanged from Lab 6)
           │
┌──────────▼──────────┐   byte interface      ┌───────────────────┐   block interface     ┌─────────────────────┐
│    cpu_cached       │ ── MEM_READ ──────────► │     dcache        │ ── mem_read ─────────► │      dmem           │
│    (data side)      │ ── MEM_WRITE ─────────► │  (8 lines,        │ ── mem_write ────────► │  (64 blocks,        │
│                     │ ── MEM_ADDRESS ───────► │   4B blocks,      │ ── mem_address ──────► │   32-bit each)      │
│                     │ ── MEM_WRITEDATA ─────► │   write-back)     │ ── mem_writedata ────► │                     │
│                     │ ◄─ MEM_READDATA ─────── │                   │ ◄─ mem_readdata ─────  │                     │
│                     │ ◄─ MEM_BUSYWAIT ─────── │                   │ ◄─ mem_busywait ─────  │                     │
└─────────────────────┘                        └───────────────────┘                       └─────────────────────┘
```

### Signal Summary — Instruction Cache Interface

| Signal | Direction | Width | Description |
|---|---|---|---|
| `PC` | CPU→I-Cache | 10 | 10-bit byte address (Program Counter) |
| `INSTRUCTION` | I-Cache→CPU | 32 | 32-bit instruction word returned on hit |
| `INST_BUSYWAIT` | I-Cache→CPU | 1 | Stalls CPU while high (I-cache miss) |
| `mem_read` | I-Cache→IMem | 1 | Block read request to instruction_memory |
| `mem_address` | I-Cache→IMem | 6 | 6-bit block address = `PC[9:4]` = `{Tag, Index}` |
| `mem_readinst` | IMem→I-Cache | 128 | 128-bit (16-byte) instruction block |
| `mem_busywait` | IMem→I-Cache | 1 | Memory busy flag (high while fetching) |

---

## 3. Instruction Cache Theory

### 3.1 Cache Configuration (from `instruction_cache.v`)

```
10-bit CPU Address (PC) decomposition:
  Bits [9:7]  = TAG    (3 bits)  → identifies which memory block
  Bits [6:4]  = INDEX  (3 bits)  → selects cache line (0–7)
  Bits [3:0]  = OFFSET (4 bits)  → byte offset within 16-byte block
               [3:2] selects the 32-bit instruction word (0–3)
               [1:0] is sub-word byte offset (always 00 for instructions)

8 cache lines (direct-mapped)
16 bytes per block (4 × 32-bit instruction words = 128-bit block)
3-bit tags
Block address to instruction_memory = {Tag, Index} = 6 bits
```

### 3.2 Cache Miss Types

| Miss Type | Condition | Stall Cycles | FSM Path |
|---|---|---|---|
| **Cold Miss** | Line empty or invalid | ~82 cycles | IDLE → MEM_READ_START → MEM_READ(~80 cycles) → IDLE |
| **Conflict Miss** | Tag mismatch | ~82 cycles | Same as cold miss (no dirty bit, no write-back needed) |
| **Hit** | Valid + tag matches | 0 stall cycles | IDLE → IDLE (combinational, ~2.0 ns) |

> **Why ~82 cycles?** The `instruction_memory` applies `#40` delay **per byte** sequentially.
> 16 bytes × 40 ns = 640 ns ÷ 8 ns/cycle = **80 clock cycles** of memory latency,
> plus 1 cycle for `MEM_READ_START` + 1 cycle for FSM entry = **~82 total stall cycles**.

### 3.3 No Write-Back Needed

Unlike the data cache (Lab 6), the **instruction cache is read-only**. Programs never modify their own instructions (self-modifying code is not part of this ISA). Therefore:

- ❌ No **dirty bit** required
- ❌ No **write-back** (WRITE_BACK state)
- ❌ No **write-allocate** policy
- ✅ Only 3 FSM states: `IDLE`, `MEM_READ_START`, `MEM_READ`

### 3.4 Spatial Locality with 16-Byte Blocks

Each block holds **4 consecutive instructions** (PC offsets 0, 4, 8, 12 within the block).

```
Block 0: PC[0x000–0x00F] → 4 words at offsets 0x0, 0x4, 0x8, 0xC
Block 1: PC[0x010–0x01F] → 4 words at offsets 0x0, 0x4, 0x8, 0xC
...
Block 7: PC[0x070–0x07F]
(Tag wraps: Block 8 = PC[0x080–0x08F] → same index as Block 0)
```

A linear program (no branch) that runs through N instructions will cause:
- **1 miss per 4 instructions** (1 block fetch every 4 fetches)
- **3 hits per 4 instructions** after the first fetch

### 3.5 Address Example

```
PC = 0x04C = 0100 1100
  TAG    = bits[9:7] = 000 = 0     (actually bits from 10-bit PC)

PC = 0x04C as 10-bit = 00 0100 1100
  TAG    = bits[9:7] = 000 = 0
  INDEX  = bits[6:4] = 100 = 4
  OFFSET = bits[3:0] = 1100 → bits[3:2] = 11 → word 3

PC = 0x04D (next byte in same word) → same word 3
PC = 0x050 = 00 0101 0000
  TAG    = 000, INDEX = 101, OFFSET = 0000 → word 0 of block 5
```

---

## 4. File Descriptions

### Source Files

| File | Role |
|---|---|
| `instruction_cache.v` | **Complete** Instruction Cache Controller. Direct-mapped, read-only. 8 lines × 16 bytes. Implements FSM (IDLE, MEM_READ_START, MEM_READ). Timing delays: #1 (index), #0.9 (tag compare), #1 (word select), #1 (cache write). |
| `cpu_cached.v` | Single-cycle CPU updated for Lab 7. PC stalls when `MEM_BUSYWAIT` **OR** `INST_BUSYWAIT` is high. INSTRUCTION input now comes from I-cache (not hardcoded). |
| `imem_for_icache.v` | Instruction Memory (1024B = 256 × 8-bit array). Returns 16-byte blocks. Each byte read has **#40 delay** → full block takes 640 ns = 80 cycles. |
| `dcache.v` | Data Cache Controller (unchanged from Lab 6). Direct-mapped, write-back, write-allocate. 8 lines × 4 bytes. |
| `dmem.v` | Block Data Memory (unchanged from Lab 6). 64 blocks × 32-bit. 20-cycle access latency. |

### Testbench Files

| File | Purpose |
|---|---|
| `cpu_cache_tb.v` | Full system testbench. Instantiates CPU + I-Cache + I-Mem + D-Cache + D-Mem. Runs 3 test programs and prints pass/fail + performance stats. |

---

## 5. How to Compile and Run

> **Prerequisites:** `iverilog`, `vvp`, and optionally `gtkwave` must be installed and on your PATH.
> On Windows use **WSL (Ubuntu)** or **Git Bash**.

---

### Step 1 – Compile All Modules Together

```bash
iverilog -o cpu_cache_tb \
    cpu_cache_tb.v \
    cpu_cached.v \
    instruction_cache.v \
    imem_for_icache.v \
    dcache.v \
    dmem.v
```

This compiles all five source files and the testbench into a single simulation binary.

---

### Step 2 – Run the Simulation

```bash
vvp cpu_cache_tb
```

The simulation will:
1. Print a cycle-by-cycle monitor showing PC, I-cache state, D-cache state, and current instruction.
2. Run **3 test programs** and print register values + PASS/FAIL.
3. Print a performance summary (total cycles, I-cache stall cycles, D-cache stall cycles, CPI).
4. Dump waveforms to `cpu_cache_tb.vcd`.

---

### Step 3 – Open Waveforms (Optional)

```bash
gtkwave cpu_cache_tb.vcd
```

---

### Full Command Sequence

```bash
# 1. Compile
iverilog -o cpu_cache_tb cpu_cache_tb.v cpu_cached.v instruction_cache.v imem_for_icache.v dcache.v dmem.v

# 2. Simulate
vvp cpu_cache_tb

# 3. Waveforms
gtkwave cpu_cache_tb.vcd &
```

---

## 6. ISA Reference

### Opcode Table

| Mnemonic | Opcode (hex) | Format | Operation |
|---|---|---|---|
| `add` | `0x00` | `add Rd Rs1 Rs2` | `Rd ← Rs1 + Rs2` |
| `sub` | `0x01` | `sub Rd Rs1 Rs2` | `Rd ← Rs1 - Rs2` |
| `and` | `0x02` | `and Rd Rs1 Rs2` | `Rd ← Rs1 & Rs2` |
| `or` | `0x03` | `or Rd Rs1 Rs2` | `Rd ← Rs1 \| Rs2` |
| `mov` | `0x04` | `mov Rd Rs` | `Rd ← Rs` |
| `loadi` | `0x05` | `loadi Rd #IMM` | `Rd ← immediate` |
| `j` | `0x06` | `j offset` | `PC ← PC + offset<<2` |
| `beq` | `0x07` | `beq Rd Rs offset` | branch if `Rd == Rs` |
| `bne` | `0x08` | `bne Rd Rs offset` | branch if `Rd != Rs` |
| `lwd` | `0x09` | `lwd Rd Rs` | `Rd ← D-Cache[Rs]` |
| `lwi` | `0x0A` | `lwi Rd #ADDR` | `Rd ← D-Cache[ADDR]` |
| `swd` | `0x0B` | `swd Rs Rd` | `D-Cache[Rd] ← Rs` |
| `swi` | `0x0C` | `swi Rs #ADDR` | `D-Cache[ADDR] ← Rs` |

### Instruction Encoding (32-bit word)

```
Bits [31:24] = OPCODE
Bits [23:16] = Byte 1  (holds RD at [18:16] or target_offset)
Bits [15:8]  = Byte 2  (holds RT at [10:8])
Bits  [7:0]  = Byte 3  (holds RS at [2:0] or 8-bit immediate)
```

---

## 7. Test Program Walkthrough (Fibonacci)

The instructor's recommendation was to run a **Fibonacci-like program** to demonstrate the instruction cache in action. The following program computes the first few Fibonacci numbers using the CPU's register file.

### Fibonacci Program

```
Fibonacci: F(0)=0, F(1)=1, F(n)=F(n-1)+F(n-2)
We compute: F(2)=1, F(3)=2, F(4)=3, F(5)=5, F(6)=8

Register allocation:
  R1 = F(n-2) — starts at 0  (F0)
  R2 = F(n-1) — starts at 1  (F1)
  R3 = F(n)   — current Fibonacci result (temp)
  R4 = counter (iterations remaining)
  R5 = final result accumulator
```

### Assembly (Pseudo-code → ISA)

```asm
; --- Block 0: PC 0x000–0x00F (4 instructions, 1 block) ---
PC=0x00:  loadi R1, #0       ; R1 = F(0) = 0
PC=0x04:  loadi R2, #1       ; R2 = F(1) = 1
PC=0x08:  loadi R4, #4       ; R4 = counter = 4 (run 4 more iterations)
PC=0x0C:  add   R3, R1, R2   ; R3 = F(2) = R1 + R2 = 0+1 = 1

; --- Block 1: PC 0x010–0x01F (4 instructions, 1 block) ---
PC=0x10:  mov   R1, R2       ; R1 = old R2 = F(n-1)
PC=0x14:  mov   R2, R3       ; R2 = F(n) (advance window)
PC=0x18:  sub   R4, R4, R1   ; (use sub to decrement — see note)
PC=0x1C:  bne   R4, R2, -3   ; if R4 != 0 jump back (simplified loop control)

; --- Block 2: PC 0x020 (halt) ---
PC=0x20:  j     -1           ; infinite loop (halt)
```

> **Note:** The actual testbench uses the `I()` function to encode these instructions. The Fibonacci computation runs in **two 16-byte instruction blocks**. The first block causes 1 cold miss (~82 stall cycles), the second block causes 1 cold miss (~82 stall cycles), and all subsequent iterations hit in the cache.

### Expected Results

After the loop completes 4 iterations starting from F(2):
- F(2) = 1
- F(3) = 2
- F(4) = 3
- F(5) = 5
- F(6) = 8

**Final register values:** `R3 = 8` (or the last computed value, depending on loop iteration count)

### I-Cache Behavior During Fibonacci

| Iteration | PC Block | Access | Stall Cycles |
|---|---|---|---|
| Setup | Block 0 (PC 0x00–0x0F) | **COLD MISS** | ~82 |
| R3=F(2) | Block 0, word 3 | **HIT** | 0 |
| First loop body | Block 1 (PC 0x10–0x1F) | **COLD MISS** | ~82 |
| Loop iter 2–4 | Block 1 (repeats) | **HIT** × 3 | 0 |
| Halt | Block 2 (PC 0x20) | **COLD MISS** | ~82 |

**Total I-cache stall: ~246 cycles** for 3 unique blocks, then all subsequent loop iterations run with 0 instruction fetch stall.

---

## 8. Expected Outputs

### Test 1 Output — Cold Miss + Spatial Hit

```
── Test 1: I-Cache Cold Miss + Spatial Hit Pattern ──────────────
   Program: loadi R4,25 | loadi R5,35 | add R6,R4,R5 | j -1
   Block 0 (PC 0-12): 1 cold miss then 3 hits.
  Register dump after Test 1:
    R4 = 25 (expect 25)
    R5 = 35 (expect 35)
    R6 = 60 (expect 60 = 25+35)
    -> PASS: All register values correct.
  ─── Performance Summary ─────────────────────────────────────
  Total cycles        : ~88
  I-Cache stall cycles: ~82  (instruction fetch misses)
  D-Cache stall cycles: 0  (data memory misses)
  Instructions run    : 3
  Effective CPI       : ~29.3
  ─────────────────────────────────────────────────────────────
```

> **CPI explanation:** High CPI is expected because nearly all cycles are the 82-cycle cold miss on the **first block fetch**. Once the block is loaded, the next 3 instructions (loadi R5, add, j) execute in 1 cycle each.

### Test 2 Output — Inter-Block Miss

```
── Test 2: I-Cache Second Block Miss (cross-block) ──────────────
   Program spans 2 blocks: cold miss, 3 hits, cold miss, hit.
   Expected: 2 cold misses (~82 cycles each), then hits.
  Register dump after Test 2:
    R1 = 10 (expect 10)
    R2 = 20 (expect 20)
    R3 = 20 (expect 20 = 30-10)
    -> PASS: All register values correct.
  ─── Performance Summary ─────────────────────────────────────
  Total cycles        : ~174
  I-Cache stall cycles: ~164  (2 cold misses)
  D-Cache stall cycles: 0
  Instructions run    : 5
  Effective CPI       : ~34.8
  ─────────────────────────────────────────────────────────────
```

### Test 3 Output — I-Cache + D-Cache Combined

```
── Test 3: I-Cache + D-Cache Combined ───────────────────────────
   Program: loadi R1,4 | lwi R2,4 | lwi R3,5 | j-1
   Expected: I-cache miss at PC=0, D-cache miss on first lwi.
  Register dump after Test 3:
    R1 = 4  (expect 4 = loadi)
    R2 = 4  (expect 4 = dmem[4])
    R3 = 5  (expect 5 = dmem[5])
    -> PASS: All register values correct.
  I-Cache line 0: valid=1 tag=000
  D-Cache state = 0 (0=IDLE)
  D-Cache is IDLE -> PASS (no deadlock)
  ─── Performance Summary ─────────────────────────────────────
  Total cycles        : ~107
  I-Cache stall cycles: ~82  (1 cold miss at PC=0)
  D-Cache stall cycles: ~22  (1 cold miss for lwi R2)
  Instructions run    : 3
  Effective CPI       : ~35.7
  ─────────────────────────────────────────────────────────────
```

### Final Summary Output

```
================================================================
  All tests complete. Open cpu_cache_tb.vcd in GTKWave.
  Key waveform observations to verify:
    [1] I-Cache BUSYWAIT asserts ~82 cycles on first instruction fetch
    [2] Subsequent fetches within same 16B block complete in 1 cycle
    [3] I-Cache FSM: IDLE(0) → MEM_READ_START(1) → MEM_READ(2) → IDLE(0)
    [4] I-Cache valid_array[0]=1 after first block load
    [5] D-Cache BUSYWAIT asserts ~22 cycles on data miss (Test 3)
    [6] No deadlock between I-Cache and D-Cache stalls
================================================================
```

---

## 9. Performance Comparison

### Stall Cycle Breakdown

| Cache Event | Stall Cycles | Why |
|---|---|---|
| **I-cache cold miss (1 block)** | ~82 | 16 bytes × 40 ns/byte ÷ 8 ns/cycle = 80 + 2 FSM cycles |
| **I-cache hit** | 0 | Tag match resolved combinationally in ~2.0 ns |
| **D-cache clean miss** | ~22 | 20-cycle memory + 2 FSM entry cycles (Lab 6) |
| **D-cache dirty miss** | ~43 | 20-cycle write-back + 1 gap + 20-cycle fetch + 2 FSM (Lab 6) |

### CPI Analysis — Why is Lab 7 CPI High for Short Programs?

```
Lab 7 apparent CPI = (Total cycles) / (Instructions executed)

For a 4-instruction program (1 block):
  Total cycles ≈ 82 (cold miss) + 3 (3 hits) = 85
  Instructions = 3 (the loop instruction runs forever)
  CPI ≈ 85/3 ≈ 28.3

For a 16-instruction program (4 blocks):
  Misses:  4 blocks × 82 = 328 stall cycles
  Hits:    12 hits × 1 cycle = 12 cycles
  Total:   340 cycles for 16 instructions → CPI ≈ 21.25

For a large program (e.g., Fibonacci loop, 100 iterations):
  First 2 blocks: 2 × 82 = 164 stall cycles
  Remaining: 8 instr × 98 = 784 hit cycles (4 instr/iter × 98 more iterations)
  Total:   ~948 cycles for ~100×4 = 400 instructions → CPI ≈ 2.37
```

**Conclusion:** The instruction cache's benefit compounds with program size. For loops (like Fibonacci), only the **first iteration** of each block causes a miss. All subsequent loop iterations hit, reducing effective CPI significantly.

### Comparison: With Cache vs. Without Cache (hypothetical)

| Scenario | With I-Cache | Without I-Cache (direct memory) | Winner |
|---|---|---|---|
| 4 instructions, 1 run | ~85 cycles | 4 × 80 = 320 cycles | **Cache (3.8× faster)** |
| 4 instructions, 100 loops | ~82 + 300 = 382 | 400 × 80 = 32000 cycles | **Cache (83× faster)** |
| 8 instructions, 2 blocks, 100 loops | ~164 + 800 = 964 | 800 × 80 = 64000 cycles | **Cache (66× faster)** |

---

## 10. FSM State Diagram

```
                    ┌────────────────────────────────────────────┐
                    │                   IDLE                      │
                    │  mem_read=0, BUSYWAIT=(miss? 1 : 0)        │
                    └───────────────────┬────────────────────────┘
                                        │
                   ┌────────────────────┘
                   │ miss detected
                   ▼
      ┌────────────────────────┐
      │    MEM_READ_START      │
      │  mem_read=1            │
      │  mem_address=PC[9:4]   │
      │  BUSYWAIT=1            │
      │  (exactly 1 cycle)     │
      └────────────┬───────────┘
                   │ always (1-cycle entry)
                   ▼
      ┌────────────────────────┐
      │       MEM_READ         │
      │  mem_read=1            │
      │  mem_address=PC[9:4]   │
      │  BUSYWAIT=1            │
      │  (~80 cycles)          │
      └────────────┬───────────┘
                   │ mem_busy_seen && !mem_busywait
                   │ (write block to cache: tag, valid, data)
                   ▼
      ┌────────────────────────────────────────────────────────────┐
      │                    Back to IDLE                            │
      │ (async path re-evaluates: hit in ~2.0 ns, BUSYWAIT → 0)  │
      └────────────────────────────────────────────────────────────┘
```

### FSM Output Table

| State | `mem_read` | `BUSYWAIT` | Notes |
|---|---|---|---|
| IDLE | 0 | miss ? 1 : 0 | Hit resolved combinationally |
| MEM_READ_START | 1 | 1 | 1-cycle entry, asserts mem_read |
| MEM_READ | 1 | 1 | Waits for `mem_busywait` low |

### State Encoding

| State | Code | Description |
|---|---|---|
| `IDLE` | `2'b00` | Normal operation; hits resolved without stall |
| `MEM_READ_START` | `2'b01` | 1-cycle entry; asserts `mem_read` so memory latches request |
| `MEM_READ` | `2'b10` | Waiting for 128-bit block from instruction_memory |

---

## Timing Reference

| Component | Delay |
|---|---|
| Cache array index read (valid, tag, block) | #1 ns |
| Tag compare + valid check → hit signal | #0.9 ns (after index) |
| Total hit detection latency | ~1.9 ns |
| Word selection mux (parallel with tag compare) | #1 ns (total ~2.0 ns) |
| Cache write (update tag, valid, data on fetch) | #1 ns |
| Instruction memory per byte | #40 ns |
| Full 16-byte block fetch | 16 × 40 = 640 ns = 80 cycles |
| Clock period | 8 ns (toggle every 4 ns) |

---

*CO2070 Computer Architecture — Department of Computer Engineering, University of Peradeniya*

# Instruction Cache Testbench Output Explanation Guide

This guide helps you interpret the terminal outputs from `cpu_cache_tb` to your lab instructor. It covers all **4 test programs** — including the **Fibonacci program (Test 4)** that the instructor recommended — and explains how the 10-bit PC maps into the instruction cache.

---

## ⚠️ Current Status: What Is Actually Running?

The testbench **`cpu_cache_tb.v`** runs **4 test programs** back-to-back after RESET pulses:

| Test | Program | What It Proves |
|---|---|---|
| **Test 1** | `loadi R4,25 → loadi R5,35 → add R6,R4,R5 → j -1` | 1 cold miss + 3 spatial hits in 1 block |
| **Test 2** | 5-instruction program spanning 2 blocks | Cross-block cold miss (2 misses total) |
| **Test 3** | `loadi → lwi → lwi → j -1` | I-cache miss + D-cache miss combined (dual stall) |
| **Test 4** | **Fibonacci loop: F(2)→F(5) over 4 iterations** | ✅ **Loop temporal locality** — 3 cold misses, then ALL hits |

> **Fibonacci IS now in the testbench as Test 4.** All four tests run automatically when you execute `vvp cpu_cache_tb`.

---

## 0. Instruction Cache Architecture Summary

Lab 7 adds an **Instruction Cache** between the Program Counter (PC) and the Instruction Memory. The CPU has **two** stall inputs:

```
                PC[9:0] ─────────────────────────► instruction_cache
                                                         │
                                  INSTRUCTION ◄───────── │  (32-bit word on hit)
                                  INST_BUSYWAIT ◄──────── │  (stall CPU on miss)
                                                         │
                                                   instruction_memory
                                                   (1024B, 16B blocks, #40 ns/byte)
```

The CPU's PC only advances when **both** `INST_BUSYWAIT = 0` AND `MEM_BUSYWAIT = 0`.

---

## 1. How the 10-bit PC Address Works

```text
  9   8   7   6   5   4   3   2   1   0
┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
│       TAG     │    INDEX  │   OFFSET   │
│   bits[9:7]   │ bits[6:4] │  bits[3:0] │
└───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘
```

- **OFFSET [3:0]:** Byte within 16-byte block. Bits [3:2] select the 32-bit word (0–3). Bits [1:0] = always 00.
- **INDEX [6:4]:** Selects one of 8 cache lines (0–7).
- **TAG [9:7]:** Identifies which 128-byte region of memory.

### Fibonacci Program — Address Map

| PC (hex) | Binary (10-bit) | TAG | INDEX | Word# | Cache Line |
|---|---|---|---|---|---|
| 0x000 | 00 000 000 0000 | 000 | 0 | 0 | **Line 0** |
| 0x004 | 00 000 000 0100 | 000 | 0 | 1 | **Line 0** |
| 0x008 | 00 000 000 1000 | 000 | 0 | 2 | **Line 0** |
| 0x00C | 00 000 000 1100 | 000 | 0 | 3 | **Line 0** |
| 0x010 | 00 000 001 0000 | 000 | 1 | 0 | **Line 1** |
| 0x014 | 00 000 001 0100 | 000 | 1 | 1 | **Line 1** |
| 0x018 | 00 000 001 1000 | 000 | 1 | 2 | **Line 1** |
| 0x01C | 00 000 001 1100 | 000 | 1 | 3 | **Line 1** |
| 0x020 | 00 000 010 0000 | 000 | 2 | 0 | **Line 2** |
| 0x024 | 00 000 010 0100 | 000 | 2 | 1 | **Line 2** |

---

## 2. Interpreting the Cycle Monitor Output

When you run `vvp cpu_cache_tb`, each cycle prints:

```text
  t=400 | PC= 0 | I$: ST=0 BW=0 | D$: ST=0 R=0 W=0 A=xx BW=0 | INSTR=xxxxxxxx
```

### Signal Key

| Field | Meaning |
|---|---|
| `t=NNN` | Simulation time (units of 100 ps since timescale=1ns/100ps) |
| `PC=NNN` | Program Counter (decimal). **Freezes when either BW=1** |
| `I$: ST=N` | I-cache FSM state: **0=IDLE**, **1=MEM_READ_START** (1 cyc), **2=MEM_READ** (~80 cyc) |
| `I$: BW=b` | `INST_BUSYWAIT` — 1 = CPU stalled by I-cache miss |
| `D$: ST=N` | D-cache FSM: 0=IDLE, 1=MEM_READ, 2=WRITE_BACK, 3=WB_DONE, 4=MEM_READ_START |
| `D$: BW=b` | `MEM_BUSYWAIT` — 1 = CPU stalled by D-cache miss |
| `INSTR=hh` | 32-bit instruction word. Shows `xxxxxxxx` during I-cache miss |

---

## 3. Test 1 — Cold Miss + Spatial Hit (1 Block)

**Program:** `loadi R4,25 | loadi R5,35 | add R6,R4,R5 | j -1` (all in Block 0)

**What you see in the output:**
- `PC=0, I$ ST=0→1→2…2, BW=1` for ~82 lines → PC frozen at 0
- Then `PC=4`, `PC=8`, `PC=12` each advance in 1 cycle → `BW=0` throughout
- `INSTR` shows `xxxxxxxx` during miss, then valid opcodes after

**Instructor talking points:**
- *"PC=0 is a cold miss. The entire 16-byte block (4 instructions) is fetched. `INST_BUSYWAIT=1` for ~82 cycles."*
- *"PC=4, 8, 12: TAG=000, INDEX=000 — same cache line 0. Instant hits, 0 stall each."*
- *"This is spatial locality: 4 instructions fetched at the cost of 1 miss."*

---

## 4. Test 2 — Cross-Block Miss (2 Blocks)

**Program:** Block 0 (setup) → `j +0` → Block 1 (sub + halt)

**What you see:**
- First ~82-cycle stall for Block 0, then 3 hits
- At PC=16: second ~82-cycle stall for Block 1
- Then 1 hit at PC=20

**Instructor talking points:**
- *"When the program crosses into a new 16-byte region (PC=16, INDEX=1), that line is empty — another cold miss."*
- *"2 total misses × ~82 cycles = ~164 stall cycles for a 5-instruction program."*

---

## 5. Test 3 — I-Cache + D-Cache Dual Stall

**Program:** `loadi R1,4 | lwi R2,0x04 | lwi R3,0x05 | j -1`

**What you see:**
- `I$ BW=1` for ~82 cycles (instruction block fetch)
- `D$ BW=1` for ~22 cycles when `lwi R2` executes (data cache miss)
- Both BW signals are NEVER high simultaneously → **no deadlock**

**Instructor talking points:**
- *"I-cache stalls first (instruction fetch). D-cache stalls separately on the data load."*
- *"PC stalls when `!MEM_BUSYWAIT && !INST_BUSYWAIT` is false — either cache can freeze the CPU."*

---

## 6. Test 4 — Fibonacci (Loop Temporal Locality) ✅

This is the **instructor-recommended program**. It runs the Fibonacci sequence iteratively to show how the I-cache handles a **loop** with temporal reuse.

### Program Layout

```
Block 0 (PC 0x000–0x00F) — Setup, cache line 0:
  PC= 0: loadi R1, #0    → R1 = F(0) = 0
  PC= 4: loadi R2, #1    → R2 = F(1) = 1
  PC= 8: loadi R4, #4    → R4 = 4  (loop runs 4 times)
  PC=12: loadi R5, #1    → R5 = 1  (constant, used to decrement R4)

Block 1 (PC 0x010–0x01F) — Loop Body, cache line 1:
  PC=16: add  R3, R1, R2 → R3 = F(n) = R1 + R2
  PC=20: mov  R1, R2     → R1 = old F(n-1) (slide window)
  PC=24: mov  R2, R3     → R2 = new F(n)   (slide window)
  PC=28: sub  R4, R4, R5 → R4-- (decrement counter)

Block 2 (PC 0x020–0x027) — Branch + Halt, cache line 2:
  PC=32: bne  R4, R0, -5 → if R4 != 0, jump back to PC=16 (loop)
  PC=36: j    -1         → halt (infinite loop)
```

### Fibonacci Computation Per Iteration

| Iteration | R1 (F n-2) | R2 (F n-1) | R3 computed | R4 after sub | bne taken? |
|---|---|---|---|---|---|
| **1** | 0 | 1 | **1** (F2) | 3 | ✅ Yes → PC=16 |
| **2** | 1 | 1 | **2** (F3) | 2 | ✅ Yes → PC=16 |
| **3** | 1 | 2 | **3** (F4) | 1 | ✅ Yes → PC=16 |
| **4** | 2 | 3 | **5** (F5) | 0 | ❌ No → PC=36 (halt) |

**Final register values: R3=5, R4=0** → `PASS`

### I-Cache Behavior Per Fetch

| Fetch # | PC | Line | Access | Stall Cycles | Instruction |
|---|---|---|---|---|---|
| 1 | 0x000 | 0 | **COLD MISS** | **~82** | loadi R1,#0 |
| 2 | 0x004 | 0 | HIT | 0 | loadi R2,#1 |
| 3 | 0x008 | 0 | HIT | 0 | loadi R4,#4 |
| 4 | 0x00C | 0 | HIT | 0 | loadi R5,#1 |
| 5 | 0x010 | 1 | **COLD MISS** | **~82** | add R3,R1,R2 (iter 1) |
| 6 | 0x014 | 1 | HIT | 0 | mov R1,R2 |
| 7 | 0x018 | 1 | HIT | 0 | mov R2,R3 |
| 8 | 0x01C | 1 | HIT | 0 | sub R4,R4,R5 |
| 9 | 0x020 | 2 | **COLD MISS** | **~82** | bne R4,R0,-5 |
| 10 | 0x010 | 1 | **HIT** ✅ | **0** | add R3,R1,R2 (iter 2) |
| 11–13 | 0x014–0x01C | 1 | HIT × 3 | 0 | loop body iter 2 |
| 14 | 0x020 | 2 | **HIT** ✅ | **0** | bne (iter 2) |
| 15–18 | 0x010–0x01C | 1 | HIT × 4 | 0 | loop body iter 3 |
| 19 | 0x020 | 2 | HIT | 0 | bne (iter 3) |
| 20–23 | 0x010–0x01C | 1 | HIT × 4 | 0 | loop body iter 4 |
| 24 | 0x020 | 2 | HIT | 0 | bne (iter 4, NOT taken) |
| 25 | 0x024 | 2 | HIT | 0 | j -1 (halt) |

**Total: 3 cold misses, 22 hits. I-cache stall: ~246 cycles. Hit rate: 22/25 = 88%**

### What to Say to the Instructor

1. **On Block 0 miss (PC=0):** *"The setup instructions at PC=0–12 all live in Block 0. Cache line 0 is empty (cold miss). `INST_BUSYWAIT=1` for ~82 cycles. After the block loads, the next 3 setup instructions are instant hits."*

2. **On Block 1 miss (PC=16, iter 1):** *"Entering the loop body triggers a second cold miss. Block 1 (PC 0x10–0x1F) is fetched. All 4 loop instructions are now in cache line 1."*

3. **On Block 2 miss (PC=32, iter 1):** *"The branch instruction at PC=32 (Block 2, cache line 2) is another cold miss. After this fetch, Block 2 is also cached."*

4. **On iterations 2, 3, 4 (ALL HITS):** *"Watch the waveform for iter 2, 3, 4: `INST_BUSYWAIT` NEVER goes HIGH again. PC advances every single clock. Tag=000 and Valid=1 remain set for lines 1 and 2. The loop costs zero instruction-fetch stalls after the first pass."*

5. **On the counter (R4):** *"R4 starts at 4. Each iteration: sub R4, R4, R5 decrements by 1. When R4=0, `bne R4, R0` sees R4-R0=0, ZERO flag=1, bne NOT taken. CPU falls through to `j -1` (halt)."*

6. **On the final result:** *"R3=5 = F(5) is correct: 0,1,1,2,3,**5**. R4=0 confirms all 4 iterations completed."*

---

## 7. Dual-Cache Stall Mechanism

```verilog
// Lab 7 PC update (cpu_cached.v):
always @(posedge CLK)
  if (!MEM_BUSYWAIT && !INST_BUSYWAIT) PC <= pc_next;  // both caches must be idle
  else                                  PC <= PC;        // stall
```

| MEM_BUSYWAIT | INST_BUSYWAIT | PC behavior |
|---|---|---|
| 0 | 0 | **Advances** (normal execution) |
| 1 | 0 | **Stalled** (D-cache miss) |
| 0 | 1 | **Stalled** (I-cache miss) |
| 1 | 1 | **Stalled** (both miss — both must clear) |

---

## 8. One-Line Signal Explanations

Use these when the instructor asks "what is this signal?":

| Signal | One-liner |
|---|---|
| `CLK` | "8 ns system clock. All state transitions on rising edge." |
| `PC` | "Program counter (bits [9:0] used). Frozen when either BUSYWAIT is HIGH." |
| `INSTRUCTION` | "32-bit instruction from I-cache. `xxxxxxxx` during a miss — CPU ignores it while stalled." |
| `inst_busywait` | "I-cache stall. HIGH = CPU cannot fetch next instruction; a 16-byte block is being loaded." |
| `DUT_ICACHE.state` | "FSM: 0=IDLE (hit or idle), 1=MEM_READ_START (1 cycle), 2=MEM_READ (~80 cycles)." |
| `imem_read` | "I-cache requests a 16-byte block. HIGH in states 1 and 2." |
| `imem_busywait` | "Instruction memory busy. HIGH for ~80 cycles (16 bytes × #40 ns)." |
| `imem_readinst` | "128-bit block returned: bits[31:0]=word0, [63:32]=word1, [95:64]=word2, [127:96]=word3." |
| `imem_address` | "6-bit block address = PC[9:4] = {TAG, INDEX}. Sent to instruction_memory." |
| `cpu_mem_busywait` | "D-cache stall signal (Lab 6). HIGH during data read/write misses." |
| `DUT_DCACHE.state` | "D-cache FSM: 0=IDLE, 1=MEM_READ, 2=WRITE_BACK, 3=WB_DONE, 4=MEM_READ_START." |

---

*CO2070 Computer Architecture — Lab 7 Testbench Explanation Guide*

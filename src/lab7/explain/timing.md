# GTKWave Timing Diagram Guide
## CO2070 Lab 7 — Instruction Cache Controller (All 4 Tests)

This guide walks you through GTKWave for all 4 test programs, with special focus on **Test 4: Fibonacci** (the instructor-recommended program). Follow each section to verify your simulation results.

---

## 1. Open the VCD File

```bash
# Compile
iverilog -o cpu_cache_tb cpu_cache_tb.v cpu_cached.v instruction_cache.v imem_for_icache.v dcache.v dmem.v

# Simulate (creates cpu_cache_tb.vcd)
vvp cpu_cache_tb

# Open GTKWave
gtkwave cpu_cache_tb.vcd
```

---

## 2. Which Signals to Add

Add these in order (top to bottom) for the clearest cause-and-effect view:

### Group A — Clock & Reset
| Signal | GTKWave Path | Why |
|---|---|---|
| `CLK` | `cpu_cache_tb.CLK` | Master time reference |
| `RESET` | `cpu_cache_tb.RESET` | Marks start of each test program |

### Group B — CPU
| Signal | GTKWave Path | Why |
|---|---|---|
| `PC` | `cpu_cache_tb.PC` | **Freezes during any stall** — key indicator |
| `INSTRUCTION` | `cpu_cache_tb.INSTRUCTION` | Shows `xxxxxxxx` during I-cache miss |

### Group C — Instruction Cache (I$)
| Signal | GTKWave Path | Why |
|---|---|---|
| `inst_busywait` | `cpu_cache_tb.inst_busywait` | **KEY** — HIGH = CPU stalled by I-cache |
| `DUT_ICACHE.state` | `cpu_cache_tb.DUT_ICACHE.state` | FSM: 0=IDLE, 1=START, 2=READ |

### Group D — Instruction Memory
| Signal | GTKWave Path | Why |
|---|---|---|
| `imem_read` | `cpu_cache_tb.imem_read` | Block fetch request asserted |
| `imem_address` | `cpu_cache_tb.imem_address` | Shows which block is being fetched |
| `imem_busywait` | `cpu_cache_tb.imem_busywait` | HIGH for exactly 80 cycles per fetch |

### Group E — Data Cache (D$)
| Signal | GTKWave Path | Why |
|---|---|---|
| `cpu_mem_busywait` | `cpu_cache_tb.cpu_mem_busywait` | D-cache stall (visible in Test 3) |
| `DUT_DCACHE.state` | `cpu_cache_tb.DUT_DCACHE.state` | D-cache FSM (5-state, Lab 6) |

> **Tips:**
> - Right-click signals → **Data Format → Decimal** for `state` signals (shows 0/1/2 directly)
> - Right-click `imem_address` → **Data Format → Hex** to read block addresses
> - Press `Ctrl+Shift+F` to zoom-to-fit the full simulation

---

## 3. Navigating the Four Tests

The VCD file contains all 4 tests in sequence separated by RESET pulses. Use GTKWave's search/zoom to find each section:

```
|← Test 1 →|← RESET →|← Test 2 →|← RESET →|← Test 3 →|← RESET →|← Test 4: Fibonacci →|
```

- **Find RESET pulses:** Look for `RESET` going HIGH briefly between tests
- **Zoom to Test 4:** It starts after the 4th RESET pulse — this is the Fibonacci program

---

## 4. Test 1 — Cold Miss + Spatial Hit

**Pattern in waveform (approximate):**

```
CLK          __|‾|_|‾|_|‾|_ ... (80 cycles) ... _|‾|_|‾|_|‾|_|‾|_
PC           [    0x000 frozen ~82 cycles        ][ 4 ][ 8 ][12 ][12 loop...]
INSTRUCTION  [xxxxxxxx — miss, undefined          ][ldi][add][j  ][j  ...]
inst_busywait|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|_____________________
I$ state     0  1  2  2  2 .... 2  2  2  0   0    0    0    0
imem_read    __|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|___________________
imem_busywait___|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____________________
imem_address xx|═════════ 0x00 ══════════════|xx  xx   xx   xx
```

**What to point to:**
- Long PC freeze → cold miss
- FSM: 0→1 (1 cycle) → 2 (~80 cycles) → 0
- Then 3 fast advances → spatial hits

---

## 5. Test 2 — Cross-Block Miss

**Pattern:**

```
PC       [  0 frozen ~82 ][ 4 ][ 8 ][12][  16 frozen ~82  ][ 20 ][20 loop...]
inst_bw  |‾‾‾‾‾‾‾‾‾‾‾‾‾‾|___|___|___|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____|_____
imem_addr|══ 0x00 ═══════|   |   |   |══ 0x01 ═══════════|    |
```

**What to point to:** Two separate `imem_address` values (0x00, then 0x01) — two different blocks fetched.

---

## 6. Test 3 — I-Cache + D-Cache Dual Stall

**Pattern:**

```
PC            [  0 frozen (I$ miss ~82) ][ 4 ][ 8 frozen (D$ miss ~22) ][ 12 ]...
inst_busywait |‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|___|____________________________|____
cpu_mem_bw    |_____________________________|‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|____|____
```

**What to point to:** The two stalls are **sequential** (not overlapping). `inst_busywait` and `cpu_mem_busywait` are never HIGH at exactly the same time in this program.

---

## 7. Test 4 — Fibonacci (Main Focus) 🔑

This is the most important test for the instructor. After the 4th RESET pulse, you should see this pattern:

### 7.1 Full Fibonacci Waveform Pattern

```
┌── Block 0 Cold Miss (~82 cycles) ──────────────────────────────────────────┐
│ CLK     __|‾|_|‾|_|‾|_......._|‾|_|‾|_|‾|_|‾|_                           │
│ PC      [0x000 frozen ................................][0x004][0x008][0x00C]│
│ BW      |‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|_____________________│
│ I$ st   0  1  2  2  2  2  2 .......... 2  2  0  0   0       0       0     │
│ imem_a  [════════════ 0x00 ════════════]                                   │
└────────────────────────────────────────────────────────────────────────────┘

┌── Block 1 Cold Miss (~82 cycles, loop iteration 1) ────────────────────────┐
│ PC      [0x010 frozen ................................][0x014][0x018][0x01C]│
│ BW      |‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|_____________________│
│ I$ st   0  1  2  2  2  2  2 .......... 2  2  0  0   0       0       0     │
│ imem_a  [════════════ 0x01 ════════════]                                   │
└────────────────────────────────────────────────────────────────────────────┘

┌── Block 2 Cold Miss (~82 cycles, bne instruction) ─────────────────────────┐
│ PC      [0x020 frozen ................................][bne resolves→branch]│
│ BW      |‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾|_____________________│
│ I$ st   0  1  2  2  2  2  2 .......... 2  2  0  0                         │
│ imem_a  [════════════ 0x02 ════════════]                                   │
└────────────────────────────────────────────────────────────────────────────┘

┌── Loop Iterations 2, 3, 4 — ALL HITS, 0 stall ─────────────────────────────┐
│                   ↑ THIS IS THE KEY SECTION TO SHOW THE INSTRUCTOR          │
│ PC      [0x010][0x014][0x018][0x01C][0x020][0x010][0x014][0x018][0x01C][..] │
│ BW      _______________________________________________________________0____ │
│ I$ st   0       0       0       0       0       0       0       0       0   │
│ (inst_busywait NEVER goes HIGH again for the rest of the Fibonacci run)     │
└────────────────────────────────────────────────────────────────────────────┘

┌── Halt (j -1) ──────────────────────────────────────────┐
│ PC      [0x020 (bne not taken)][0x024][0x024][0x024]..  │
│ BW      _________________________________________0______  │
└────────────────────────────────────────────────────────┘
```

### 7.2 Step-by-Step: What to Click on in GTKWave

#### Step 1 — Identify the 3 cold miss blocks

Zoom into the Test 4 region. You should see **3 separate "PC frozen" sections** where `inst_busywait=1`:

| Frozen PC value | imem_address | Block fetched | Duration |
|---|---|---|---|
| `0x000` | `0x00` | Block 0 (setup) | ~82 cycles |
| `0x010` | `0x01` | Block 1 (loop body) | ~82 cycles |
| `0x020` | `0x02` | Block 2 (branch+halt) | ~82 cycles |

**To verify:** Place Cursor A at rising edge where `inst_busywait` goes HIGH. Place Cursor B where it goes LOW. Read time difference at top of GTKWave. Should be **~656 ns = 82 × 8 ns** each time.

#### Step 2 — Verify spatial hits after each cold miss

After each "PC frozen" section, check that the **next 3 PCs advance in exactly 1 clock cycle each**:

- After Block 0 miss: PC 0x000 → 0x004 → 0x008 → 0x00C (3 hits, 3 cycles)
- After Block 1 miss: PC 0x010 → 0x014 → 0x018 → 0x01C (3 hits, 3 cycles)
- After Block 2 miss: PC 0x020 → then branches back (1 bne, 1 cycle)

**`inst_busywait` must be 0 and `I$ state` must be 0** for all these fetches.

#### Step 3 — Find the loop iterations (THE KEY SECTION)

After the 3 cold misses, look for the **repeating PC pattern**:

```
PC: 0x010 → 0x014 → 0x018 → 0x01C → 0x020 → 0x010 → 0x014 → ...
```

This repeating section is loop **iterations 2, 3, and 4**. Verify:
- `inst_busywait = 0` for ALL these cycles (no stall ever!)
- `I$ state = 0` for ALL these cycles (always IDLE)
- PC advances exactly **1 cycle per instruction**

**This proves temporal locality** — the loop body in Block 1 is reused across iterations without any refetching.

#### Step 4 — Verify the bne branch

At `PC=0x020` during iteration 4 (the 4th time you see PC=0x020):
- `bne R4, R0, -5` executes
- Since R4=0 after 4 decrements, `bne` is NOT taken
- PC should advance to `0x024` (j -1 halt), NOT jump back to 0x010

Check: the 4th time PC is at 0x020, the next PC should be 0x024 (not 0x010).

#### Step 5 — Verify I-Cache internal state signals

After the simulation, check in GTKWave or from the terminal output:
```
Line 0 (setup block):  valid=1  tag=000    ← Block 0 loaded
Line 1 (loop block):   valid=1  tag=000    ← Block 1 loaded
Line 2 (branch block): valid=1  tag=000    ← Block 2 loaded
```

All three lines should be valid with tag=000.

---

## 8. Key Measurements (Use Two Cursors: Ctrl+A and Ctrl+B)

| Measurement | Where to Find It | Expected Value |
|---|---|---|
| **Clock period** | CLK: rising edge to next rising edge | **8 ns** |
| **I-cache cold miss stall** | `inst_busywait` HIGH duration (any of the 3 Fibonacci misses) | **~656 ns = 82 cycles × 8 ns** |
| **imem_busywait duration** | `imem_busywait` HIGH per miss | **~640 ns = 80 cycles × 8 ns** |
| **MEM_READ_START width** | `I$ state = 1` duration | **8 ns = exactly 1 cycle** |
| **MEM_READ duration** | `I$ state = 2` duration | **~640 ns = 80 cycles** |
| **Fibonacci hit latency** | `inst_busywait` during loop iterations 2, 3, 4 | **0 ns — never asserts** |
| **PC advance rate (hits)** | Time between consecutive PC changes during loop iters 2-4 | **8 ns = 1 clock cycle** |
| **D-cache miss stall (Test 3)** | `cpu_mem_busywait` HIGH on `lwi R2` | **~176 ns = 22 cycles** |
| **Total Fibonacci stall** | Sum of all 3 `inst_busywait` HIGH periods | **~1968 ns ≈ ~246 cycles** |

---

## 9. Signal Pattern Quick Reference

| Scenario | `I$ state` | `inst_busywait` | `PC` | `imem_address` |
|---|---|---|---|---|
| **I-cache Hit** | 0 | 0 | Advances +4 each cycle | Don't care (no fetch) |
| **I-cache Cold Miss** | 0→1→2…→0 | 1 for ~82 cycles | Frozen | `{TAG,INDEX}` of missed block |
| **Fibonacci setup (Block 0)** | 0 (after miss) | 0 | +4/cycle | — |
| **Fibonacci loop iter 1** | 0→1→2…→0, then 0 | 1 then 0 | Frozen then +4/cycle | 0x01 (Block 1) |
| **Fibonacci loop iter 2,3,4** | **0 always** | **0 always** | **+4 every cycle** | — |
| **D-cache miss (Test 3)** | 0 | 0 | Frozen (MEM_BW=1) | — |

---

## 10. One-Line Signal Explanations for the Instructor

| Signal | One-liner |
|---|---|
| `CLK` | "8 ns clock. All state transitions on rising edge." |
| `PC` | "Program counter. Freezes when either BUSYWAIT is 1." |
| `INSTRUCTION` | "32-bit word from I-cache. `xxxxxxxx` during miss." |
| `inst_busywait` | "I-cache stall. 1 = CPU is waiting for instruction block fetch." |
| `DUT_ICACHE.state` | "FSM: 0=IDLE, 1=MEM_READ_START (1 cycle), 2=MEM_READ (~80 cycles)." |
| `imem_read` | "I-cache requesting 16-byte block. HIGH in states 1 and 2." |
| `imem_busywait` | "Memory processing block read. HIGH for 80 cycles." |
| `imem_address` | "6-bit block address = PC[9:4] = {TAG,INDEX}." |
| `cpu_mem_busywait` | "D-cache stall (Lab 6). HIGH during data miss (~22 or ~43 cycles)." |

---

## 11. How the Fibonacci bne Branch Is Encoded

For completeness when the instructor asks how `bne` works:

```
Instruction: bne R4, R0, -5
Encoding:    {OP_BNE, 8'hFB, {5'h0,R4}, {5'h0,R0}}
           = {0x08,   0xFB,  0x04,       0x00}
           = 32'h08_FB_04_00

CPU decodes:
  OPCODE = 0x08 → bne (sets bne_control=1, select_sub=1)
  target_offset = INSTRUCTION[23:16] = 0xFB = -5 (signed)
  RT = INSTRUCTION[10:8] = 4 → R4 (REGOUT1)
  RS = INSTRUCTION[2:0]  = 0 → R0 (REGOUT2)

Branch target:
  branch_target_pc = (PC+4) + (sign_extend(-5) << 2)
                   = 36     + (-20)
                   = 16  ✓  (= 0x010 = loop body start)

Condition:
  ALU computes REGOUT1 - REGOUT2 = R4 - R0 = R4
  If result != 0 (ZERO flag = 0): branch taken → PC = 16
  If result == 0 (ZERO flag = 1): not taken   → PC = 40 (0x028, halt)
```

---

*CO2070 Computer Architecture — Lab 7 Timing Diagram Guide (All 4 Tests)*

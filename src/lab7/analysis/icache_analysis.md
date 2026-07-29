# CO2070 Lab 7 – Instruction Cache Analysis Report

**Group 38** | E/22/184 K.P.B.P. Karunanayake | E/22/353 G.K.G. Gayasha Sandeepa

---

## 1. Cache Mechanism & Address Breakdown

### 1.1 Direct-Mapped Instruction Cache Configuration

Lab 7 implements a **direct-mapped, read-only** instruction cache. Each memory block maps to exactly **one** cache line, determined by the index field of the 10-bit PC address.

**Configuration:**

| Parameter | Value |
|---|---|
| Cache capacity | 128 Bytes |
| Cache lines | 8 |
| Block size | 16 bytes (4 × 32-bit words = 128 bits) |
| Mapping | Direct-mapped |
| Write policy | **Read-only** (no write-back, no dirty bit) |
| Instruction memory | 1024 Bytes (256 × 8-bit) |
| Memory latency | 16 bytes × #40 ns = 640 ns = **80 clock cycles** |

### 1.2 10-bit PC Address Bit Format

```
  9   8   7   6   5   4   3   2   1   0
┌───┬───┬───┬───┬───┬───┬───┬───┬───┬───┐
│       TAG     │    INDEX  │   OFFSET   │
│   bits[9:7]   │ bits[6:4] │  bits[3:0] │
└───┴───┴───┴───┴───┴───┴───┴───┴───┴───┘
   3 bits TAG     3 bits IDX   4 bits OFFSET
   (identifies   (selects 1    (byte within
    the block)    of 8 lines)   the 16-byte block)
                              bits[3:2] select word
                              bits[1:0] = byte in word
                                         (always 00 for instrs)
```

| Field | Bits | Width | Range | Purpose |
|---|---|---|---|---|
| TAG | [9:7] | 3 bits | 0–7 | Identifies which 128-byte memory region |
| INDEX | [6:4] | 3 bits | 0–7 | Selects which of the 8 cache lines to use |
| OFFSET | [3:0] | 4 bits | 0–15 | Byte position within the 16-byte block |
| Word select | [3:2] | 2 bits | 0–3 | Selects which 32-bit instruction word |

### 1.3 Block Address to Instruction Memory

The 6-bit block address sent to `instruction_memory` is: **`{TAG[2:0], INDEX[2:0]}`** = `PC[9:4]`

### 1.4 Address Decomposition Examples

| PC (hex) | 10-bit Binary | TAG | INDEX | OFFSET | Word# | Block addr |
|---|---|---|---|---|---|---|
| 0x000 | 00 000 000 0000 | 000 | 000 | 0000 | 0 | 0x00 = 0 |
| 0x004 | 00 000 000 0100 | 000 | 000 | 0100 | 1 | 0x00 = 0 |
| 0x008 | 00 000 000 1000 | 000 | 000 | 1000 | 2 | 0x00 = 0 |
| 0x00C | 00 000 000 1100 | 000 | 000 | 1100 | 3 | 0x00 = 0 |
| 0x010 | 00 000 001 0000 | 000 | 001 | 0000 | 0 | 0x01 = 1 |
| 0x014 | 00 000 001 0100 | 000 | 001 | 0100 | 1 | 0x01 = 1 |
| 0x080 | 00 000 100 0000 | 000 | 100 | 0000 | 0 | 0x04 = 4 |
| 0x100 | 00 001 000 0000 | 001 | 000 | 0000 | 0 | 0x08 = 8 |

> **Cache Conflict Example:** `0x000` (TAG=000, IDX=000) and `0x100` (TAG=001, IDX=000) both map to **cache line 0** but with different tags → conflict, triggers a miss and eviction!

---

## 2. Fibonacci Program – Instruction Cache Trace

The instructor recommended running a Fibonacci-like computation. This program demonstrates:
- **Cold misses** when entering new 16-byte instruction blocks
- **Spatial locality hits** for the 3 instructions following a cold miss
- **Temporal locality** (loop body hits on repeated iterations)

### 2.1 Program Layout and I-Cache Behavior

```
Program: Compute Fibonacci sequence iteratively
  R1 = F(n-2)  starting at 0
  R2 = F(n-1)  starting at 1
  R3 = F(n)    current result
  R4 = loop counter

Instruction map (each row = one PC address):
  PC=0x00: loadi R1, #0        → R1 = 0  (F0)    } Block 0
  PC=0x04: loadi R2, #1        → R2 = 1  (F1)    }
  PC=0x08: loadi R4, #4        → R4 = 4  (count) }
  PC=0x0C: add   R3, R1, R2   → R3 = F(2) = 1   }
                                                    
  PC=0x10: mov   R1, R2        → R1 = old R2      } Block 1
  PC=0x14: mov   R2, R3        → R2 = new Fib     }
  PC=0x18: sub   R4, R4, R1   → decrement counter }  (loop back target)
  PC=0x1C: bne   R4, R0, -2   → branch if cnt≠0  }
                                                    
  PC=0x20: j     -1            → halt loop         ] Block 2
```

### 2.2 Step-by-Step Cache State Trace

#### Initial State (after RESET)

| Line (INDEX) | Valid | TAG | Word 0 | Word 1 | Word 2 | Word 3 |
|---|---|---|---|---|---|---|
| 0 | 0 | — | — | — | — | — |
| 1 | 0 | — | — | — | — | — |
| 2–7 | 0 | — | — | — | — | — |

---

#### First Instruction Fetch: PC=0x000 → Block 0

```
PC = 0x000 = 00 000 000 0000
  TAG=000  INDEX=000  OFFSET=0000 → Word 0

Cache Line 0: Valid=0 → MISS (Cold Miss)
Action: Fetch block {000,000} from instruction_memory
  → mem_address = 6'b000000 = 0
  → instruction_memory returns 128-bit block (all 4 words)
  → Write into cache line 0: {valid=1, tag=000, 4 instructions}
FSM: IDLE → MEM_READ_START → MEM_READ (~80 cycles) → IDLE
Stall: ~82 cycles
```

| Line | Valid | TAG | Word 0 (PC=0x00) | Word 1 (PC=0x04) | Word 2 (PC=0x08) | Word 3 (PC=0x0C) |
|---|---|---|---|---|---|---|
| **0** | **1** | **000** | **loadi R1,#0** | **loadi R2,#1** | **loadi R4,#4** | **add R3,R1,R2** |
| 1–7 | 0 | — | — | — | — | — |

---

#### PC=0x004 → Word 1 of Block 0

```
PC = 0x004: TAG=000, INDEX=000 → same line 0
Cache Line 0: Valid=1, Tag=000 == 000 → HIT
Action: Return Word 1 (loadi R2, #1) → 0 stall cycles
```

*(Cache state unchanged — no write on a read hit)*

---

#### PC=0x008 → Word 2 of Block 0

```
PC = 0x008: TAG=000, INDEX=000 → same line 0
Cache Line 0: Valid=1, Tag=000 == 000 → HIT
Action: Return Word 2 (loadi R4, #4) → 0 stall cycles
```

---

#### PC=0x00C → Word 3 of Block 0

```
PC = 0x00C: TAG=000, INDEX=000 → same line 0
Cache Line 0: Valid=1, Tag=000 == 000 → HIT
Action: Return Word 3 (add R3, R1, R2) → 0 stall cycles
```

At this point: R1=0, R2=1, R4=4, R3=1 (F2=1)

---

#### PC=0x010 → Block 1 (First Loop Iteration)

```
PC = 0x010 = 00 000 001 0000
  TAG=000  INDEX=001  OFFSET=0000 → Word 0

Cache Line 1: Valid=0 → MISS (Cold Miss)
Action: Fetch block {000,001} from instruction_memory
  → mem_address = 6'b000001 = 1
  → Returns 128-bit block (4 loop-body instructions)
  → Write into cache line 1: {valid=1, tag=000, loop instructions}
FSM: IDLE → MEM_READ_START → MEM_READ (~80 cycles) → IDLE
Stall: ~82 cycles
```

| Line | Valid | TAG | Word 0 (PC=0x10) | Word 1 (PC=0x14) | Word 2 (PC=0x18) | Word 3 (PC=0x1C) |
|---|---|---|---|---|---|---|
| 0 | 1 | 000 | loadi R1,#0 | loadi R2,#1 | loadi R4,#4 | add R3,R1,R2 |
| **1** | **1** | **000** | **mov R1,R2** | **mov R2,R3** | **sub R4,R4,R1** | **bne R4,R0,-2** |

---

#### PC=0x014, 0x018, 0x01C → Words 1,2,3 of Block 1

```
All three: TAG=000, INDEX=001 → HIT on cache line 1
0 stall cycles each
```

After loop iteration 1 (R4=4 after sub since sub R4,R4,R1 where R1 was 1):
- R1 = old R2 = 1 (F1)
- R2 = R3 = 1 (F2)
- R3 = old R3 = 1 (unchanged this iteration — new R3 computed next loop)
- R4 = 4 - 1 = 3 (bne taken, jump back to 0x10)

---

#### Loop Iterations 2, 3, 4 — PC=0x010 to 0x01C (ALL HITS)

```
INDEX=001, TAG=000 → Cache line 1: Valid=1, Tag=000 == 000 → HIT (every time!)
0 stall cycles for all 4 × 3 = 12 instruction fetches
```

**Running Fibonacci values:**

| Iteration | R1 (F n-2) | R2 (F n-1) | R3 (computed F n) | R4 |
|---|---|---|---|---|
| 1 (F2) | 0 | 1 | **1** | 3 (bne taken) |
| 2 (F3) | 1 | 1 | **2** | 2 (bne taken) |
| 3 (F4) | 1 | 2 | **3** | 1 (bne taken) |
| 4 (F5) | 2 | 3 | **5** | 0 (bne NOT taken) |

---

#### PC=0x020 → Halt Block (Block 2, INDEX=002)

```
PC = 0x020 = 00 000 010 0000
  TAG=000  INDEX=002  OFFSET=0000 → Word 0

Cache Line 2: Valid=0 → MISS (Cold Miss)
Action: Fetch block {000,010} from instruction_memory
Stall: ~82 cycles
```

| Line | Valid | TAG | Word 0 |
|---|---|---|---|
| 0 | 1 | 000 | (setup instructions) |
| 1 | 1 | 000 | (loop instructions) |
| **2** | **1** | **000** | **j -1 (halt)** |

Then PC loops at 0x020 → always a HIT (infinite halt loop).

---

### 2.3 Full Fibonacci Trace Summary

| Step | PC | Block | INDEX | HIT/MISS | Stall Cycles | Instruction Executed |
|---|---|---|---|---|---|---|
| 1 | 0x000 | 0 | 0 | **COLD MISS** | **~82** | loadi R1, #0 |
| 2 | 0x004 | 0 | 0 | HIT | 0 | loadi R2, #1 |
| 3 | 0x008 | 0 | 0 | HIT | 0 | loadi R4, #4 |
| 4 | 0x00C | 0 | 0 | HIT | 0 | add R3, R1, R2 → R3=1 |
| 5 | 0x010 | 1 | 1 | **COLD MISS** | **~82** | mov R1, R2 (iter 1) |
| 6 | 0x014 | 1 | 1 | HIT | 0 | mov R2, R3 |
| 7 | 0x018 | 1 | 1 | HIT | 0 | sub R4, R4, R1 |
| 8 | 0x01C | 1 | 1 | HIT | 0 | bne R4,R0,-2 → taken |
| 9–12 | 0x010–0x01C | 1 | 1 | HIT × 4 | 0 | Loop iter 2 (R3=2) |
| 13–16 | 0x010–0x01C | 1 | 1 | HIT × 4 | 0 | Loop iter 3 (R3=3) |
| 17–20 | 0x010–0x01C | 1 | 1 | HIT × 4 | 0 | Loop iter 4 (R3=5) |
| 21 | 0x020 | 2 | 2 | **COLD MISS** | **~82** | j -1 (halt) |
| 22+ | 0x020 | 2 | 2 | HIT × ∞ | 0 | j -1 (halt loop) |

**Totals:**
- **Total instruction fetches**: 22+ (depends on halt loop duration)
- **Misses**: **3** (one per new block: Block 0, Block 1, Block 2)
- **Hits**: 19+ instruction fetches without stall
- **Total I-cache stall cycles**: **~246** (3 × ~82)
- **Hit rate (excluding halt loop)**: 19/22 = **86.4%**

---

## 3. FSM State Trace

### 3.1 FSM States

| State | Code | Description |
|---|---|---|
| `IDLE` | `2'b00` | Normal operation; hits resolved combinationally (BUSYWAIT=miss) |
| `MEM_READ_START` | `2'b01` | 1-cycle entry: asserts `mem_read` so instruction_memory latches request |
| `MEM_READ` | `2'b10` | Waits for 128-bit block (mem_busywait goes LOW after ~80 cycles) |

### 3.2 FSM State Diagram (Mermaid)

```mermaid
stateDiagram-v2
    [*] --> IDLE : RESET

    IDLE --> MEM_READ_START : miss (tag mismatch OR valid=0)
    IDLE --> IDLE           : hit OR no request

    MEM_READ_START --> MEM_READ : always (1-cycle entry)

    MEM_READ --> IDLE     : mem_busy_seen AND NOT mem_busywait
    MEM_READ --> MEM_READ : otherwise
```

### 3.3 Key Differences: I-Cache FSM vs D-Cache FSM

| Feature | D-Cache FSM (Lab 6) | I-Cache FSM (Lab 7) |
|---|---|---|
| Number of states | 5 (IDLE, MEM_READ_START, MEM_READ, WRITE_BACK, WRITE_BACK_DONE) | **3** (IDLE, MEM_READ_START, MEM_READ) |
| Dirty bit | ✅ Yes | ❌ No (read-only) |
| Write-back path | ✅ Yes (WRITE_BACK, WRITE_BACK_DONE) | ❌ Not needed |
| Write-allocate | ✅ Yes | ❌ Not applicable |
| Block size | 4 bytes (32-bit) | **16 bytes (128-bit)** |
| Memory latency | 20 clock cycles | **~80 clock cycles** |
| Miss penalty | ~22 cycles (clean), ~43 (dirty) | **~82 cycles** (always clean) |

---

## 4. Performance Analysis

### 4.1 Fibonacci Program Performance

```
Setup (Block 0 fetch): 82 stall + 4 execute = 86 cycles for 4 instructions
Loop body (Block 1 fetch, 1st time): 82 stall + 4 execute = 86 cycles
Loop body (iterations 2–4): 4 × 4 = 16 cycles (all hits)
Halt fetch (Block 2): 82 stall + 1 execute = 83 cycles

Total for full Fibonacci (5 values, halt): 86+86+16+83 = 271 cycles
Instructions executed: ~21
CPI = 271 / 21 ≈ 12.9

Without I-cache (80 cycles per fetch):
Total = 21 × 80 = 1680 cycles
CPI = 1680 / 21 = 80.0

Cache speedup = 1680 / 271 ≈ 6.2×
```

### 4.2 Miss Penalty Breakdown

```
I-Cache Miss Penalty (~82 cycles):
  ┌──────────────────────────────────────────────────────────┐
  │  IDLE (1 cycle)  │  MEM_READ_START (1 cycle)             │
  │  miss detected   │  mem_read asserted                    │
  │  BUSYWAIT=1      │                                       │
  └──────────────────┴───────────────────────────────────────┘
  ┌──────────────────────────────────────────────────────────┐
  │            MEM_READ (~80 cycles)                         │
  │  waiting for instruction_memory                          │
  │  (16 bytes × #40 ns each = 640 ns = 80 clock cycles)    │
  │  BUSYWAIT=1  mem_read=1                                  │
  └──────────────────────────────────────────────────────────┘
  After: cache write (#1 delay), IDLE, hit resolved (~2.0 ns)
```

### 4.3 Hit Latency

```
Hit Resolution (~2.0 time units from PC change):

PC changes → (Index arrays)
             │
             ▼ #1 (indexing delay)
         valid, tag, block available
             │
             ├──► #0.9 (tag compare) → hit signal
             │
             └──► #1   (word select mux) → selected_word
                                               │
                                               ▼ (2.0 ns total, mux dominates)
                                        INSTRUCTION output valid
                                        BUSYWAIT → 0 on next posedge
```

---

## 5. Timing Summary

```
Hit Path:
  IDLE → IDLE (combinational, ~2.0 ns, 0 stall cycles)

Miss Path:
  IDLE → MEM_READ_START (1 cycle) → MEM_READ (~80 cycles) → IDLE
  Total stall ≈ 82 cycles (at 8 ns/cycle = 656 ns)

Dual-cache stall:
  PC only advances when: !MEM_BUSYWAIT && !INST_BUSYWAIT
  Both stalls can happen simultaneously (e.g., Test 3: I-cache miss on fetch,
  D-cache miss on lwi in the same program)
```

---

*CO2070 Computer Architecture – Department of Computer Engineering, University of Peradeniya*

### ROLE & TASK
You are an expert Verilog Hardware Description Language engineer specializing in CPU microarchitecture and memory hierarchy design. Your objective is to design, implement, and integrate an **Instruction Cache Module** for a 32-bit CPU pipeline (CO2070 Lab 7 specification) based on previous CPU/Data Cache context (Labs 1–6) and the official Lab 7 instruction memory and architecture guidelines.

---

### 1. CONTEXT & ARCHITECTURAL SUMMARY (LABS 1–6)
- **Word / Instruction Size:** 32-bit instruction words (4 Bytes). Addresses from Program Counter (PC) are 10-bit word addresses (least two LSBs are always zeros).
- **Data Cache (Lab 6 Reference):** Read hits are handled asynchronously. The CPU is stalled using a `BUSYWAIT` signal during cache misses.
- **Goal for Lab 7:** Replace direct/artificial instruction fetching in the testbench with a full Direct-Mapped Instruction Cache hierarchy connected to the provided 1024-Byte `instruction_memory`.

---

### 2. LAB 7 SPECIFICATIONS & CONSTRAINTS

#### A. Cache Specifications & Address Breakdown
- **Cache Capacity:** 128 Bytes
- **Block Size:** 16 Bytes (Holds 4 instruction words / 128 bits total)
- **Number of Blocks (Entries):** 8 Blocks ($128 / 16 = 8$)
- **Placement Scheme:** Direct-Mapped
- **Fields Per Entry:** 
  - Valid Bit (1 bit) — Initialized to `0` (invalid).
  - Tag Bits — Stored tag corresponding to memory block.
  - Data Block — 128 bits (16 Bytes).
  - *Note:* No Dirty bit or write-back policies required (Read-Only cache; evicted blocks are discarded).

#### B. Address Split (10-bit Address `[9:0]`):
- `Offset [3:0]` — Selects byte/word within the 16-Byte block (Bits `[3:2]` select the 32-bit instruction word).
- `Index [6:4]` — 3 bits to select 1 of 8 cache lines.
- `Tag [9:7]` — 3 bits for tag comparison.

#### C. Artificial Latencies (Must be precisely modeled):
- **Indexing Latency:** `#1` time unit when extracting stored values (Valid, Tag, Block) based on Index.
- **Tag Comparison Latency:** `#0.9` time units to check `(Tag == StoredTag) && Valid`.
- **Word Selection Latency:** `#1` time unit to select the 32-bit instruction word from the 128-bit block using `Offset[3:2]` (runs in parallel with tag comparison).
- **Cache Write Latency:** `#1` time unit when updating Tag, Valid bit, and Data Block on fetched memory block write-back.

#### D. Instruction Memory Details (Given Module):
- Capacity: 1024 Bytes (256 x 8-bit array).
- Interface: Inputs `clock`, `read`, `address[5:0]` (6-bit block address); Outputs `readinst[127:0]`, `busywait`.
- Timing: `busywait` asserted on read; memory returns a 16-Byte block on `readinst` and de-asserts `busywait` after reading complete.

#### E. Cache Controller State Machine / Miss Handling:
1. **Hit Handling:** Handled asynchronously. Upon hit, output instruction word, de-assert `BUSYWAIT` at the next positive clock edge.
2. **Miss Handling:**
   - Assert CPU `BUSYWAIT` immediately upon miss detection.
   - Assert memory `read` signal to `instruction_memory` using the 6-bit block address `address[9:4]`.
   - Wait while memory `busywait` is active.
   - On the positive clock edge after memory completes read:
     - Write the 128-bit block into the cache line.
     - Set `Valid = 1` and update `Tag`. (Includes `#1` latency).
   - Allow asynchronous logic to recalculate hit status (`#1.9` total re-evaluation time).
   - De-assert CPU `BUSYWAIT` at the next positive clock edge and return the requested 32-bit instruction word to the PC/CPU.

---

### 3. REQUIRED DELIVERABLES

1. **`instruction_cache.v`**: Complete Verilog code for the instruction cache module containing:
   - Cache storage (Registers/Arrays for Data, Tag, Valid bits).
   - Asynchronous read and selection path with specified timing delays (`#1`, `#0.9`, `#1`).
   - Finite State Machine (FSM) / Control logic for miss handling, stalling CPU (`BUSYWAIT`), and driving memory signals.
   - Extensive code comments explaining every hardware delay, signal transition, and cache entry update.

2. **Top-Level / Testbench Integration (`cpu_tb.v` or `top.v`)**:
   - Instantiate `instruction_memory`, `instruction_cache`, and `cpu`.
   - Wire PC output to Instruction Cache address input.
   - Wire Instruction Cache output to CPU instruction decoder.
   - Connect CPU stall input to Instruction Cache `BUSYWAIT` (OR'd with Data Cache `BUSYWAIT` if applicable).

3. **Verification Plan**:
   - Test program instructions hardcoded/loaded into `instruction_memory`.
   - Waveform/timing validation checklist to confirm:
     - Initial miss penalty (~81 CPU cycles per block fetch).
     - Subsequent hits within the same 16-Byte block completing without stalling.

---

### 4. ACTION REQUIRED NOW
Analyze all previous pipeline modules (Labs 1–6) if uploaded, then generate the fully compliant **`instruction_cache.v`** module and testbench code according to the exact specs and delays listed above.
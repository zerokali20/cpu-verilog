/*
 * instruction_cache.v
 * CO2070 Lab 7 – Instruction Cache Controller
 * ============================================================
 * Authors : Group 38
 *           E/22/184 K.P.B.P. Karunanayake
 *           E/22/353 G.K.G. Gayasha Sandeepa
 *
 * Direct-mapped, read-only instruction cache.
 * (No dirty bit / write-back required — instructions are never modified.)
 *
 * Architecture:
 *   CPU <──[32-bit instruction]── icache <──[128-bit block]── instruction_memory
 *
 * Cache configuration (Lab 7 specification):
 *   Cache Capacity  : 128 Bytes
 *   Block Size      : 16 Bytes  (4 × 32-bit instruction words = 128 bits)
 *   Number of Lines : 8  (128 / 16)
 *   Placement       : Direct-Mapped
 *
 * Address breakdown (10-bit PC address [9:0]):
 *   Offset [3:0] — byte offset within 16-Byte block
 *                  Bits [3:2] select the 32-bit word (4 words per block)
 *   Index  [6:4] — 3-bit line selector (8 lines)
 *   Tag    [9:7] — 3-bit tag for comparison
 *
 * Artificial timing delays (as required by Lab 7 spec):
 *   #1    — Indexing: reading Valid, Tag, Block from arrays by Index
 *   #0.9  — Tag comparison + valid check: building the `hit` signal
 *   #1    — Word selection: picking the 32-bit word from 128-bit block (parallel with tag compare)
 *   #1    — Cache write: updating Valid, Tag, Block arrays after a fetch
 *
 * FSM States:
 *   IDLE           – Normal operation; hits resolved combinationally (~1.9 ns total).
 *   MEM_READ_START – 1-cycle entry state (miss detected): asserts mem_read so that
 *                    instruction_memory latches the request; fetch starts next posedge.
 *   MEM_READ       – Waits for instruction_memory to deliver the 128-bit block.
 *
 * Miss penalty summary:
 *   IDLE → MEM_READ_START (1 cycle) → MEM_READ (~40 cycles) → IDLE
 *   ≈ 42 cycles total before the re-evaluated async path resolves the hit.
 *   (instruction_memory uses #40 delay per byte, 1 byte / cycle → ~40 cycles per access)
 *
 * ============================================================
 */

`timescale 1ns/100ps

module instruction_cache (
    //System
    input             CLOCK,      // System clock
    input             RESET,      // Synchronous reset (active high)

    //CPU ↔ I-Cache interface
    input      [9:0]  PC,         // 10-bit program counter (byte address from CPU)
    output reg [31:0] INSTRUCTION,// 32-bit instruction word returned to CPU
    output reg        BUSYWAIT,   // High while cache is stalling CPU (miss in progress)

    //I-Cache ↔ Instruction Memory interface
    output reg        mem_read,   // Block-read request to instruction_memory
    output reg [5:0]  mem_address,// 6-bit block address {Tag, Index} = PC[9:4]
    input      [127:0] mem_readinst, // 128-bit instruction block returned by memory
    input             mem_busywait   // Memory busy flag (high while fetching)
);

    //Address field extraction
    //No delay here — purely combinational wires.
    //The #1 indexing delay is applied when reading the arrays below.
    wire [3:0] offset = PC[3:0];   // Byte offset within 16-Byte block  [3:0]
    wire [2:0] index  = PC[6:4];   // Cache line selector (3 bits)       [6:4]
    wire [2:0] tag    = PC[9:7];   // Tag for comparison                  [9:7]

    //Cache storage arrays
    //valid_array : 1 valid bit per line  (initialized to 0 = invalid)
    //tag_array   : 3-bit tag per line
    //data_array  : 128-bit instruction block per line
    reg         valid_array [0:7]; // 8-entry valid bit array
    reg  [2:0]  tag_array   [0:7]; // 8-entry tag array
    reg  [127:0] data_array  [0:7]; // 8-entry 128-bit data block array

    //Combinational async datapath — Step 1: Indexing (#1 latency)
    //After the PC (address) changes, wait #1 time unit to model
    //the SRAM read latency of the cache arrays (tag, valid, data).
    //The registered copies (cached_*) update after this delay.
    reg         cached_valid; // Valid bit of the indexed cache line
    reg  [2:0]  cached_tag;   // Stored tag of the indexed cache line
    reg [127:0] cached_block; // Full 128-bit block from the indexed cache line

    always @(*) begin
        #1;  // <-- Model SRAM array read latency (indexing delay per spec)
        cached_valid = valid_array[index];
        cached_tag   = tag_array  [index];
        cached_block = data_array [index];
    end

    /* ==================================================================
     * Combinational async datapath — Step 2: Hit detection (#0.9 latency)
     *
     *   After the #1 indexing delay completes, wait an additional #0.9
     *   to model the tag comparator and valid-check propagation delay.
     *   Total from address change to hit signal: #1.9.
     *
     *   hit  = 1 if cached_valid == 1 AND cached_tag == tag (from PC)
     *   miss = explicit complement (avoids X-propagation through !hit)
     * ================================================================== */
    reg hit;
    reg miss; // explicit miss flag to avoid X-propagation

    always @(*) begin
        #0.9; // <-- Tag compare propagation delay on top of step-1's #1
        if (cached_valid === 1'b1 && cached_tag == tag) begin
            hit  = 1'b1;
            miss = 1'b0;
        end else begin
            hit  = 1'b0;
            miss = 1'b1; // Not valid or tag mismatch — definite miss
        end
    end

    /* ==================================================================
     * Combinational async datapath — Step 3: Word selection (#1 latency)
     *
     *   Runs IN PARALLEL with Step 2 (both start after the #1 indexing
     *   delay). Selects one of the four 32-bit instruction words from the
     *   128-bit cached block using PC[3:2] (upper 2 bits of the offset).
     *
     *   Block layout (little-endian instruction order):
     *     word 0 → bits [31:0]
     *     word 1 → bits [63:32]
     *     word 2 → bits [95:64]
     *     word 3 → bits [127:96]
     * ================================================================== */
    reg [31:0] selected_word; // Selected 32-bit instruction word

    always @(*) begin
        #1;  // <-- Word-select mux propagation delay (parallel with step 2)
        case (offset[3:2]) // Use bits [3:2] of offset to pick the word
            2'b00: selected_word = cached_block[31:0];
            2'b01: selected_word = cached_block[63:32];
            2'b10: selected_word = cached_block[95:64];
            2'b11: selected_word = cached_block[127:96];
            default: selected_word = 32'hxxxxxxxx;
        endcase
    end

    /* ==================================================================
     * Drive INSTRUCTION output to CPU on a read-hit (combinational)
     *
     *   When there is a hit, the instruction word is made available
     *   ~1.9 time units after the PC arrives (or ~2.0 due to the parallel
     *   word-select #1 delay; the later of the two paths dominates).
     *   BUSYWAIT is de-asserted at the NEXT positive clock edge by the FSM.
     * ================================================================== */
    always @(*) begin
        if (hit)
            INSTRUCTION = selected_word;
        else
            INSTRUCTION = 32'hxxxxxxxx; // Undefined until cache resolves
    end

    /* ==================================================================
     * Cache Controller FSM
     * ─────────────────────
     * States:
     *   IDLE           – Normal operation; hits resolved combinationally.
     *   MEM_READ_START – 1-cycle gap before MEM_READ.
     *                    Asserts mem_read so instruction_memory latches the
     *                    request and asserts mem_busywait on the next posedge.
     *   MEM_READ       – Waits for instruction_memory to complete fetch
     *                    (mem_busywait goes LOW after data is ready).
     * ================================================================== */
    parameter IDLE           = 2'b00;
    parameter MEM_READ_START = 2'b01;
    parameter MEM_READ       = 2'b10;

    reg [1:0] state, next_state;

    // Guard: prevents premature FSM exit before memory has had time to
    // assert mem_busywait (same pattern as dcache.v in Lab 6).
    reg mem_busy_seen;

    /* ------------------------------------------------------------------
     * Combinational next-state logic
     * ------------------------------------------------------------------ */
    always @(*) begin
        case (state)

            IDLE: begin
                if (miss)
                    // Miss detected — move to 1-cycle entry state to assert mem_read
                    next_state = MEM_READ_START;
                else
                    next_state = IDLE; // Hit or no request
            end

            MEM_READ_START: begin
                // Stay here exactly 1 cycle so instruction_memory sees mem_read
                // and asserts mem_busywait before we enter MEM_READ.
                next_state = MEM_READ;
            end

            MEM_READ: begin
                // Only exit once we have seen mem_busywait go HIGH (busy_seen)
                // AND it has now gone LOW (fetch complete).
                if (mem_busy_seen && !mem_busywait)
                    next_state = IDLE;
                else
                    next_state = MEM_READ;
            end

            default:
                next_state = IDLE;

        endcase
    end

    /* ------------------------------------------------------------------
     * Combinational output logic
     * ------------------------------------------------------------------ */
    always @(*) begin
        case (state)

            /* ── IDLE ──────────────────────────────────────────────────
             * Hit  : BUSYWAIT = 0 (CPU not stalled), mem_read = 0.
             * Miss : BUSYWAIT = 1 (stall CPU immediately); FSM will
             *        transition to MEM_READ_START next posedge.
             * ------------------------------------------------------- */
            IDLE: begin
                mem_read    = 1'b0;
                mem_address = 6'bx;
                // Assert BUSYWAIT on miss; de-assert on hit (no stall)
                BUSYWAIT    = miss; // miss = 1 → stall; miss = 0 → no stall
            end

            /* ── MEM_READ_START ────────────────────────────────────────
             * Assert mem_read so instruction_memory latches the block
             * address and asserts mem_busywait on the NEXT posedge.
             * BUSYWAIT stays HIGH to keep CPU stalled.
             * ------------------------------------------------------- */
            MEM_READ_START: begin
                mem_read    = 1'b1;           // Request a block fetch
                mem_address = PC[9:4];        // 6-bit block address = {Tag, Index}
                BUSYWAIT    = 1'b1;           // CPU is stalled
            end

            /* ── MEM_READ ──────────────────────────────────────────────
             * Continue driving mem_read and the block address while
             * waiting for mem_busywait to de-assert.
             * BUSYWAIT stays HIGH until the FSM returns to IDLE.
             * ------------------------------------------------------- */
            MEM_READ: begin
                mem_read    = 1'b1;           // Keep driving the read request
                mem_address = PC[9:4];        // Same block address as before
                BUSYWAIT    = 1'b1;           // CPU is still stalled
            end

            default: begin
                mem_read    = 1'b0;
                mem_address = 6'bx;
                BUSYWAIT    = 1'b0;
            end

        endcase
    end

    /* ------------------------------------------------------------------
     * Sequential state register + cache update logic
     * ------------------------------------------------------------------ */
    integer i;

    always @(posedge CLOCK) begin

        if (RESET) begin
            // ── Reset: go to IDLE, invalidate all cache lines ──────────
            state         <= IDLE;
            mem_busy_seen <= 1'b0;
            for (i = 0; i < 8; i = i + 1) begin
                valid_array[i] <= 1'b0;           // All lines invalid
                tag_array  [i] <= 3'b000;
                data_array [i] <= 128'h0;
            end

        end else begin
            // ── Normal operation: advance FSM ───────────────────────────
            state <= next_state;

            /* ── Track whether mem_busywait has been seen HIGH ──────────
             * Reset this flag in IDLE and MEM_READ_START so that a fresh
             * check is performed for each new miss.
             * Latch to 1 once mem_busywait goes HIGH inside MEM_READ.
             * This prevents a premature IDLE exit on the very first cycle
             * when instruction_memory has not yet asserted mem_busywait.
             * --------------------------------------------------------- */
            if (state == IDLE || state == MEM_READ_START)
                mem_busy_seen <= 1'b0;
            else if (state == MEM_READ && mem_busywait)
                mem_busy_seen <= 1'b1;

            /* ── Write fetched block into cache (on MEM_READ exit) ──────
             * When mem_busywait de-asserts while in MEM_READ (and we have
             * already seen it go HIGH), the 128-bit block is ready on
             * mem_readinst.  We write it into the cache with a #1 delay
             * to model SRAM write propagation, then set Valid = 1 and
             * store the new Tag.
             *
             * No Dirty bit is needed — this is a read-only instruction cache.
             * After this write, the async path re-evaluates (~1.9 ns) and
             * the CPU sees a hit at the next IDLE cycle.
             * --------------------------------------------------------- */
            if (state == MEM_READ && mem_busy_seen && !mem_busywait) begin
                #1;  // <-- SRAM write propagation delay (per spec: Cache Write Latency)
                data_array [index] <= mem_readinst;  // Write 128-bit block
                tag_array  [index] <= tag;           // Store the new tag
                valid_array[index] <= 1'b1;          // Mark line as valid
            end

        end
    end

    /* ==================================================================
     * Miss-penalty summary (for documentation / timing diagram):
     *
     *   1. IDLE        (1 cycle)  – miss detected; BUSYWAIT asserted.
     *   2. MEM_READ_START (1 cycle) – mem_read asserted; memory latches request.
     *   3. MEM_READ    (~40 cycles) – waiting for instruction_memory (#40 delay/byte).
     *   Total: ~42 cycles stall before returning to IDLE.
     *
     *   After returning to IDLE, the combinational async path re-evaluates
     *   (~2.0 time units) and resolves the instruction word to the CPU.
     *
     *   Subsequent accesses to the SAME 16-Byte block → HIT (no stall).
     * ================================================================== */

endmodule

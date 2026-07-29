/*
 * dcache.v
 * CO2070 Lab 7 – Data Cache Controller (copied from Lab 6)
 * =====================================================
 * Direct-mapped, write-back, write-allocate data cache.
 *
 * Architecture:
 *   CPU <──[byte interface]──> dcache <──[block interface]──> dmem
 *
 * Cache configuration:
 *   - 8 cache lines   (index = 3 bits)
 *   - 4-byte blocks   (offset = 2 bits)
 *   - 3-bit tags      (tag = 3 bits)
 *   - CPU address = 8 bits → [7:5]=tag  [4:2]=index  [1:0]=offset
 *   - Block address to memory = 6 bits → {tag, index}
 *
 * Policy: write-back, write-allocate
 *   - Write-hit:  update cache, mark dirty; do NOT write through to memory.
 *   - Write-miss: fetch the block first (write-back the old block if dirty),
 *                 then write into the now-valid cache entry.
 *
 * Timing (`timescale 1ns/100ps`):
 *   - Indexing (read tag/valid/dirty/data arrays from ADDRESS): #1
 *   - Tag compare + valid check → hit signal: additional #0.9  (= #1.9 total)
 *   - Byte select (offset mux, for reads):  #1 overlapping with indexing
 *   - Write into block (write-hit / after fetch): synchronous, next posedge
 *
 * Authors:  Isuru Nawinne, Kisaru Liyanage (skeleton);
 *           completed per Lab 6 specification (Group 38).
 *           Carried forward unchanged to Lab 7.
 */

`timescale 1ns/100ps

module dcache (
    /* ── System ─────────────────────────────────────────── */
    input             CLOCK,
    input             RESET,

    /* ── CPU ↔ Cache interface ─ */
    input             READ,          // CPU read request
    input             WRITE,         // CPU write request
    input      [7:0]  ADDRESS,       // Byte address (CPU-side, 8-bit)
    input      [7:0]  WRITEDATA,     // Byte to write (from CPU)
    output reg [7:0]  READDATA,      // Byte read back (to CPU)
    output reg        BUSYWAIT,      // Asserted while cache is stalling CPU

    /* ── Cache ↔ Memory interface (block-based) ──── */
    output reg        mem_read,      // Block-read request to memory
    output reg        mem_write,     // Block-write request to memory
    output reg [5:0]  mem_address,   // Block address = {tag, index}
    output reg [31:0] mem_writedata, // Full block being evicted
    input      [31:0] mem_readdata,  // Full block fetched from memory
    input             mem_busywait   // Memory busy flag
);

    localparam OFFSET_BITS = 2;
    localparam INDEX_BITS  = 3;
    localparam TAG_BITS    = 3;
    localparam NUM_LINES   = 8;

    wire [OFFSET_BITS-1:0] offset = ADDRESS[OFFSET_BITS-1:0];
    wire [INDEX_BITS -1:0] index  = ADDRESS[OFFSET_BITS +: INDEX_BITS];
    wire [TAG_BITS   -1:0] tag    = ADDRESS[7:5];

    reg                  valid_array [0:NUM_LINES-1];
    reg                  dirty_array [0:NUM_LINES-1];
    reg [TAG_BITS-1:0]   tag_array   [0:NUM_LINES-1];
    reg [31:0]           data_array  [0:NUM_LINES-1];

    reg                cached_valid;
    reg                cached_dirty;
    reg [TAG_BITS-1:0] cached_tag;
    reg [31:0]         cached_block;

    always @(*) begin
        #1;
        cached_valid = valid_array[index];
        cached_dirty = dirty_array[index];
        cached_tag   = tag_array  [index];
        cached_block = data_array [index];
    end

    reg hit;
    reg miss;
    always @(*) begin
        #0.9;
        if (cached_valid === 1'b1 && cached_tag == tag) begin
            hit  = 1'b1;
            miss = 1'b0;
        end else begin
            hit  = 1'b0;
            miss = 1'b1;
        end
    end

    reg [7:0] selected_byte;
    always @(*) begin
        #1;
        case (offset)
            2'b00: selected_byte = cached_block[7:0];
            2'b01: selected_byte = cached_block[15:8];
            2'b10: selected_byte = cached_block[23:16];
            2'b11: selected_byte = cached_block[31:24];
            default: selected_byte = 8'hxx;
        endcase
    end

    always @(*) begin
        if (READ && hit)
            READDATA = selected_byte;
        else
            READDATA = 8'hxx;
    end

    parameter IDLE            = 3'b000;
    parameter MEM_READ        = 3'b001;
    parameter WRITE_BACK      = 3'b010;
    parameter WRITE_BACK_DONE = 3'b011;
    parameter MEM_READ_START  = 3'b100;

    reg [2:0] state, next_state;
    reg mem_busy_seen;

    always @(*) begin
        case (state)
            IDLE: begin
                if ((READ || WRITE) && miss && !cached_dirty)
                    next_state = MEM_READ_START;
                else if ((READ || WRITE) && miss && cached_dirty)
                    next_state = WRITE_BACK;
                else
                    next_state = IDLE;
            end
            MEM_READ_START: begin
                next_state = MEM_READ;
            end
            MEM_READ: begin
                if (mem_busy_seen && !mem_busywait)
                    next_state = IDLE;
                else
                    next_state = MEM_READ;
            end
            WRITE_BACK: begin
                if (mem_busy_seen && !mem_busywait)
                    next_state = WRITE_BACK_DONE;
                else
                    next_state = WRITE_BACK;
            end
            WRITE_BACK_DONE: begin
                next_state = MEM_READ;
            end
            default:
                next_state = IDLE;
        endcase
    end

    always @(*) begin
        case (state)
            IDLE: begin
                mem_read      = 1'b0;
                mem_write     = 1'b0;
                mem_address   = 6'bx;
                mem_writedata = 32'bx;
                BUSYWAIT      = (READ || WRITE) && miss;
            end
            MEM_READ_START: begin
                mem_read      = 1'b1;
                mem_write     = 1'b0;
                mem_address   = {tag, index};
                mem_writedata = 32'bx;
                BUSYWAIT      = 1'b1;
            end
            MEM_READ: begin
                mem_read      = 1'b1;
                mem_write     = 1'b0;
                mem_address   = {tag, index};
                mem_writedata = 32'bx;
                BUSYWAIT      = 1'b1;
            end
            WRITE_BACK: begin
                mem_read      = 1'b0;
                mem_write     = 1'b1;
                mem_address   = {cached_tag, index};
                mem_writedata = cached_block;
                BUSYWAIT      = 1'b1;
            end
            WRITE_BACK_DONE: begin
                mem_read      = 1'b1;
                mem_write     = 1'b0;
                mem_address   = {tag, index};
                mem_writedata = 32'bx;
                BUSYWAIT      = 1'b1;
            end
            default: begin
                mem_read      = 1'b0;
                mem_write     = 1'b0;
                mem_address   = 6'bx;
                mem_writedata = 32'bx;
                BUSYWAIT      = 1'b0;
            end
        endcase
    end

    integer i;

    always @(posedge CLOCK, posedge RESET) begin
        if (RESET) begin
            state          <= IDLE;
            mem_busy_seen  <= 1'b0;
            for (i = 0; i < NUM_LINES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                dirty_array[i] <= 1'b0;
                tag_array  [i] <= {TAG_BITS{1'b0}};
                data_array [i] <= 32'h0;
            end
        end else begin
            state <= next_state;

            if (state == IDLE || state == MEM_READ_START || state == WRITE_BACK_DONE)
                mem_busy_seen <= 1'b0;
            else if ((state == MEM_READ || state == WRITE_BACK) && mem_busywait)
                mem_busy_seen <= 1'b1;

            if (state == MEM_READ && mem_busy_seen && !mem_busywait) begin
                #1;
                data_array [index] <= mem_readdata;
                tag_array  [index] <= tag;
                valid_array[index] <= 1'b1;
                dirty_array[index] <= 1'b0;
            end

            if (state == IDLE && WRITE && hit) begin
                #1;
                case (offset)
                    2'b00: data_array[index][7:0]   <= WRITEDATA;
                    2'b01: data_array[index][15:8]  <= WRITEDATA;
                    2'b10: data_array[index][23:16] <= WRITEDATA;
                    2'b11: data_array[index][31:24] <= WRITEDATA;
                endcase
                dirty_array[index] <= 1'b1;
            end
        end
    end

endmodule

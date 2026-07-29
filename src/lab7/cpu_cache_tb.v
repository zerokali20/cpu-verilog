// ============================================================
// cpu_cache_tb.v
// CO2070 Lab 7 – Full System Testbench
//
// Hierarchy:
//   cpu_cached        (cpu_cached.v)        – 32-bit CPU w/ dual cache stall
//   instruction_cache (instruction_cache.v) – Direct-mapped I-cache (Lab 7)
//   instruction_memory (imem_for_icache.v)  – 1024-Byte instruction memory
//   dcache            (dcache.v)            – Direct-mapped D-cache (Lab 6)
//   dmem              (dmem.v)              – Block data memory     (Lab 6)
//
// Compile & run:
//   iverilog -o cpu_cache_tb cpu_cache_tb.v cpu_cached.v instruction_cache.v imem_for_icache.v dcache.v dmem.v
//   vvp cpu_cache_tb
//   gtkwave cpu_cache_tb.vcd
//
// Authors: Group 38
//   E/22/184 K.P.B.P. Karunanayake
//   E/22/353 G.K.G. Gayasha Sandeepa
// ============================================================

`timescale 1ns/100ps

module cpu_cache_tb;

    //Clock & Reset
    reg CLK, RESET;
    initial CLK = 1'b0;
    always #4 CLK = ~CLK;   //8 ns period

    //CPU ↔ Instruction Cache interface
    wire [31:0] PC;     //Program counter output from CPU
    wire [31:0] INSTRUCTION;  //32-bit instruction word from I-cache → CPU
    wire   inst_busywait;//I-cache stalls CPU while high

    //I-Cache ↔ Instruction Memory interface
    wire    imem_read;        //I-cache → instruction_memory: read request
    wire [5:0]  imem_address;     //I-cache → instruction_memory: 6-bit block address
    wire [127:0] imem_readinst;   //instruction_memory → I-cache: 128-bit block
    wire    imem_busywait;  //instruction_memory → I-cache: busy flag

    //CPU ↔ Data Cache interface
    wire cpu_mem_read;
    wire cpu_mem_write;
    wire [7:0] cpu_mem_address;
    wire [7:0] cpu_mem_writedata;
    wire [7:0] cpu_mem_readdata;
    wire cpu_mem_busywait;

    //D-Cache ↔ Data Memory interface
    wire dmem_read;
    wire dmem_write;
    wire [5:0] dmem_address;
    wire [31:0] dmem_writedata;
    wire [31:0] dmem_readdata;
    wire dmem_busywait;

    //Performance counters
    integer total_cycles;
    integer icache_stall_cycles; //cycles stalled for instruction cache
    integer dcache_stall_cycles; //cycles stalled for data cache

    always @(posedge CLK) begin
        if (!RESET) begin
            total_cycles = total_cycles + 1;
            if (inst_busywait)
                icache_stall_cycles = icache_stall_cycles + 1;
            if (cpu_mem_busywait)
                dcache_stall_cycles = dcache_stall_cycles + 1;
        end
    end

    //Waveform dump
    initial begin
        $dumpfile("cpu_cache_tb.vcd");
        $dumpvars(0, cpu_cache_tb);
    end

    //Cycle monitor (fires every posedge)
    always @(posedge CLK) begin
        #1; //sample after posedge settling
        $display(
            "  t=%0t | PC=%3d | I$: ST=%0d BW=%b | D$: ST=%0d R=%b W=%b A=%h BW=%b | INSTR=%h",
            $time,
            PC,
            DUT_ICACHE.state, inst_busywait,
            DUT_DCACHE.state,
            cpu_mem_read, cpu_mem_write,
            cpu_mem_address, cpu_mem_busywait,
            INSTRUCTION
        );
    end

    //Module instantiations

    //CPU (Lab 7 version – two BUSYWAIT inputs)
    cpu_cached DUT_CPU (
        .CLK    (CLK),
        .RESET  (RESET),
        .PC     (PC),
        .INSTRUCTION  (INSTRUCTION),
        // Data cache ports
        .MEM_READ     (cpu_mem_read),
        .MEM_WRITE    (cpu_mem_write),
        .MEM_ADDRESS  (cpu_mem_address),
        .MEM_WRITEDATA(cpu_mem_writedata),
        .MEM_READDATA (cpu_mem_readdata),
        .MEM_BUSYWAIT (cpu_mem_busywait),
        //Instruction cache stall (Lab 7 addition)
        .INST_BUSYWAIT(inst_busywait)
    );

    // Instruction Cache (Lab 7: 128B, 8 lines, 16B/block, direct-mapped)
    instruction_cache DUT_ICACHE (
        .CLOCK   (CLK),
        .RESET   (RESET),
        .PC      (PC[9:0]),       // 10-bit byte address from CPU
        .INSTRUCTION (INSTRUCTION),   // 32-bit word returned to CPU
        .BUSYWAIT    (inst_busywait), // I-cache stall signal to CPU
        //Instruction Memory interface
        .mem_read    (imem_read),
        .mem_address (imem_address),
        .mem_readinst(imem_readinst),
        .mem_busywait(imem_busywait)
    );

    //Instruction Memory (1024-Byte, returns 16-Byte blocks)
    instruction_memory DUT_IMEM (
        .clock   (CLK),
        .read    (imem_read),
        .address (imem_address),
        .readinst(imem_readinst),
        .busywait(imem_busywait)
    );

    //Data Cache (Lab 6: 32B, 8 lines, 4B/block, write-back write-allocate)
    dcache DUT_DCACHE (
        .CLOCK     (CLK),
        .RESET     (RESET),
        .READ      (cpu_mem_read),
        .WRITE    (cpu_mem_write),
        .ADDRESS   (cpu_mem_address),
        .WRITEDATA   (cpu_mem_writedata),
        .READDATA  (cpu_mem_readdata),
        .BUSYWAIT   (cpu_mem_busywait),
        .mem_read    (dmem_read),
        .mem_write  (dmem_write),
        .mem_address (dmem_address),
        .mem_writedata(dmem_writedata),
        .mem_readdata (dmem_readdata),
        .mem_busywait (dmem_busywait)
    );

    // Data Memory (block-level, 20-cycle latency from Lab 6)
    dmem DUT_DMEM (
        .mem_clock    (CLK),
        .mem_address  (dmem_address),
        .mem_writedata(dmem_writedata),
        .mem_readdata (dmem_readdata),
        .mem_read     (dmem_read),
        .mem_write    (dmem_write),
        .mem_busywait (dmem_busywait)
    );

    //Instruction encoding helpers
    //CO2070 ISA encoding (matches cpu_cached.v):
    //[31:24] = OPCODE
    //[23:16] = byte1 (holds RD[18:16] or target_offset[23:16])
    //[15:8]  = byte2 (holds RT[10:8])
    //[7:0]   = byte3 (holds RS[2:0] or 8-bit immediate)
    //Pack helper: I(op, b1, b2, b3) = {op, b1, b2, b3}

    localparam R0=3'h0, R1=3'h1, R2=3'h2, R3=3'h3,
               R4=3'h4, R5=3'h5, R6=3'h6, R7=3'h7;

    localparam OP_ADD   = 8'h00, OP_SUB   = 8'h01,
               OP_AND   = 8'h02, OP_OR    = 8'h03,
               OP_MOV   = 8'h04, OP_LOADI = 8'h05,
               OP_J     = 8'h06, OP_BEQ   = 8'h07,
               OP_BNE   = 8'h08, OP_LWD   = 8'h09,
               OP_LWI   = 8'h0A, OP_SWD   = 8'h0B,
               OP_SWI   = 8'h0C;

    // Build 32-bit instruction word from 4 bytes
    function [31:0] I;
        input [7:0] op, b1, b2, b3;
        begin I = {op, b1, b2, b3}; end
    endfunction

    //Helper: Load a 32-bit instruction word into instruction_memory
    //at byte address `addr`.
    //The instruction_memory stores bytes in little-endian order:
    //memory_array[addr+0] = word[7:0]   (LSB)
    //memory_array[addr+1] = word[15:8]
    //memory_array[addr+2] = word[23:16]
    //memory_array[addr+3] = word[31:24]  (MSB)
    //The 128-bit readinst block is assembled as:
    //readinst[7:0]   = memory_array[block_base+0]
    //readinst[15:8]  = memory_array[block_base+1]
    //...
    //readinst[127:120] = memory_array[block_base+15]
    //   Our cache selects word at offset[3:2]:
    //     word0 = readinst[31:0]   → byte addr offset 0–3
    //     word1 = readinst[63:32]  → byte addr offset 4–7
    //     word2 = readinst[95:64]  → byte addr offset 8–11
    //     word3 = readinst[127:96] → byte addr offset 12–15
    task load_instr;
        input [9:0] byte_addr;   // PC value (byte address)
        input [31:0] instr;      // 32-bit instruction word
        begin
            // Little-endian byte storage
            DUT_IMEM.memory_array[byte_addr+0] = instr[7:0];   // LSB byte
            DUT_IMEM.memory_array[byte_addr+1] = instr[15:8];
            DUT_IMEM.memory_array[byte_addr+2] = instr[23:16];
            DUT_IMEM.memory_array[byte_addr+3] = instr[31:24]; // MSB byte (OPCODE)
        end
    endtask
    //Helper tasks
  

    //Reset system and clear counters
    task do_reset;
        begin
            RESET               = 1'b1;
            total_cycles        = 0;
            icache_stall_cycles = 0;
            dcache_stall_cycles = 0;
            repeat (4) @(posedge CLK);
            #1;
            RESET = 1'b0;
            @(posedge CLK); //one idle cycle
        end
    endtask

    //Run for N clock cycles
    task run_cycles;
        input integer n;
        integer c;
        begin
            for (c = 0; c < n; c = c + 1)
                @(posedge CLK);
        end
    endtask

    //Print performance summary
    task print_perf;
        input integer instr_count;
        begin
            $display("  Performance Summary ");
            $display("  Total cycles        : %0d", total_cycles);
            $display("  I-Cache stall cycles: %0d  (instruction fetch misses)", icache_stall_cycles);
            $display("  D-Cache stall cycles: %0d  (data memory misses)", dcache_stall_cycles);
            $display("  Instructions run    : %0d", instr_count);
            if (instr_count > 0)
                $display("  Effective CPI       : %.2f", total_cycles * 1.0 / instr_count);
            $display("------------------------------------------------------------");
        end
    endtask

    

    // INSTRUCTION MEMORY TIMING NOTE:
    //   The instruction_memory (imem_for_icache.v) applies #40 per byte
    //   sequentially → 16 bytes × #40 = 640 ns = 80 clock cycles (8 ns/cycle).
    //   Each cold miss therefore stalls the CPU for ~82 cycles.
    //
    // Test programs use our CPU's ISA encoding: OPCODE=[31:24].
    // We load instructions via the `load_instr` task which writes bytes
    // into DUT_IMEM.memory_array[] in little-endian order to match
    // how the instruction_memory assembles its 128-bit readinst output.
    //
    // Address split for I-cache (10-bit PC):
    //   Tag[9:7]=3b | Index[6:4]=3b | Offset[3:0]=4b
    //   Block 0: PC 0x000–0x00F  (offset 0–15, 4 words)
    //   Block 1: PC 0x010–0x01F  (next 16 bytes)

    initial begin
        $display("");
        $display("================================================================");
        $display("  CO2070 Lab 7 - Instruction Cache + Full System Testbench");
        $display("  Group 38 | E/22/184 | E/22/353");
        $display("================================================================");

        // ============================================================
        // TEST 1: Instruction Cache – Cold Miss + Spatial Hit Pattern
        // ============================================================
        //
        // Program 1 – all 4 instructions in ONE 16-Byte block (block 0):
        //   PC= 0: loadi R4, #25    → R4 = 25
        //   PC= 4: loadi R5, #35    → R5 = 35
        //   PC= 8: add   R6, R4, R5 → R6 = R4+R5 = 60
        //   PC=12: j -1             → infinite loop (halt)
        //
        // Expected I-Cache behaviour:
        //   PC= 0 → COLD MISS  (~82 stall cycles; block 0 fetched)
        //   PC= 4 → HIT        (block 0, word 1 — no stall)
        //   PC= 8 → HIT        (block 0, word 2 — no stall)
        //   PC=12 → HIT        (block 0, word 3 — no stall, then loop)
        //
        // Expected register values after execution:
        //   R4 = 25 (0x19)
        //   R5 = 35 (0x23)
        //   R6 = 60 (0x3C) = R4 + R5
        

        $display("");
        $display("   Test 1: I-Cache Cold Miss + Spatial Hit Pattern ");
        $display("   Program: loadi R4,25 | loadi R5,35 | add R6,R4,R5 | j -1");
        $display("   Block 0 (PC 0-12): 1 cold miss then 3 hits.");

        // Load program into instruction_memory (little-endian byte order)
        //   Instruction format: {OPCODE[31:24], b1[23:16], b2[15:8], b3[7:0]}
        load_instr(10'd0,  I(OP_LOADI, {5'h0,R4}, 8'h00, 8'd25)); // loadi R4, #25
        load_instr(10'd4,  I(OP_LOADI, {5'h0,R5}, 8'h00, 8'd35)); // loadi R5, #35
        load_instr(10'd8,  I(OP_ADD,   {5'h0,R6}, {5'h0,R4}, {5'h0,R5})); // add R6,R4,R5
        load_instr(10'd12, I(OP_J,     8'hFF, 8'h00, 8'h00));     // j -1 (halt loop)

        do_reset;

        // instruction_memory latency: 16 bytes × 40ns = 640ns = 80 cycles/miss
        // + 2 FSM entry cycles = ~82 stall cycles per cold miss
        // Program execution: ~82 (miss) + 3 (3 hits) = ~85 cycles
        // Run 200 cycles for safety (allows the program to run several iterations)
        run_cycles(200);

        // Display register values
        $display("  Register dump after Test 1:");
        $display("    R4 = %0d (expect 25)", DUT_CPU.processor_registers.registers[4]);
        $display("    R5 = %0d (expect 35)", DUT_CPU.processor_registers.registers[5]);
        $display("    R6 = %0d (expect 60 = 25+35)", DUT_CPU.processor_registers.registers[6]);

        if (DUT_CPU.processor_registers.registers[4] === 8'd25 &&
            DUT_CPU.processor_registers.registers[5] === 8'd35 &&
            DUT_CPU.processor_registers.registers[6] === 8'd60)
            $display("    -> PASS: All register values correct.");
        else
            $display("    -> FAIL: One or more register values incorrect.");

        print_perf(3); // 3 executing instructions (loadi, loadi, add; j is a halt loop)

        // ============================================================
        // TEST 2: I-Cache Miss on a Second Block (inter-block miss)
        // ============================================================
        //
        // Program 2 – instructions span TWO 16-Byte blocks:
        //   Block 0 (PC 0–12):
        //     PC= 0: loadi R1, #10   → R1 = 10
        //     PC= 4: loadi R2, #20   → R2 = 20
        //     PC= 8: add   R3, R1, R2 → R3 = 30
        //     PC=12: j +0             → jump to PC=16 (next block)
        //   Block 1 (PC 16–28):
        //     PC=16: sub   R3, R3, R1  → R3 = 30-10 = 20
        //     PC=20: j -1              → halt loop
        //
        // Expected I-Cache behaviour:
        //   PC= 0 → COLD MISS  (block 0 fetched, ~82 stall cycles)
        //   PC= 4 → HIT        (block 0, word 1)
        //   PC= 8 → HIT        (block 0, word 2)
        //   PC=12 → HIT        (block 0, word 3)
        //   PC=16 → COLD MISS  (block 1 fetched, ~82 stall cycles)
        //   PC=20 → HIT        (block 1, word 1, halt loop)
        //
        // Expected register values:
        //   R1 = 10, R2 = 20, R3 = 20 (= 30 - 10)

        $display("");
        $display("   Test 2: I-Cache Second Block Miss (cross-block) ");
        $display("   Program spans 2 blocks: cold miss, 3 hits, cold miss, hit.");
        $display("   Expected: 2 cold misses (~82 cycles each), then hits.");

        // Clear instruction memory by filling with NOPs (j+0 = opcode 0x06 target 0)
        begin : fill_nop
            integer fi;
            for (fi = 0; fi < 64; fi = fi + 1) begin
                DUT_IMEM.memory_array[fi*4+0] = 8'h00; // j target byte 0
                DUT_IMEM.memory_array[fi*4+1] = 8'h00;
                DUT_IMEM.memory_array[fi*4+2] = 8'h00;
                DUT_IMEM.memory_array[fi*4+3] = OP_J;  // opcode for j
            end
        end

        // Block 0 (PC 0–12)
        load_instr(10'd0,  I(OP_LOADI, {5'h0,R1}, 8'h00, 8'd10));          // loadi R1, #10
        load_instr(10'd4,  I(OP_LOADI, {5'h0,R2}, 8'h00, 8'd20));          // loadi R2, #20
        load_instr(10'd8,  I(OP_ADD,   {5'h0,R3}, {5'h0,R1}, {5'h0,R2})); // add R3, R1, R2
        load_instr(10'd12, I(OP_J,     8'h00, 8'h00, 8'h00));              // j +0  → PC=16

        // Block 1 (PC 16–28)
        load_instr(10'd16, I(OP_SUB,   {5'h0,R3}, {5'h0,R3}, {5'h0,R1})); // sub R3,R3,R1
        load_instr(10'd20, I(OP_J,     8'hFF, 8'h00, 8'h00));              // j -1  → halt

        do_reset;

        // 2 cold misses × ~82 cycles + 5 hits = ~169 + 5 = ~174 cycles
        // Run 400 cycles for safety
        run_cycles(400);

        $display("  Register dump after Test 2:");
        $display("    R1 = %0d (expect 10)", DUT_CPU.processor_registers.registers[1]);
        $display("    R2 = %0d (expect 20)", DUT_CPU.processor_registers.registers[2]);
        $display("    R3 = %0d (expect 20 = 30-10)", DUT_CPU.processor_registers.registers[3]);

        if (DUT_CPU.processor_registers.registers[1] === 8'd10 &&
            DUT_CPU.processor_registers.registers[2] === 8'd20 &&
            DUT_CPU.processor_registers.registers[3] === 8'd20)
            $display("    -> PASS: All register values correct.");
        else
            $display("    -> FAIL: One or more register values incorrect.");

        print_perf(5); // 5 instructions: 3 in block 0 + 1 jump + sub in block 1

        // ============================================================
        // TEST 3: I-Cache + D-Cache Combined (load-word with icache)
        // ============================================================
        //
        // Program 3 – uses both instruction cache AND data cache:
        //   Block 0 (PC 0–12):
        //     PC= 0: loadi R1, #0x04   → R1 = 4 (data address)
        //     PC= 4: lwi   R2, #0x04   → R2 = dmem[4]  (D-cache read)
        //     PC= 8: lwi   R3, #0x05   → R3 = dmem[5]  (D-cache read, same block)
        //     PC=12: j -1              → halt loop
        //
        // Data memory (dmem.v) is pre-loaded with:
        //   dmem block 1 (addresses 0x04–0x07) = {0x07, 0x06, 0x05, 0x04}
        //   So dmem[4]=4, dmem[5]=5 (byte values = address values)
        //
        // Expected register values:
        //   R1 = 4   (from loadi)
        //   R2 = 4   (= dmem[4])
        //   R3 = 5   (= dmem[5])
        //
        // Expected I-Cache: 1 cold miss at PC=0 (~82 stall cycles)
        // Expected D-Cache: 1 cold miss for lwi R2 (~22 stall cycles), hit for R3

        $display("");
        $display("   Test 3: I-Cache + D-Cache Combined");
        $display("   Program: loadi R1,4 | lwi R2,4 | lwi R3,5 | j-1");
        $display("   Expected: I-cache miss at PC=0, D-cache miss on first lwi.");

        // Load program
        load_instr(10'd0,  I(OP_LOADI, {5'h0,R1}, 8'h00, 8'h04));          // loadi R1, 0x04
        load_instr(10'd4,  I(OP_LWI,   {5'h0,R2}, 8'h00, 8'h04));          // lwi R2, 0x04
        load_instr(10'd8,  I(OP_LWI,   {5'h0,R3}, 8'h00, 8'h05));          // lwi R3, 0x05
        load_instr(10'd12, I(OP_J,     8'hFF, 8'h00, 8'h00));              // j -1 (halt)

        // Clear block 1 in imem (PC=16–28 not used by this test)
        DUT_IMEM.memory_array[16] = 8'h00;
        DUT_IMEM.memory_array[17] = 8'h00;
        DUT_IMEM.memory_array[18] = 8'h00;
        DUT_IMEM.memory_array[19] = OP_J;

        do_reset;

        // I-cache cold miss: ~82 cycles
        // D-cache cold miss (first lwi): ~22 cycles
        // D-cache hit (second lwi): 0 stall cycles
        // Total: ~82 + 22 + 3 = ~107 + margin
        run_cycles(300);

        $display("  Register dump after Test 3:");
        $display("    R1 = %0d (expect 4 = loadi)", DUT_CPU.processor_registers.registers[1]);
        $display("    R2 = %0d (expect 4 = dmem[4])", DUT_CPU.processor_registers.registers[2]);
        $display("    R3 = %0d (expect 5 = dmem[5])", DUT_CPU.processor_registers.registers[3]);

        if (DUT_CPU.processor_registers.registers[1] === 8'd4 &&
            DUT_CPU.processor_registers.registers[2] === 8'd4 &&
            DUT_CPU.processor_registers.registers[3] === 8'd5)
            $display("    -> PASS: All register values correct.");
        else
            $display("    -> FAIL: One or more register values incorrect.");

        $display("  I-Cache line 0: valid=%0b tag=%b",
                 DUT_ICACHE.valid_array[0], DUT_ICACHE.tag_array[0]);
        $display("  D-Cache state = %0d (0=IDLE)", DUT_DCACHE.state);
        if (DUT_DCACHE.state === 3'b000)
            $display("  D-Cache is IDLE -> PASS (no deadlock)");

        print_perf(3);

        // ============================================================
        // TEST 4: Fibonacci Sequence – Loop Body Temporal Locality
        // ============================================================
        //
        // Computes Fibonacci numbers iteratively using 3 cache blocks:
        //
        // Register map:
        //   R1 = F(n-2)   starts at 0  (F0)
        //   R2 = F(n-1)   starts at 1  (F1)
        //   R3 = F(n)     current result
        //   R4 = loop counter (starts at 4, counts down to 0)
        //   R5 = constant 1 (used as decrement value)
        //
        // Block 0 (PC 0x00–0x0F) — Setup (4 words):
        //   PC= 0: loadi R1, #0       → R1 = 0  (F0)
        //   PC= 4: loadi R2, #1       → R2 = 1  (F1)
        //   PC= 8: loadi R4, #4       → R4 = 4  (loop runs 4 times → F2..F5)
        //   PC=12: loadi R5, #1       → R5 = 1  (constant decrement)
        //
        // Block 1 (PC 0x10–0x1F) — Loop Body (4 words):
        //   PC=16: add  R3, R1, R2    → R3 = F(n)
        //   PC=20: mov  R1, R2        → R1 = old F(n-1)
        //   PC=24: mov  R2, R3        → R2 = new F(n)
        //   PC=28: sub  R4, R4, R5   → R4-- (counter decrement)
        //
        // Block 2 (PC 0x20–0x23) — Branch + Halt:
        //   PC=32: bne  R4, R0, -5   → if R4 != 0, jump to PC=16 (loop body)
        //                              branch_target = PC_next + (offset<<2)
        //                              = 36 + (-5 * 4) = 36 - 20 = 16  ✓
        //                              -5 in 8-bit signed = 0xFB
        //   PC=36: j    -1           → infinite loop (halt)
        //
        // Expected I-Cache behaviour:
        //   PC= 0 → COLD MISS  (Block 0 fetched, ~82 stall cycles)
        //   PC= 4 → HIT        (Block 0, word 1)
        //   PC= 8 → HIT        (Block 0, word 2)
        //   PC=12 → HIT        (Block 0, word 3)
        //   PC=16 → COLD MISS  (Block 1 fetched, ~82 stall cycles) [iter 1]
        //   PC=20 → HIT        (Block 1, word 1)
        //   PC=24 → HIT        (Block 1, word 2)
        //   PC=28 → HIT        (Block 1, word 3)
        //   PC=32 → COLD MISS  (Block 2 fetched, ~82 stall cycles)
        //   PC=16 → HIT        (Block 1 still cached! iter 2 — 0 stall)
        //   PC=20,24,28 → HIT  (iter 2 — all hits)
        //   PC=32 → HIT        (Block 2 still cached!)
        //   (Same pattern for iter 3 and iter 4 — ALL HITS after first loop)
        //   PC=36 → HIT        (Block 2, word 1 — halt)
        //
        // Expected register values after 4 iterations:
        //   Iter 1: R3=1  (F2=0+1), R1=1, R2=1, R4=3
        //   Iter 2: R3=2  (F3=1+1), R1=1, R2=2, R4=2
        //   Iter 3: R3=3  (F4=1+2), R1=2, R2=3, R4=1
        //   Iter 4: R3=5  (F5=2+3), R1=3, R2=5, R4=0 → bne NOT taken → halt
        //   Final:  R3=5, R1=3, R2=5, R4=0
        //
        // Expected I-cache stall cycles: ~246 total (3 cold misses × ~82)
        // All loop iterations 2,3,4 → ZERO instruction-fetch stall cycles!

        $display("");
        $display("   Test 4: Fibonacci Sequence (Loop Temporal Locality)");
        $display("   Computes F(2)=1, F(3)=2, F(4)=3, F(5)=5 over 4 loop iters.");
        $display("   Block 0=setup, Block 1=loop body, Block 2=branch+halt.");
        $display("   Expect: 3 cold misses (~82 cyc each), rest are hits.");

        // Clear memory from Test 3 (set unused words to j -1 = 0x06FF0000)
        begin : fill_nop4
            integer fi4;
            for (fi4 = 0; fi4 < 64; fi4 = fi4 + 1) begin
                DUT_IMEM.memory_array[fi4*4+0] = 8'h00;
                DUT_IMEM.memory_array[fi4*4+1] = 8'h00;
                DUT_IMEM.memory_array[fi4*4+2] = 8'hFF;
                DUT_IMEM.memory_array[fi4*4+3] = OP_J;   // j -1 (safe NOP/halt)
            end
        end

        // ── Block 0: Setup (PC 0x000–0x00F) ────────────────────────────
        load_instr(10'd0,  I(OP_LOADI, {5'h0,R1}, 8'h00, 8'd0));             // loadi R1, #0
        load_instr(10'd4,  I(OP_LOADI, {5'h0,R2}, 8'h00, 8'd1));             // loadi R2, #1
        load_instr(10'd8,  I(OP_LOADI, {5'h0,R4}, 8'h00, 8'd4));             // loadi R4, #4
        load_instr(10'd12, I(OP_LOADI, {5'h0,R5}, 8'h00, 8'd1));             // loadi R5, #1

        // ── Block 1: Loop Body (PC 0x010–0x01F) ────────────────────────
        load_instr(10'd16, I(OP_ADD, {5'h0,R3}, {5'h0,R1}, {5'h0,R2}));      // add  R3, R1, R2
        load_instr(10'd20, I(OP_MOV, {5'h0,R1}, {5'h0,R2}, 8'h00));          // mov  R1, R2
        load_instr(10'd24, I(OP_MOV, {5'h0,R2}, {5'h0,R3}, 8'h00));          // mov  R2, R3
        load_instr(10'd28, I(OP_SUB, {5'h0,R4}, {5'h0,R4}, {5'h0,R5}));      // sub  R4, R4, R5

        // ── Block 2: Branch + Halt (PC 0x020–0x027) ────────────────────
        // bne R4, R0, -5:
        //   PC_next = 36 (0x24), target = 16 (0x10) = loop body
        //   offset = (16 - 36) / 4 = -5  →  8-bit signed = 0xFB
        //   Encoding: {OP_BNE, target_offset[23:16], RT[10:8], RS[2:0]}
        //   bne compares REGOUT1(RT=R4) vs REGOUT2(RS=R0); branches if R4 != R0
        load_instr(10'd32, I(OP_BNE, 8'hFB, {5'h0,R4}, {5'h0,R0}));          // bne R4,R0,-5
        load_instr(10'd36, I(OP_J,   8'hFF, 8'h00,     8'h00));               // j -1 (halt)

        do_reset;

        // Cycle budget:
        //   Block 0 cold miss: ~82 stall + 4 exec = ~86 cycles
        //   Block 1 cold miss (iter 1): ~82 stall + 4 exec = ~86 cycles
        //   Block 2 cold miss: ~82 stall + 1 branch exec = ~83 cycles
        //   Loop iters 2,3,4: 3 × (4 exec + 1 branch) = 15 cycles (ALL HITS)
        //   Halt loop (j -1 repeats): a few more cycles
        //   Total: ~86 + 86 + 83 + 15 = ~270 cycles + margin
        run_cycles(400);

        $display("  Register dump after Test 4 (Fibonacci):");
        $display("    R1 = %0d (expect 3 = F4)", DUT_CPU.processor_registers.registers[1]);
        $display("    R2 = %0d (expect 5 = F5)", DUT_CPU.processor_registers.registers[2]);
        $display("    R3 = %0d (expect 5 = F5 = last computed)", DUT_CPU.processor_registers.registers[3]);
        $display("    R4 = %0d (expect 0 = counter exhausted)", DUT_CPU.processor_registers.registers[4]);

        if (DUT_CPU.processor_registers.registers[3] === 8'd5 &&
            DUT_CPU.processor_registers.registers[4] === 8'd0)
            $display("    -> PASS: Fibonacci F(5)=5 correct, counter=0.");
        else
            $display("    -> FAIL: Fibonacci result or counter incorrect.");

        $display("  I-Cache state after Test 4:");
        $display("    Line 0 (setup block):  valid=%0b  tag=%b",
                 DUT_ICACHE.valid_array[0], DUT_ICACHE.tag_array[0]);
        $display("    Line 1 (loop block):   valid=%0b  tag=%b",
                 DUT_ICACHE.valid_array[1], DUT_ICACHE.tag_array[1]);
        $display("    Line 2 (branch block): valid=%0b  tag=%b",
                 DUT_ICACHE.valid_array[2], DUT_ICACHE.tag_array[2]);

        print_perf(22); // 4 setup + 4×4 loop body + 4 bne + 2 halt = ~22 instructions

        //FINAL SUMMARY

        $display("");
        $display("================================================================");
        $display("  All tests complete. Open cpu_cache_tb.vcd in GTKWave.");
        $display("  Key waveform observations to verify:");
        $display("    [1] I-Cache BUSYWAIT asserts ~82 cycles on first instruction fetch");
        $display("    [2] Subsequent fetches within same 16B block complete in 1 cycle");
        $display("    [3] I-Cache FSM: IDLE(0) → MEM_READ_START(1) → MEM_READ(2) → IDLE(0)");
        $display("    [4] I-Cache valid_array[0]=1 after first block load");
        $display("    [5] D-Cache BUSYWAIT asserts ~22 cycles on data miss (Test 3)");
        $display("    [6] No deadlock between I-Cache and D-Cache stalls");
        $display("    [7] Fibonacci Test 4: 3 cold misses (~82 cyc each)");
        $display("    [8] Fibonacci loop iters 2,3,4 have ZERO I-cache stall cycles");
        $display("    [9] Block 1 (PC 0x10-0x1F) reused 4 times; valid+tag unchanged");
        $display("================================================================");
        $finish;
    end

endmodule

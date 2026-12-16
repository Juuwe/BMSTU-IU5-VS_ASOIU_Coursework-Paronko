`timescale 1ns/1ps
module sim_tb;
    reg clk = 0, reset = 1;
    reg [3:0] pong_buttons = 0;
    reg [1:0] bcd_buttons = 0;
    wire [15:0] score, bcd;
    wire [127:0] rows;
    reg [127:0] frame_rows = 0;
    reg [15:0] frame_score = 0;
    integer frame_number = 0;
    integer pong_reads = 0;
    wire [1:0] flags;
    wire halt;
    reg [8*1024-1:0] rom_path, ram_path;
    integer ret, ticks, pb, bb, i, cycles, frame_start, remaining;
    game_soc dut (.clk(clk), .reset(reset), .pong_buttons(pong_buttons),
        .bcd_buttons(bcd_buttons), .pong_score(score), .bcd_display(bcd),
        .matrix_rows(rows), .flags(flags), .halt(halt));
    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (reset) begin
            frame_rows <= 0;
            frame_score <= 0;
            frame_number <= 0;
        end else if (dut.u_soc.data_we && dut.u_soc.data_addr == 16'h0305) begin
            frame_rows <= rows;
            frame_score <= score;
            frame_number <= frame_number + 1;
        end
    end
    always @(posedge clk) begin
        if (reset) pong_reads <= 0;
        else if (dut.u_soc.u_cpu.u_control.state_q == 5'd16 &&
                 dut.u_soc.data_addr == 16'hF000)
            pong_reads <= pong_reads + 1;
    end
    initial begin
        cycles = 0;
        if (!$value$plusargs("ROM=%s", rom_path) || !$value$plusargs("RAM=%s", ram_path)) begin
            $display("ERROR missing images"); $finish;
        end
        #1;
        $readmemh(rom_path, dut.u_soc.u_mem.u_rom.mem);
        $readmemh(ram_path, dut.u_soc.u_mem.u_ram.mem);
        repeat (3) @(negedge clk);
        reset = 0;
        $display("READY"); $fflush();
        while (1) begin
            ret = $fscanf(32'h80000000, "%d %d %d", ticks, pb, bb);
            if (ret != 3) $finish;
            pong_buttons = pb[3:0]; bcd_buttons = bb[1:0];
            if (ticks < 0) begin
                frame_start = frame_number;
                remaining = -ticks;
                while (remaining > 0 && frame_number == frame_start) begin
                    @(negedge clk); cycles = cycles + 1; remaining = remaining - 1;
                end
            end else begin
                repeat (ticks) begin @(negedge clk); cycles = cycles + 1; end
            end
            $write("{\"cycles\":%0d,\"pc\":%0d,\"ir\":%0d,\"fsm\":%0d,\"flags\":%0d,\"halt\":%0d,", cycles, dut.u_soc.u_cpu.pc, dut.u_soc.u_cpu.ir, dut.u_soc.u_cpu.u_control.state_q, flags, halt);
            $write("\"addr\":%0d,\"data_we\":%0d,\"wdata\":%0d,\"rdata\":%0d,\"instr_data\":%0d,\"mmio_rdata\":%0d,\"wb_data\":%0d,\"alu_a\":%0d,\"alu_b\":%0d,\"alu_y\":%0d,\"reg_we\":%0d,\"ir_we\":%0d,\"score\":%0d,\"bcd\":%0d,", dut.u_soc.data_addr, dut.u_soc.data_we, dut.u_soc.data_wdata, dut.u_soc.data_rdata, dut.u_soc.instr_data, dut.rdata, dut.u_soc.u_cpu.wb_data, dut.u_soc.u_cpu.rs1_data, dut.u_soc.u_cpu.alu_b, dut.u_soc.u_cpu.alu_y, dut.u_soc.u_cpu.reg_we, dut.u_soc.u_cpu.ir_we, score, bcd);
            $write("\"rs2_sel\":%0d,\"alu_b_sel\":%0d,\"wb_sel\":%0d,\"ra2\":%0d,\"pong_buttons\":%0d,\"bcd_buttons\":%0d,\"pong_reads\":%0d,", dut.u_soc.u_cpu.rs2_sel, dut.u_soc.u_cpu.alu_b_sel, dut.u_soc.u_cpu.wb_sel, dut.u_soc.u_cpu.ra2, pong_buttons, bcd_buttons, pong_reads);
            $write("\"frame_number\":%0d,\"frame_score\":%0d,", frame_number, frame_score);
            $write("\"paddles\":[%0d,%0d],", dut.u_soc.u_mem.u_ram.mem[10'h302], dut.u_soc.u_mem.u_ram.mem[10'h303]);
            $write("\"rows\":[");
            for (i=0;i<8;i=i+1) begin
                if (i != 0) $write(",");
                $write("%0d", rows[i*16 +: 16]);
            end
            $write("],\"frame_rows\":[");
            for (i=0;i<8;i=i+1) begin
                if (i != 0) $write(",");
                $write("%0d", frame_rows[i*16 +: 16]);
            end
            $write("],\"regs\":[");
            for (i=0;i<8;i=i+1) begin
                if (i != 0) $write(",");
                $write("%0d", dut.u_soc.u_cpu.u_regfile.regs[i]);
            end
            $write("],\"ram\":[");
            for (i=0;i<255;i=i+1) begin
                if (i != 0) $write(",");
                $write("%0d", dut.u_soc.u_mem.u_ram.mem[i]);
            end
            $display("]}"); $fflush();
        end
    end
endmodule

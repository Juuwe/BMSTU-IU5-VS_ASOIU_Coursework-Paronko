`timescale 1ns/1ps
module tb_game_soc;
    reg clk = 0, reset = 1;
    wire [15:0] score;
    wire [15:0] display_bcd;
    wire [127:0] matrix;
    wire halt;
    integer cycles = 0, errors = 0, checks = 0;
    game_soc #(.ROM_FILE("sim_build/pong_hw_test.hex")) dut (
        .clk(clk), .reset(reset), .pong_buttons(4'b1010), .bcd_buttons(2'b10),
        .pong_score(score), .bcd_display(display_bcd), .matrix_rows(matrix),
        .flags(), .halt(halt)
    );
    always #5 clk = ~clk;
    task check;
        input [15:0] actual, expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL game check %0d: %h expected %h", checks, actual, expected);
            end
        end
    endtask
    initial begin
        $dumpfile("sim_build/tb_game_soc.vcd");
        $dumpvars(0, tb_game_soc);
        repeat (3) @(negedge clk);
        reset = 0;
        while (halt !== 1'b1 && cycles < 3000) begin
            @(negedge clk); cycles = cycles + 1;
        end
        check({15'b0,halt}, 1);
        check(dut.u_soc.u_mem.u_ram.mem[10'h200], 1);
        check(dut.u_soc.u_mem.u_ram.mem[10'h201], 0);
        check(dut.u_soc.u_mem.u_ram.mem[10'h202], 10);
        check(dut.u_soc.u_mem.u_ram.mem[10'h203], 16'h1234);
        check(dut.u_soc.u_mem.u_ram.mem[10'h204], 2);
        check(dut.u_soc.u_mem.u_ram.mem[10'h205], 16'hab42);
        check(dut.u_soc.u_mem.u_ram.mem[10'h206], 0);
        check(score, 16'h1234);
        check(display_bcd, 16'hab42);
        check(matrix[15:0], 16'h55);
        reset = 1;
        repeat (3) @(negedge clk);
        check(score, 0);
        check(display_bcd, 0);
        check(matrix[15:0], 0);
        if (errors == 0) $display("PASS tb_game_soc: %0d checks", checks);
        else $display("FAIL tb_game_soc: %0d errors / %0d checks", errors, checks);
        $finish;
    end
endmodule

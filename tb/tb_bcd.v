`timescale 1ns/1ps

module tb_bcd;
    reg clk = 0;
    reg reset = 1;
    reg [1:0] buttons = 0;
    wire [15:0] display_bcd;
    wire halt;
    integer errors = 0;
    integer checks = 0;
    integer i;

    bcd_soc #(.ROM_FILE("sim_build/bcd.hex")) dut (
        .clk(clk), .reset(reset), .buttons(buttons), .display_bcd(display_bcd),
        .matrix_rows(), .flags(), .halt(halt)
    );
    always #5 clk = ~clk;

    function [7:0] as_bcd;
        input integer n;
        begin as_bcd = ((n / 10) << 4) | (n % 10); end
    endfunction

    task expect_display;
        input [15:0] expected;
        begin
            checks = checks + 1;
            if (display_bcd !== expected || halt !== 1'b0) begin
                errors = errors + 1;
                $display("FAIL BCD: display=%h expected=%h halt=%b", display_bcd, expected, halt);
            end
        end
    endtask

    task press;
        input [1:0] key;
        input [7:0] expected;
        begin
            @(negedge clk); buttons = key;
            repeat (400) @(negedge clk);
            expect_display(expected);
            // Удержание не должно повторять действие.
            repeat (400) @(negedge clk);
            expect_display(expected);
            buttons = 0;
            repeat (300) @(negedge clk);
        end
    endtask

    initial begin
        $dumpfile("sim_build/tb_bcd.vcd");
        $dumpvars(0, tb_bcd);
        repeat (3) @(negedge clk);
        reset = 0;
        repeat (300) @(negedge clk);
        expect_display(8'h00);
        press(2'b10, 8'h99);
        press(2'b01, 8'h00);
        for (i = 1; i < 100; i = i + 1)
            press(2'b01, as_bcd(i));
        press(2'b01, 8'h00);
        for (i = 99; i >= 0; i = i - 1)
            press(2'b10, as_bcd(i));
        press(2'b11, 8'h00);
        // Переход от двух кнопок к одной без полного отпускания игнорируется.
        buttons = 2'b11;
        repeat (300) @(negedge clk);
        buttons = 2'b01;
        repeat (400) @(negedge clk);
        expect_display(8'h00);
        buttons = 0;
        repeat (300) @(negedge clk);
        press(2'b01, 8'h01);
        reset = 1;
        repeat (3) @(negedge clk);
        expect_display(8'h00);
        reset = 0;
        repeat (300) @(negedge clk);
        expect_display(8'h00);
        if (errors == 0) $display("PASS tb_bcd: %0d checks", checks);
        else $display("FAIL tb_bcd: %0d errors / %0d checks", errors, checks);
        $finish;
    end
endmodule

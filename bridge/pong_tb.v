`timescale 1ns/1ps
module pong_tb;
    reg clk = 0, reset = 1;
    reg [3:0] buttons = 0;
    wire [15:0] score;
    wire [127:0] matrix;
    wire halt;
    game_soc #(.ROM_FILE("sim_build/pong.hex"), .RAM_FILE("sim_build/pong.ram.hex")) dut (
        .clk(clk), .reset(reset), .pong_buttons(buttons), .bcd_buttons(2'b0),
        .pong_score(score), .bcd_display(), .matrix_rows(matrix), .flags(), .halt(halt)
    );
    always #5 clk = ~clk;
    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        forever begin
            repeat (1800) @(negedge clk);
            $pong_frame(buttons, matrix, score);
            if (halt) begin
                $display("CPU halted unexpectedly");
                $finish;
            end
        end
    end
endmodule

`timescale 1ns/1ps
module tb_pong;
    reg clk = 0, reset = 1;
    reg [3:0] buttons = 0;
    wire [15:0] score;
    wire [127:0] matrix;
    wire halt;
    integer errors = 0, checks = 0, n;
    game_soc #(.ROM_FILE("sim_build/pong.hex"), .RAM_FILE("sim_build/pong.ram.hex")) dut (
        .clk(clk), .reset(reset), .pong_buttons(buttons), .bcd_buttons(2'b0),
        .pong_score(score), .bcd_display(), .matrix_rows(matrix), .flags(), .halt(halt)
    );
    always #5 clk = ~clk;
    task require;
        input condition;
        input [255:0] name;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) begin
                errors = errors + 1;
                $display("FAIL pong: %0s", name);
            end
        end
    endtask
    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        n = 0;
        while (dut.u_soc.u_mem.u_ram.mem[10'h301] !== 16'd1 && n < 30000) begin
            @(negedge clk); n = n + 1;
        end
        require(n < 30000 && score == 0, "right paddle reflects");
        require(matrix[63:48] == 16'h0089 || matrix[63:48] == 16'h00c1 || matrix[63:48] == 16'h00a1 || matrix[63:48] == 16'h0091 || matrix[63:48] == 16'h0085 || matrix[63:48] == 16'h0083 || matrix[63:48] == 16'h0081, "render row 3");
        // Поднять левую ракетку до верхней границы, не удерживая кнопку до счёта.
        buttons = 4'b0001;
        n = 0;
        while (dut.u_soc.u_mem.u_ram.mem[10'h302] !== 0 && n < 30000) begin
            @(negedge clk); n = n + 1;
        end
        buttons = 0;
        require(n < 30000, "left paddle reaches top");
        n = 0;
        while (score[15:8] != 1 && n < 50000) begin
            @(negedge clk); n = n + 1;
        end
        require(n < 50000 && score[7:0] == 0, "left miss scores right");
        repeat (100) @(negedge clk);
        require(dut.u_soc.u_mem.u_ram.mem[10'h301] == 0, "serve moves away from left miss");
        repeat (1000) @(negedge clk);
        require(dut.u_soc.u_mem.u_ram.mem[10'h300] == 3 && matrix[51] == 1'b1,
                "serve pause shows ball in center");
        repeat (3000) @(negedge clk);
        require(score == 16'h0100, "score remains stable during serve pause");
        buttons = 4'b0010;
        n = 0;
        while (dut.u_soc.u_mem.u_ram.mem[10'h302] !== 3 && n < 30000) begin
            @(negedge clk); n = n + 1;
        end
        buttons = 0;
        require(n < 30000, "left paddle returns to ball row");
        buttons = 4'b1000;
        n = 0;
        while (dut.u_soc.u_mem.u_ram.mem[10'h303] !== 7 && n < 40000) begin
            @(negedge clk); n = n + 1;
        end
        buttons = 0;
        require(n < 40000, "right paddle reaches bottom");
        n = 0;
        while (score[7:0] != 1 && n < 100000) begin
            @(negedge clk); n = n + 1;
        end
        require(n < 100000, "right miss scores left");
        repeat (100) @(negedge clk);
        require(dut.u_soc.u_mem.u_ram.mem[10'h301] == 1, "serve moves away from right miss");
        require(halt === 1'b0, "game runs continuously");
        reset = 1;
        repeat (3) @(negedge clk);
        require(score == 0 && matrix == 0, "reset clears score and screen");
        if (errors == 0) $display("PASS tb_pong: %0d checks", checks);
        else $display("FAIL tb_pong: %0d errors / %0d checks", errors, checks);
        $finish;
    end
endmodule

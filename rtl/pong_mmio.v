`timescale 1ns/1ps

module pong_mmio(
    input wire clk,
    input wire reset,
    input wire [3:0] buttons,
    input wire [7:0] addr,
    input wire we,
    input wire [15:0] wdata,
    output reg [15:0] rdata,
    output reg [15:0] score
);
    always @* begin
        case (addr)
            8'h00: rdata = {12'b0, buttons};
            8'h01: rdata = score;
            default: rdata = 16'b0;
        endcase
    end
    always @(posedge clk) begin
        if (reset) score <= 16'b0;
        else if (we && addr == 8'h01) score <= wdata;
    end
endmodule

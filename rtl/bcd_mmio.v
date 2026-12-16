`timescale 1ns/1ps

// Регистры кнопок и индикатора, подключаемые к внешней MMIO-шине soc_top.
module bcd_mmio(
    input wire clk,
    input wire reset,
    input wire [1:0] buttons,
    input wire [7:0] addr,
    input wire we,
    input wire [15:0] wdata,
    output reg [15:0] rdata,
    output reg [15:0] display_bcd
);
    always @* begin
        case (addr)
            8'h10: rdata = {14'b0, buttons};
            8'h11: rdata = display_bcd;
            default: rdata = 16'b0;
        endcase
    end

    always @(posedge clk) begin
        if (reset)
            display_bcd <= 16'b0;
        else if (we && addr == 8'h11)
            display_bcd <= wdata;
    end
endmodule

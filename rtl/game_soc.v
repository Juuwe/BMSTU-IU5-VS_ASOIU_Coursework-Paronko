`timescale 1ns/1ps

// Обе группы устройств используют общий MMIO-интерфейс существующей SoC.
module game_soc #(
    parameter ROM_FILE = "",
    parameter RAM_FILE = ""
)(
    input wire clk,
    input wire reset,
    input wire [3:0] pong_buttons,
    input wire [1:0] bcd_buttons,
    output wire [15:0] pong_score,
    output wire [15:0] bcd_display,
    output wire [127:0] matrix_rows,
    output wire [1:0] flags,
    output wire halt
);
    wire [7:0] addr;
    wire we;
    wire [15:0] wdata;
    wire [15:0] pong_rdata, bcd_rdata;
    wire [15:0] rdata = (addr == 8'h00 || addr == 8'h01) ? pong_rdata :
                        (addr == 8'h10 || addr == 8'h11) ? bcd_rdata : 16'b0;
    soc_top #(.ROM_FILE(ROM_FILE), .RAM_FILE(RAM_FILE)) u_soc (
        .clk(clk), .reset(reset), .mmio_rdata(rdata), .mmio_addr(addr),
        .mmio_we(we), .mmio_wdata(wdata), .matrix_rows(matrix_rows),
        .flags(flags), .halt(halt)
    );
    pong_mmio u_pong (
        .clk(clk), .reset(reset), .buttons(pong_buttons), .addr(addr),
        .we(we), .wdata(wdata), .rdata(pong_rdata), .score(pong_score)
    );
    bcd_mmio u_bcd (
        .clk(clk), .reset(reset), .buttons(bcd_buttons), .addr(addr),
        .we(we), .wdata(wdata), .rdata(bcd_rdata), .display_bcd(bcd_display)
    );
endmodule

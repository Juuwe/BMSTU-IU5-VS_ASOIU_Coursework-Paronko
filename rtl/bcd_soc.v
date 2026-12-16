`timescale 1ns/1ps

// Готовая конфигурация SoC для прошивки BCD Counter.
module bcd_soc #(
    parameter ROM_FILE = "",
    parameter RAM_FILE = ""
)(
    input wire clk,
    input wire reset,
    input wire [1:0] buttons,
    output wire [15:0] display_bcd,
    output wire [127:0] matrix_rows,
    output wire [1:0] flags,
    output wire halt
);
    wire [15:0] mmio_rdata;
    wire [7:0] mmio_addr;
    wire mmio_we;
    wire [15:0] mmio_wdata;

    soc_top #(.ROM_FILE(ROM_FILE), .RAM_FILE(RAM_FILE)) u_soc (
        .clk(clk), .reset(reset), .mmio_rdata(mmio_rdata),
        .mmio_addr(mmio_addr), .mmio_we(mmio_we), .mmio_wdata(mmio_wdata),
        .matrix_rows(matrix_rows), .flags(flags), .halt(halt)
    );
    bcd_mmio u_mmio (
        .clk(clk), .reset(reset), .buttons(buttons), .addr(mmio_addr),
        .we(mmio_we), .wdata(mmio_wdata), .rdata(mmio_rdata),
        .display_bcd(display_bcd)
    );
endmodule

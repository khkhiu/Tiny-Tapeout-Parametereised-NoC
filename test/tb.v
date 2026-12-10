`default_nettype none
`timescale 1ns / 1ps

/* Testbench wrapper: instantiates the design and makes signals easy to poke
   from cocotb. Parameters are passed through so the Makefile can sweep them. */
module tb #(
  parameter MESH_X      = 2,
  parameter MESH_Y      = 2,
  parameter ADDR_W      = 3,
  parameter FIFO_DEPTH  = 1,
  parameter SPAD0_DEPTH = 8,
  parameter NODE_SPAD   = 0
) ();

  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end

  reg clk;
  reg rst_n;
  reg ena;
  reg [7:0] ui_in;
  reg [7:0] uio_in;
  wire [7:0] uo_out;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;
`ifdef GL_TEST
  wire VPWR = 1'b1;
  wire VGND = 1'b0;
`endif

`ifdef GL_TEST
  tt_um_khkhiu_noc user_project (
      .VPWR(VPWR),
      .VGND(VGND),
`else
  tt_um_khkhiu_noc #(
      .MESH_X(MESH_X), .MESH_Y(MESH_Y), .ADDR_W(ADDR_W), .FIFO_DEPTH(FIFO_DEPTH),
      .SPAD0_DEPTH(SPAD0_DEPTH), .NODE_SPAD(NODE_SPAD)
  ) user_project (
`endif
      .ui_in  (ui_in),
      .uo_out (uo_out),
      .uio_in (uio_in),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (ena),
      .clk    (clk),
      .rst_n  (rst_n)
  );

endmodule

/*
 * Parameterised mesh network-on-chip for Tiny Tapeout.
 * MESH_X x MESH_Y XY-routed routers, one node each, and two 4-bit off-chip
 * links with a 4-phase handshake: EXT_A on router 0 (W), EXT_B on the last (E).
 *
 * Flit = {dest[ADDR_W-1:0], src[ADDR_W-1:0], op[1:0], data[7:0]}.
 * Addresses: 0..NN-1 nodes, NN = EXT_A, NN+1 = EXT_B; needs NN+2 <= 2**ADDR_W.
 *
 * Taped out on TT GF 26g (GF180MCU, 1x1 tile) as 3x1, ADDR_W=3, FIFO_DEPTH=1,
 * SPAD0_DEPTH=4: about 71% of the tile. A 2x2 mesh does not fit.
 * Keep these defaults in step with test/Makefile (the gate-level test uses them).
 */

`default_nettype none

module tt_um_khkhiu_noc #(
  parameter MESH_X      = 3,
  parameter MESH_Y      = 1,
  parameter ADDR_W      = 3,
  parameter FIFO_DEPTH  = 1,   // router input buffer: 1 = half rate, 2 = full rate
  parameter SPAD0_DEPTH = 4,   // scratchpad bytes at node 0
  parameter NODE_SPAD   = 0    // scratchpad bytes at other nodes (0 = echo only)
) (
  input  wire [7:0] ui_in,
  output wire [7:0] uo_out,
  input  wire [7:0] uio_in,
  output wire [7:0] uio_out,
  output wire [7:0] uio_oe,
  input  wire       ena, clk, rst_n
);
  localparam NN = MESH_X * MESH_Y, FW = 2*ADDR_W + 10;

  generate if (NN + 2 > (1 << ADDR_W)) begin : g_check
    ERROR_ADDR_W_too_small_for_MESH_X_times_MESH_Y u_error ();
  end endgenerate

  // Link A: in  ui[3:0] data, ui[4] req, uo[4] ack | out uo[3:0] data, uo[5] req, ui[5] ack
  // Link B: in uio[3:0] data, ui[6] req, uo[6] ack | out uio[7:4] data, uo[7] req, ui[7] ack
  wire [3:0] a_dout, b_dout;
  wire       a_ack, a_req, b_ack, b_req;
  assign uo_out  = {b_req, b_ack, a_req, a_ack, a_dout};
  assign uio_out = {b_dout, 4'b0000};
  assign uio_oe  = 8'hF0;
  wire _unused = &{ena, uio_in[7:4], 1'b0};

  wire          a_iv, a_ir, a_ov, a_or, b_iv, b_ir, b_ov, b_or;
  wire [FW-1:0] a_if, a_of, b_if, b_of;

  noc_link_rx #(.FW(FW)) u_a_rx (.clk(clk), .rst_n(rst_n), .d_in(ui_in[3:0]), .req_in(ui_in[4]),
    .ack_out(a_ack), .out_valid(a_iv), .out_ready(a_ir), .out_flit(a_if));
  noc_link_tx #(.FW(FW)) u_a_tx (.clk(clk), .rst_n(rst_n), .d_out(a_dout), .req_out(a_req),
    .ack_in(ui_in[5]), .in_valid(a_ov), .in_ready(a_or), .in_flit(a_of));
  noc_link_rx #(.FW(FW)) u_b_rx (.clk(clk), .rst_n(rst_n), .d_in(uio_in[3:0]), .req_in(ui_in[6]),
    .ack_out(b_ack), .out_valid(b_iv), .out_ready(b_ir), .out_flit(b_if));
  noc_link_tx #(.FW(FW)) u_b_tx (.clk(clk), .rst_n(rst_n), .d_out(b_dout), .req_out(b_req),
    .ack_in(ui_in[7]), .in_valid(b_ov), .in_ready(b_or), .in_flit(b_of));

  wire [NN-1:0]    li_v, li_r, lo_v, lo_r;   // li: node -> router, lo: router -> node
  wire [NN*FW-1:0] li_f, lo_f;

  noc_mesh #(.MESH_X(MESH_X), .MESH_Y(MESH_Y), .ADDR_W(ADDR_W), .FIFO_DEPTH(FIFO_DEPTH), .FW(FW)) u_mesh (
    .clk(clk), .rst_n(rst_n),
    .loc_in_valid(li_v), .loc_in_ready(li_r), .loc_in_flit(li_f),
    .loc_out_valid(lo_v), .loc_out_ready(lo_r), .loc_out_flit(lo_f),
    .a_in_valid(a_iv), .a_in_ready(a_ir), .a_in_flit(a_if),
    .a_out_valid(a_ov), .a_out_ready(a_or), .a_out_flit(a_of),
    .b_in_valid(b_iv), .b_in_ready(b_ir), .b_in_flit(b_if),
    .b_out_valid(b_ov), .b_out_ready(b_or), .b_out_flit(b_of));

  genvar n;
  generate for (n = 0; n < NN; n = n + 1) begin : g_node
    noc_node #(.ADDR_W(ADDR_W), .ME(n), .FW(FW), .SPAD_DEPTH(n == 0 ? SPAD0_DEPTH : NODE_SPAD)) u_node (
      .clk(clk), .rst_n(rst_n),
      .in_valid(lo_v[n]), .in_ready(lo_r[n]), .in_flit(lo_f[n*FW +: FW]),
      .out_valid(li_v[n]), .out_ready(li_r[n]), .out_flit(li_f[n*FW +: FW]));
  end endgenerate
endmodule
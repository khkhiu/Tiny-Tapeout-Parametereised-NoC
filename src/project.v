/*
 * Parameterised mesh network-on-chip for Tiny Tapeout.
 *
 * A MESH_X x MESH_Y mesh of XY-routed routers, one on-chip node per router,
 * and two off-chip 4-bit links (EXT_A on router 0's W port,
 * EXT_B on the last router's E port), each with a 4-phase req/ack handshake.
 *
 * Flit: { dest[ADDR_W-1:0], src[ADDR_W-1:0], op[1:0], data[7:0] }
 * With ADDR_W = 3 the flit is 16 bits, sent as 4 nibbles.
 * Addresses: 0..NN-1 on-chip nodes, NN = EXT_A, NN+1 = EXT_B.
 * NN + 2 must fit in ADDR_W bits (ADDR_W = 3 allows up to 6 routers).
 *
 * Area knobs, smallest to largest:
 *   MESH_X, MESH_Y   topology (2x1 is the safe fallback)
 *   FIFO_DEPTH       router input buffer depth (1 = half rate, 2 = full rate)
 *   SPAD0_DEPTH      bytes of scratchpad at node 0
 *   NODE_SPAD        bytes of scratchpad at every other node (0 = echo only)
 */

`default_nettype none

module tt_um_khkhiu_noc #(
  // Keep these in step with the defaults in test/Makefile.
  // Fallback if 3x1 does not fit: MESH_X=2, MESH_Y=1, ADDR_W=2, SPAD0_DEPTH=8.
  parameter MESH_X      = 3,
  parameter MESH_Y      = 1,
  parameter ADDR_W      = 3,
  parameter FIFO_DEPTH  = 1,
  parameter SPAD0_DEPTH = 4,
  parameter NODE_SPAD   = 0
) (
  input  wire [7:0] ui_in,
  output wire [7:0] uo_out,
  input  wire [7:0] uio_in,
  output wire [7:0] uio_out,
  output wire [7:0] uio_oe,
  input  wire       ena,
  input  wire       clk,
  input  wire       rst_n
);
  localparam NN = MESH_X * MESH_Y;
  localparam FW = 2 * ADDR_W + 10;

  // ---------------- pins ----------------
  // Link A: in  data ui[3:0], req ui[4], ack back on uo[4]
  //         out data uo[3:0], req uo[5], ack from outside on ui[5]
  // Link B: in  data uio[3:0], req ui[6], ack back on uo[6]
  //         out data uio[7:4], req uo[7], ack from outside on ui[7]
  wire [3:0] a_dout, b_dout;
  wire       a_ack_out, a_req_out, b_ack_out, b_req_out;

  assign uo_out  = {b_req_out, b_ack_out, a_req_out, a_ack_out, a_dout};
  assign uio_out = {b_dout, 4'b0000};
  assign uio_oe  = 8'hF0;

  wire _unused = &{ena, uio_in[7:4], 1'b0};

  // ---------------- links <-> mesh ----------------
  wire          a_in_valid, a_in_ready, a_out_valid, a_out_ready;
  wire          b_in_valid, b_in_ready, b_out_valid, b_out_ready;
  wire [FW-1:0] a_in_flit, a_out_flit, b_in_flit, b_out_flit;

  noc_link_rx #(.FW(FW)) u_a_rx (
    .clk(clk), .rst_n(rst_n),
    .d_in(ui_in[3:0]), .req_in(ui_in[4]), .ack_out(a_ack_out),
    .out_valid(a_in_valid), .out_ready(a_in_ready), .out_flit(a_in_flit)
  );
  noc_link_tx #(.FW(FW)) u_a_tx (
    .clk(clk), .rst_n(rst_n),
    .d_out(a_dout), .req_out(a_req_out), .ack_in(ui_in[5]),
    .in_valid(a_out_valid), .in_ready(a_out_ready), .in_flit(a_out_flit)
  );
  noc_link_rx #(.FW(FW)) u_b_rx (
    .clk(clk), .rst_n(rst_n),
    .d_in(uio_in[3:0]), .req_in(ui_in[6]), .ack_out(b_ack_out),
    .out_valid(b_in_valid), .out_ready(b_in_ready), .out_flit(b_in_flit)
  );
  noc_link_tx #(.FW(FW)) u_b_tx (
    .clk(clk), .rst_n(rst_n),
    .d_out(b_dout), .req_out(b_req_out), .ack_in(ui_in[7]),
    .in_valid(b_out_valid), .in_ready(b_out_ready), .in_flit(b_out_flit)
  );

  // ---------------- mesh ----------------
  wire [NN-1:0]    li_valid, li_ready, lo_valid, lo_ready;
  wire [NN*FW-1:0] li_flit, lo_flit;

  noc_mesh #(
    .MESH_X(MESH_X), .MESH_Y(MESH_Y), .ADDR_W(ADDR_W),
    .FIFO_DEPTH(FIFO_DEPTH), .FW(FW)
  ) u_mesh (
    .clk(clk), .rst_n(rst_n),
    .loc_in_valid(li_valid), .loc_in_ready(li_ready), .loc_in_flit(li_flit),
    .loc_out_valid(lo_valid), .loc_out_ready(lo_ready), .loc_out_flit(lo_flit),
    .a_in_valid(a_in_valid), .a_in_ready(a_in_ready), .a_in_flit(a_in_flit),
    .a_out_valid(a_out_valid), .a_out_ready(a_out_ready), .a_out_flit(a_out_flit),
    .b_in_valid(b_in_valid), .b_in_ready(b_in_ready), .b_in_flit(b_in_flit),
    .b_out_valid(b_out_valid), .b_out_ready(b_out_ready), .b_out_flit(b_out_flit)
  );

  // ---------------- on-chip nodes ----------------
  genvar n;
  generate
    for (n = 0; n < NN; n = n + 1) begin : g_node
      noc_node #(
        .ADDR_W(ADDR_W), .ME(n), .FW(FW),
        .SPAD_DEPTH(n == 0 ? SPAD0_DEPTH : NODE_SPAD)
      ) u_node (
        .clk(clk), .rst_n(rst_n),
        // router -> node
        .in_valid(lo_valid[n]), .in_ready(lo_ready[n]), .in_flit(lo_flit[n*FW +: FW]),
        // node -> router
        .out_valid(li_valid[n]), .out_ready(li_ready[n]), .out_flit(li_flit[n*FW +: FW])
      );
    end
  endgenerate

endmodule
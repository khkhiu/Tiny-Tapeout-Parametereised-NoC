// MESH_X x MESH_Y grid of routers. Exposes every local port, plus
// EXT_A (W of router 0) and EXT_B (E of the last router).
// Other edge ports are tied off: never valid, always ready.

`default_nettype none
/* verilator lint_off UNUSEDSIGNAL */

module noc_mesh #(
  parameter MESH_X = 2, MESH_Y = 2, ADDR_W = 3, FIFO_DEPTH = 1,
            FW = 2*ADDR_W + 10, NN = MESH_X * MESH_Y
) (
  input  wire             clk, rst_n,
  input  wire [NN-1:0]    loc_in_valid,  output wire [NN-1:0] loc_in_ready,
  input  wire [NN*FW-1:0] loc_in_flit,
  output wire [NN-1:0]    loc_out_valid, input  wire [NN-1:0] loc_out_ready,
  output wire [NN*FW-1:0] loc_out_flit,
  input  wire a_in_valid,  output wire a_in_ready,  input  wire [FW-1:0] a_in_flit,
  output wire a_out_valid, input  wire a_out_ready, output wire [FW-1:0] a_out_flit,
  input  wire b_in_valid,  output wire b_in_ready,  input  wire [FW-1:0] b_in_flit,
  output wire b_out_valid, input  wire b_out_ready, output wire [FW-1:0] b_out_flit
);
  localparam P_N = 1, P_E = 2, P_S = 3, P_W = 4;   // port 0 is L
  localparam EA = 0*5 + P_W, EB = (NN-1)*5 + P_E;   // port indices of the EXT links

  // Port k = router*5 + port, flattened.
  wire [NN*5-1:0]    in_v, in_r, out_v, out_r;
  wire [NN*5*FW-1:0] in_f, out_f;

  genvar n, p;
  generate
    for (n = 0; n < NN; n = n + 1) begin : g_r
      noc_router #(.MESH_X(MESH_X), .MESH_Y(MESH_Y), .X(n % MESH_X), .Y(n / MESH_X),
                   .ADDR_W(ADDR_W), .FIFO_DEPTH(FIFO_DEPTH), .FW(FW)) u_r (
        .clk(clk), .rst_n(rst_n),
        .in_valid (in_v [n*5 +: 5]), .in_ready (in_r [n*5 +: 5]), .in_flit (in_f [n*5*FW +: 5*FW]),
        .out_valid(out_v[n*5 +: 5]), .out_ready(out_r[n*5 +: 5]), .out_flit(out_f[n*5*FW +: 5*FW]));

      assign in_v[n*5]                 = loc_in_valid[n];
      assign in_f[n*5*FW +: FW]        = loc_in_flit[n*FW +: FW];
      assign loc_in_ready[n]           = in_r[n*5];
      assign loc_out_valid[n]          = out_v[n*5];
      assign loc_out_flit[n*FW +: FW]  = out_f[n*5*FW +: FW];
      assign out_r[n*5]                = loc_out_ready[n];

      for (p = P_N; p <= P_W; p = p + 1) begin : g_p
        localparam X = n % MESH_X, Y = n / MESH_X, K = n*5 + p;
        localparam HAS_NB = p == P_N ? Y > 0 : p == P_E ? X < MESH_X-1 :
                            p == P_S ? Y < MESH_Y-1 : X > 0;
        localparam NB  = p == P_N ? n - MESH_X : p == P_E ? n + 1 : p == P_S ? n + MESH_X : n - 1;
        localparam OPP = p == P_N ? P_S : p == P_E ? P_W : p == P_S ? P_N : P_E;
        localparam J   = NB*5 + OPP;   // the neighbour's port facing this one
        if (HAS_NB) begin : g_link
          assign in_v[K] = out_v[J], in_f[K*FW +: FW] = out_f[J*FW +: FW], out_r[K] = in_r[J];
        end else if (K == EA) begin : g_a
          assign in_v[K] = a_in_valid, in_f[K*FW +: FW] = a_in_flit, out_r[K] = a_out_ready;
          assign a_in_ready = in_r[K], a_out_valid = out_v[K], a_out_flit = out_f[K*FW +: FW];
        end else if (K == EB) begin : g_b
          assign in_v[K] = b_in_valid, in_f[K*FW +: FW] = b_in_flit, out_r[K] = b_out_ready;
          assign b_in_ready = in_r[K], b_out_valid = out_v[K], b_out_flit = out_f[K*FW +: FW];
        end else begin : g_off
          assign in_v[K] = 1'b0, in_f[K*FW +: FW] = 0, out_r[K] = 1'b1;
        end
      end
    end
  endgenerate
endmodule
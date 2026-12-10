// MESH_X x MESH_Y mesh of noc_router.
// Exposes each router's local port, plus two external ports:
//   EXT_A = W port of router (0, 0)
//   EXT_B = E port of router (MESH_X-1, MESH_Y-1)
// Every other edge port is tied off (never valid, always ready).

`default_nettype none
/* verilator lint_off UNUSEDSIGNAL */

module noc_mesh #(
  parameter MESH_X     = 2,
  parameter MESH_Y     = 2,
  parameter ADDR_W     = 3,
  parameter FIFO_DEPTH = 1,
  parameter FW         = 2 * ADDR_W + 10,
  parameter NN         = MESH_X * MESH_Y
) (
  input  wire            clk,
  input  wire            rst_n,
  // local ports, one per router (node n uses bit n / slice n)
  input  wire [NN-1:0]    loc_in_valid,
  output wire [NN-1:0]    loc_in_ready,
  input  wire [NN*FW-1:0] loc_in_flit,
  output wire [NN-1:0]    loc_out_valid,
  input  wire [NN-1:0]    loc_out_ready,
  output wire [NN*FW-1:0] loc_out_flit,
  // EXT_A
  input  wire            a_in_valid,
  output wire            a_in_ready,
  input  wire [FW-1:0]   a_in_flit,
  output wire            a_out_valid,
  input  wire            a_out_ready,
  output wire [FW-1:0]   a_out_flit,
  // EXT_B
  input  wire            b_in_valid,
  output wire            b_in_ready,
  input  wire [FW-1:0]   b_in_flit,
  output wire            b_out_valid,
  input  wire            b_out_ready,
  output wire [FW-1:0]   b_out_flit
);
  localparam P_L = 0, P_N = 1, P_E = 2, P_S = 3, P_W = 4;

  // Per-router, per-port signals, flattened: index (n*5 + p)
  wire [NN*5-1:0]    r_in_valid, r_in_ready, r_out_valid, r_out_ready;
  wire [NN*5*FW-1:0] r_in_flit, r_out_flit;

  genvar x, y;
  generate
    for (y = 0; y < MESH_Y; y = y + 1) begin : g_y
      for (x = 0; x < MESH_X; x = x + 1) begin : g_x
        localparam N  = y * MESH_X + x;
        localparam NE = N + 1;        // neighbour to the East
        localparam NW = N - 1;        // West
        localparam NS = N + MESH_X;   // South
        localparam NNb = N - MESH_X;  // North

        noc_router #(
          .MESH_X(MESH_X), .MESH_Y(MESH_Y), .X(x), .Y(y),
          .ADDR_W(ADDR_W), .FIFO_DEPTH(FIFO_DEPTH), .FW(FW)
        ) u_r (
          .clk(clk), .rst_n(rst_n),
          .in_valid (r_in_valid [N*5 +: 5]),
          .in_ready (r_in_ready [N*5 +: 5]),
          .in_flit  (r_in_flit  [N*5*FW +: 5*FW]),
          .out_valid(r_out_valid[N*5 +: 5]),
          .out_ready(r_out_ready[N*5 +: 5]),
          .out_flit (r_out_flit [N*5*FW +: 5*FW])
        );

        // ---- local port ----
        assign r_in_valid[N*5+P_L]                = loc_in_valid[N];
        assign r_in_flit [(N*5+P_L)*FW +: FW]     = loc_in_flit[N*FW +: FW];
        assign loc_in_ready[N]                    = r_in_ready[N*5+P_L];
        assign loc_out_valid[N]                   = r_out_valid[N*5+P_L];
        assign loc_out_flit[N*FW +: FW]           = r_out_flit[(N*5+P_L)*FW +: FW];
        assign r_out_ready[N*5+P_L]               = loc_out_ready[N];

        // ---- East side: input comes from the East neighbour's W output ----
        if (x < MESH_X - 1) begin : g_e
          assign r_in_valid[N*5+P_E]            = r_out_valid[NE*5+P_W];
          assign r_in_flit [(N*5+P_E)*FW +: FW] = r_out_flit[(NE*5+P_W)*FW +: FW];
          assign r_out_ready[N*5+P_E]           = r_in_ready[NE*5+P_W];
        end else if (N == NN - 1) begin : g_eb
          assign r_in_valid[N*5+P_E]            = b_in_valid;
          assign r_in_flit [(N*5+P_E)*FW +: FW] = b_in_flit;
          assign b_in_ready                     = r_in_ready[N*5+P_E];
          assign b_out_valid                    = r_out_valid[N*5+P_E];
          assign b_out_flit                     = r_out_flit[(N*5+P_E)*FW +: FW];
          assign r_out_ready[N*5+P_E]           = b_out_ready;
        end else begin : g_e0
          assign r_in_valid[N*5+P_E]            = 1'b0;
          assign r_in_flit [(N*5+P_E)*FW +: FW] = {FW{1'b0}};
          assign r_out_ready[N*5+P_E]           = 1'b1;
        end

        // ---- West side ----
        if (x > 0) begin : g_w
          assign r_in_valid[N*5+P_W]            = r_out_valid[NW*5+P_E];
          assign r_in_flit [(N*5+P_W)*FW +: FW] = r_out_flit[(NW*5+P_E)*FW +: FW];
          assign r_out_ready[N*5+P_W]           = r_in_ready[NW*5+P_E];
        end else if (N == 0) begin : g_wa
          assign r_in_valid[N*5+P_W]            = a_in_valid;
          assign r_in_flit [(N*5+P_W)*FW +: FW] = a_in_flit;
          assign a_in_ready                     = r_in_ready[N*5+P_W];
          assign a_out_valid                    = r_out_valid[N*5+P_W];
          assign a_out_flit                     = r_out_flit[(N*5+P_W)*FW +: FW];
          assign r_out_ready[N*5+P_W]           = a_out_ready;
        end else begin : g_w0
          assign r_in_valid[N*5+P_W]            = 1'b0;
          assign r_in_flit [(N*5+P_W)*FW +: FW] = {FW{1'b0}};
          assign r_out_ready[N*5+P_W]           = 1'b1;
        end

        // ---- South side ----
        if (y < MESH_Y - 1) begin : g_s
          assign r_in_valid[N*5+P_S]            = r_out_valid[NS*5+P_N];
          assign r_in_flit [(N*5+P_S)*FW +: FW] = r_out_flit[(NS*5+P_N)*FW +: FW];
          assign r_out_ready[N*5+P_S]           = r_in_ready[NS*5+P_N];
        end else begin : g_s0
          assign r_in_valid[N*5+P_S]            = 1'b0;
          assign r_in_flit [(N*5+P_S)*FW +: FW] = {FW{1'b0}};
          assign r_out_ready[N*5+P_S]           = 1'b1;
        end

        // ---- North side ----
        if (y > 0) begin : g_n
          assign r_in_valid[N*5+P_N]            = r_out_valid[NNb*5+P_S];
          assign r_in_flit [(N*5+P_N)*FW +: FW] = r_out_flit[(NNb*5+P_S)*FW +: FW];
          assign r_out_ready[N*5+P_N]           = r_in_ready[NNb*5+P_S];
        end else begin : g_n0
          assign r_in_valid[N*5+P_N]            = 1'b0;
          assign r_in_flit [(N*5+P_N)*FW +: FW] = {FW{1'b0}};
          assign r_out_ready[N*5+P_N]           = 1'b1;
        end
      end
    end
  endgenerate

endmodule
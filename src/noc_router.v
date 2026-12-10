// 5-port mesh router with XY routing.
//
// Ports: 0 = L (local node), 1 = N, 2 = E, 3 = S, 4 = W.
// x grows to the East, y grows to the South. Node id = y * MESH_X + x.
//
// Flit: { dest[ADDR_W-1:0], src[ADDR_W-1:0], op[1:0], data[7:0] }
// Every flit is a whole packet, so there is no wormhole locking.
//
// Destination addresses:
//   0 .. NN-1 : on-chip node at router (dest % MESH_X, dest / MESH_X)
//   NN        : EXT_A, the W port of router (0, 0)
//   NN + 1    : EXT_B, the E port of router (MESH_X-1, MESH_Y-1)
//   anything higher is treated as EXT_B
//
// XY routing on a mesh has no cyclic channel dependency, so the network
// cannot deadlock as long as every exit (local nodes, EXT links) keeps draining.
//
// Ports facing off the edge of the mesh are tied off in noc_mesh; routing
// never sends anything there, and synthesis removes their buffers.

`default_nettype none
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */

module noc_router #(
  parameter MESH_X     = 2,
  parameter MESH_Y     = 2,
  parameter X          = 0,
  parameter Y          = 0,
  parameter ADDR_W     = 3,
  parameter FIFO_DEPTH = 1,
  parameter FW         = 2 * ADDR_W + 10
) (
  input  wire          clk,
  input  wire          rst_n,
  input  wire [4:0]    in_valid,
  output wire [4:0]    in_ready,
  input  wire [5*FW-1:0] in_flit,
  output wire [4:0]    out_valid,
  input  wire [4:0]    out_ready,
  output wire [5*FW-1:0] out_flit
);
  localparam NN    = MESH_X * MESH_Y;
  localparam EXT_A = NN;
  localparam EXT_B = NN + 1;
  localparam P_L = 0, P_N = 1, P_E = 2, P_S = 3, P_W = 4;

  // ---------------- input buffers ----------------
  wire [4:0]      buf_valid;
  wire [4:0]      buf_pop;
  wire [FW-1:0]   buf_flit [0:4];

  // Which ports exist. Edge ports get no buffer at all, except the two that
  // carry EXT_A (W of router 0) and EXT_B (E of the last router).
  localparam LAST = (X == MESH_X - 1) && (Y == MESH_Y - 1);
  localparam [4:0] HAS = {
    (X > 0) || (X == 0 && Y == 0),        // W
    (Y < MESH_Y - 1),                     // S
    (X < MESH_X - 1) || LAST,             // E
    (Y > 0),                              // N
    1'b1                                  // L
  };

  // Ports whose upstream already holds its flit in a register (the local
  // node's reply register, the link receiver's shift register) skip the
  // input FIFO: valid/flit come straight in and in_ready is the pop.
  // Still no combinational loop: pop depends only on downstream ready,
  // which is always a register.
  localparam [4:0] BYP = {
    (X == 0 && Y == 0),                   // W  (EXT_A)
    1'b0,                                 // S
    LAST,                                 // E  (EXT_B)
    1'b0,                                 // N
    1'b1                                  // L
  };

  genvar i;
  generate
    for (i = 0; i < 5; i = i + 1) begin : g_in
      if (HAS[i] && BYP[i]) begin : g_byp
        assign buf_valid[i] = in_valid[i];
        assign buf_flit[i]  = in_flit[i*FW +: FW];
        assign in_ready[i]  = buf_pop[i];
      end else if (HAS[i]) begin : g_buf
        noc_fifo #(.W(FW), .DEPTH(FIFO_DEPTH)) u_fifo (
          .clk(clk), .rst_n(rst_n),
          .in_valid (in_valid[i]),
          .in_ready (in_ready[i]),
          .in_data  (in_flit[i*FW +: FW]),
          .out_valid(buf_valid[i]),
          .out_ready(buf_pop[i]),
          .out_data (buf_flit[i])
        );
      end else begin : g_nobuf
        assign in_ready[i]  = 1'b1;
        assign buf_valid[i] = 1'b0;
        assign buf_flit[i]  = {FW{1'b0}};
      end
    end
  endgenerate

  // ---------------- route computation ----------------
  function [2:0] route;
    input integer dest;
    integer tx, ty;
    begin
      if (dest < NN) begin
        tx = dest % MESH_X;
        ty = dest / MESH_X;
      end else if (dest == EXT_A) begin
        tx = 0;
        ty = 0;
      end else begin
        tx = MESH_X - 1;
        ty = MESH_Y - 1;
      end

      if      (tx > X) route = P_E;
      else if (tx < X) route = P_W;
      else if (ty > Y) route = P_S;
      else if (ty < Y) route = P_N;
      else if (dest == EXT_A) route = P_W;
      else if (dest >= NN)    route = P_E;   // EXT_B and out-of-range
      else                    route = P_L;
    end
  endfunction

  // The route function is only ever called with constants here, so it folds
  // away at elaboration: each router gets a small table, dest -> port.
  localparam ND = 1 << ADDR_W;
  wire [2:0] dir_tab [0:ND-1];
  genvar d;
  generate
    for (d = 0; d < ND; d = d + 1) begin : g_tab
      assign dir_tab[d] = route(d);
    end
  endgenerate

  wire [2:0] sel [0:4];
  generate
    for (i = 0; i < 5; i = i + 1) begin : g_route
      assign sel[i] = dir_tab[buf_flit[i][FW-1 -: ADDR_W]];
    end
  endgenerate

  // ---------------- output arbitration (round robin) ----------------
  // Mask-based round robin: prefer requesters above the last winner, else
  // the lowest one. The flit mux is AND-OR on the one-hot grant, so inputs
  // that can never request this output fold away in synthesis.
  genvar o;
  wire [4:0] grant [0:4];   // grant[o][i]: output o serves input i this cycle

  generate
    for (o = 0; o < 5; o = o + 1) begin : g_out
      reg  [4:0]    mask;   // inputs strictly above the last winner
      wire [4:0]    req;
      wire [4:0]    req_m = req & mask;
      wire [4:0]    pick  = (|req_m) ? req_m : req;
      wire [4:0]    g     = pick & (~pick + 5'd1);   // lowest set bit
      wire [FW-1:0] mux_c [0:5];   // AND-OR chain

      // XY routing never U-turns, and never turns from a Y port (N/S) onto
      // an X port (E/W) unless that X port is an EXT link. Marking those
      // paths illegal lets synthesis drop them from the crossbar.
      for (i = 0; i < 5; i = i + 1) begin : g_req
        localparam I_Y   = (i == P_N) || (i == P_S);
        localparam O_X   = (o == P_E) || (o == P_W);
        localparam O_EXT = (o == P_W && X == 0 && Y == 0) || (o == P_E && LAST);
        localparam LEGAL = !((i == o) && (i != P_L)) && !(I_Y && O_X && !O_EXT);
        if (LEGAL) begin : g_ok
          assign req[i] = buf_valid[i] & (sel[i] == o);
        end else begin : g_no
          assign req[i] = 1'b0;
        end
      end

      assign mux_c[0] = {FW{1'b0}};
      for (i = 0; i < 5; i = i + 1) begin : g_mux
        assign mux_c[i+1] = mux_c[i] | ({FW{g[i]}} & buf_flit[i]);
      end

      assign grant[o]             = g & {5{out_ready[o]}};
      assign out_valid[o]         = |req;
      assign out_flit[o*FW +: FW] = mux_c[5];

      always @(posedge clk) begin
        if (!rst_n)
          mask <= 5'b0;
        else if ((|req) && out_ready[o])
          mask <= ~((g << 1) - 5'd1);
      end
    end
  endgenerate

  // An input leaves its buffer when the output it asked for takes it.
  generate
    for (i = 0; i < 5; i = i + 1) begin : g_pop
      assign buf_pop[i] = grant[0][i] | grant[1][i] | grant[2][i] |
                          grant[3][i] | grant[4][i];
    end
  endgenerate

endmodule
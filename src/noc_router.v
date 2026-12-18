// 5-port XY router. Ports: 0 L, 1 N, 2 E, 3 S, 4 W. x grows East, y grows South.
// Flit = {dest, src, op[1:0], data[7:0]}; one flit is one packet.
// dest 0..NN-1 is node (dest % MESH_X, dest / MESH_X); NN is EXT_A (W of
// router 0); NN+1 and above is EXT_B (E of the last router).

`default_nettype none
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */
// UNOPTFLAT: the linter sees req/grant loops at whole-vector level; no bit loops
// (Yosys "check -assert" passes), so this warning is a false positive.
/* verilator lint_off UNOPTFLAT */

module noc_router #(
  parameter MESH_X = 2, MESH_Y = 2, X = 0, Y = 0,
            ADDR_W = 3, FIFO_DEPTH = 1, FW = 2*ADDR_W + 10
) (
  input  wire            clk, rst_n,
  input  wire [4:0]      in_valid,
  output wire [4:0]      in_ready,
  input  wire [5*FW-1:0] in_flit,
  output wire [4:0]      out_valid,
  input  wire [4:0]      out_ready,
  output wire [5*FW-1:0] out_flit
);
  localparam NN = MESH_X * MESH_Y, P_L = 0, P_N = 1, P_E = 2, P_S = 3, P_W = 4;
  localparam FIRST = X == 0 && Y == 0, LAST = X == MESH_X-1 && Y == MESH_Y-1;
  // Ports that exist; edge ports have none, except the two EXT links.
  localparam [4:0] HAS = {X > 0 || FIRST, Y < MESH_Y-1, X < MESH_X-1 || LAST, Y > 0, 1'b1};
  // Ports whose sender already holds the flit in a register (node, link rx):
  // no FIFO, in_ready is the pop. Pop only depends on registered downstream
  // ready, so there is no combinational loop.
  localparam [4:0] BYP = {FIRST, 1'b0, LAST, 1'b0, 1'b1};

  wire [4:0]    buf_valid, buf_pop;
  wire [FW-1:0] buf_flit [0:4];
  wire [2:0]    sel [0:4];
  wire [4:0]    grant [0:4];   // grant[o][i]: output o takes input i

  wire [2:0] dir_tab [0:(1<<ADDR_W)-1];   // dest -> output port, all constants
  genvar i, o, d;
  generate
    for (d = 0; d < (1<<ADDR_W); d = d + 1) begin : g_tab
      localparam TX = d < NN ? d % MESH_X : d == NN ? 0 : MESH_X - 1;
      localparam TY = d < NN ? d / MESH_X : d == NN ? 0 : MESH_Y - 1;
      localparam [2:0] DIR = TX > X ? P_E : TX < X ? P_W : TY > Y ? P_S : TY < Y ? P_N :
                             d == NN ? P_W : d > NN ? P_E : P_L;
      assign dir_tab[d] = DIR;
    end

    for (i = 0; i < 5; i = i + 1) begin : g_in
      if (HAS[i] && BYP[i]) begin : g_byp
        assign buf_valid[i] = in_valid[i];
        assign buf_flit[i]  = in_flit[i*FW +: FW];
        assign in_ready[i]  = buf_pop[i];
      end else if (HAS[i]) begin : g_buf
        noc_fifo #(.W(FW), .DEPTH(FIFO_DEPTH)) u_fifo (
          .clk(clk), .rst_n(rst_n),
          .in_valid(in_valid[i]), .in_ready(in_ready[i]), .in_data(in_flit[i*FW +: FW]),
          .out_valid(buf_valid[i]), .out_ready(buf_pop[i]), .out_data(buf_flit[i]));
      end else begin : g_nobuf
        assign in_ready[i] = 1'b1, buf_valid[i] = 1'b0, buf_flit[i] = 0;
      end
      assign sel[i]     = dir_tab[buf_flit[i][FW-1 -: ADDR_W]];
      assign buf_pop[i] = grant[0][i] | grant[1][i] | grant[2][i] | grant[3][i] | grant[4][i];
    end

    // Per output: mask-based round robin (prefer inputs above the last
    // winner, else the lowest) and an AND-OR flit mux on the one-hot grant.
    for (o = 0; o < 5; o = o + 1) begin : g_out
      reg  [4:0]    mask;
      wire [4:0]    req;
      wire [4:0]    pick = |(req & mask) ? req & mask : req;
      wire [4:0]    g    = pick & (~pick + 5'd1);   // lowest set bit
      wire [FW-1:0] mux [0:5];
      assign mux[0] = 0;
      for (i = 0; i < 5; i = i + 1) begin : g_req
        // XY never U-turns, and never turns from N/S onto E/W except to
        // leave through an EXT link: those paths are removed.
        localparam LEGAL = !(i == o && i != P_L) &&
          !((i == P_N || i == P_S) && (o == P_E || o == P_W) &&
            !((o == P_W && FIRST) || (o == P_E && LAST)));
        assign req[i]   = LEGAL && buf_valid[i] && sel[i] == o;
        assign mux[i+1] = mux[i] | ({FW{g[i]}} & buf_flit[i]);
      end
      assign grant[o]             = g & {5{out_ready[o]}};
      assign out_valid[o]         = |req;
      assign out_flit[o*FW +: FW] = mux[5];
      always @(posedge clk)
        if (!rst_n) mask <= 0;
        else if (|req && out_ready[o]) mask <= ~((g << 1) - 5'd1);
    end
  endgenerate
endmodule
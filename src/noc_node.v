// Endpoint on a router's local port. op: 0 SET_ADDR, 1 WRITE, 2 READ, 3 ECHO.
// READ and ECHO reply to the source. SPAD_DEPTH=0 gives an echo-only node.
// Holds one reply and takes nothing new until it is sent.

`default_nettype none
/* verilator lint_off WIDTHTRUNC */
/* verilator lint_off UNUSEDSIGNAL */

module noc_node #(parameter ADDR_W = 3, ME = 0, SPAD_DEPTH = 0, FW = 2*ADDR_W + 10) (
  input  wire          clk, rst_n,
  input  wire          in_valid,
  output wire          in_ready,
  input  wire [FW-1:0] in_flit,
  output reg           out_valid,
  input  wire          out_ready,
  output reg  [FW-1:0] out_flit
);
  localparam AW = SPAD_DEPTH > 1 ? $clog2(SPAD_DEPTH) : 1;
  localparam [ADDR_W-1:0] ME_A = ME;
  wire [ADDR_W-1:0] src  = in_flit[FW-ADDR_W-1 -: ADDR_W];
  wire [1:0]        op   = in_flit[9:8];
  wire [7:0]        data = in_flit[7:0];
  wire take = in_valid & in_ready;
  wire [7:0] rd_data;
  assign in_ready = ~out_valid;

  generate if (SPAD_DEPTH > 0) begin : g_spad
    localparam [AW-1:0] LAST = SPAD_DEPTH - 1;
    reg [7:0]    mem [0:SPAD_DEPTH-1];
    reg [AW-1:0] ptr;
    assign rd_data = mem[ptr];
    always @(posedge clk) begin
      if (!rst_n) ptr <= 0;
      else if (take)
        case (op)
          2'd0:       ptr <= data < SPAD_DEPTH ? data[AW-1:0] : 0;
          2'd1, 2'd2: ptr <= ptr == LAST ? 0 : ptr + 1'b1;
          default: ;
        endcase
      if (take && op == 2'd1) mem[ptr] <= data;
    end
  end else begin : g_echo
    assign rd_data = 8'h00;
  end endgenerate

  always @(posedge clk) begin
    if (!rst_n) {out_valid, out_flit} <= 0;
    else begin
      if (out_valid && out_ready) out_valid <= 1'b0;
      if (take && op[1]) begin               // READ (2) or ECHO (3)
        out_valid <= 1'b1;
        out_flit  <= {src, ME_A, op, op[0] ? data : rd_data};
      end
    end
  end
endmodule
// On-chip endpoint attached to a router's local port.
//
// ops (flit[9:8]):
//   0 SET_ADDR  ptr <= data
//   1 WRITE     mem[ptr] <= data, ptr++
//   2 READ      reply {dest=src, src=ME, op=READ, data=mem[ptr]}, ptr++
//   3 ECHO      reply {dest=src, src=ME, op=ECHO, data=data}
//
// SPAD_DEPTH = 0 makes an echo-only node (WRITE/SET_ADDR ignored, READ returns 0).
// The node holds at most one reply and does not accept new packets while it
// waits to send it, so ready never depends combinationally on the network.

`default_nettype none
/* verilator lint_off UNUSEDSIGNAL */

module noc_node #(
  parameter ADDR_W     = 3,
  parameter ME         = 0,
  parameter SPAD_DEPTH = 0,
  parameter FW         = 2 * ADDR_W + 10
) (
  input  wire          clk,
  input  wire          rst_n,
  input  wire          in_valid,
  output wire          in_ready,
  input  wire [FW-1:0] in_flit,
  output wire          out_valid,
  input  wire          out_ready,
  output wire [FW-1:0] out_flit
);
  localparam OP_SET = 2'd0, OP_WR = 2'd1, OP_RD = 2'd2, OP_ECHO = 2'd3;
  localparam AW = (SPAD_DEPTH > 1) ? $clog2(SPAD_DEPTH) : 1;
  localparam [ADDR_W-1:0] ME_A = ME;

  wire [ADDR_W-1:0] src  = in_flit[FW-ADDR_W-1 -: ADDR_W];
  wire [1:0]        op   = in_flit[9:8];
  wire [7:0]        data = in_flit[7:0];

  reg          rvalid;
  reg [FW-1:0] rflit;

  assign in_ready  = ~rvalid;
  assign out_valid = rvalid;
  assign out_flit  = rflit;

  wire take = in_valid & in_ready;

  wire [7:0] rd_data;

  generate
    if (SPAD_DEPTH > 0) begin : g_spad
      reg [7:0]    mem [0:SPAD_DEPTH-1];
      reg [AW-1:0] ptr;
      localparam [AW-1:0] PTR_LAST = SPAD_DEPTH - 1;
      wire [AW-1:0] ptr_next = (ptr == PTR_LAST) ? {AW{1'b0}} : ptr + 1'b1;

      assign rd_data = mem[ptr];

      always @(posedge clk) begin
        if (!rst_n)
          ptr <= {AW{1'b0}};
        else if (take) begin
          case (op)
            OP_SET: ptr <= (data < SPAD_DEPTH) ? data[AW-1:0] : {AW{1'b0}};
            OP_WR,
            OP_RD:  ptr <= ptr_next;
            default: ;
          endcase
        end
      end

      always @(posedge clk)
        if (take && op == OP_WR) mem[ptr] <= data;
    end else begin : g_echo
      assign rd_data = 8'h00;
    end
  endgenerate

  always @(posedge clk) begin
    if (!rst_n) begin
      rvalid <= 1'b0;
      rflit  <= {FW{1'b0}};
    end else begin
      if (rvalid && out_ready)
        rvalid <= 1'b0;
      if (take && (op == OP_RD || op == OP_ECHO)) begin
        rvalid <= 1'b1;
        rflit  <= {src, ME_A, op, (op == OP_RD) ? rd_data : data};
      end
    end
  end

endmodule
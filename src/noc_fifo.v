// Small synchronous FIFO used as a router input buffer.
// ready (= not full) and valid (= not empty) come straight from registers,
// so nothing combinational passes between routers.
// DEPTH = 1 gives a single register (half throughput, smallest area).
// DEPTH = 2 gives full throughput.

`default_nettype none

module noc_fifo #(
  parameter W     = 16,
  parameter DEPTH = 1
) (
  input  wire         clk,
  input  wire         rst_n,
  input  wire         in_valid,
  output wire         in_ready,
  input  wire [W-1:0] in_data,
  output wire         out_valid,
  input  wire         out_ready,
  output wire [W-1:0] out_data
);
  localparam PW = (DEPTH > 1) ? $clog2(DEPTH) : 1;
  localparam CW = $clog2(DEPTH + 1);

  reg [W-1:0]  mem [0:DEPTH-1];
  reg [PW-1:0] wp, rp;
  reg [CW-1:0] count;

  wire push = in_valid & in_ready;
  wire pop  = out_valid & out_ready;

  assign in_ready  = (count != DEPTH);
  assign out_valid = (count != 0);
  assign out_data  = mem[rp];

  always @(posedge clk) begin
    if (!rst_n) begin
      wp    <= 0;
      rp    <= 0;
      count <= 0;
    end else begin
      if (push) wp <= (wp == DEPTH - 1) ? 0 : wp + 1'b1;
      if (pop)  rp <= (rp == DEPTH - 1) ? 0 : rp + 1'b1;
      count <= count + push - pop;
    end
  end

  always @(posedge clk)
    if (push) mem[wp] <= in_data;

endmodule

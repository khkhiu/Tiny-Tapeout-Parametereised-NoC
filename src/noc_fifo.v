// Router input buffer. ready/valid come straight from registers.
// DEPTH=1: one register, half rate. DEPTH=2: full rate.

`default_nettype none

module noc_fifo #(parameter W = 16, DEPTH = 1) (
  input  wire         clk, rst_n,
  input  wire         in_valid,
  output wire         in_ready,
  input  wire [W-1:0] in_data,
  output wire         out_valid,
  input  wire         out_ready,
  output wire [W-1:0] out_data
);
  localparam PW = DEPTH > 1 ? $clog2(DEPTH) : 1, CW = $clog2(DEPTH + 1);
  reg [W-1:0]  mem [0:DEPTH-1];
  reg [PW-1:0] wp, rp;
  reg [CW-1:0] count;
  wire push = in_valid & in_ready, pop = out_valid & out_ready;

  assign in_ready  = count != DEPTH;
  assign out_valid = count != 0;
  assign out_data  = mem[rp];

  always @(posedge clk) begin
    if (!rst_n) {wp, rp, count} <= 0;
    else begin
      if (push) wp <= wp == DEPTH - 1 ? 0 : wp + 1'b1;
      if (pop)  rp <= rp == DEPTH - 1 ? 0 : rp + 1'b1;
      count <= count + push - pop;
    end
    if (push) mem[wp] <= in_data;
  end
endmodule
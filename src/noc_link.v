// Off-chip link: a flit goes as NIB nibbles, MSB first, each with a 4-phase
// handshake (data, req up; ack up; req down; ack down). req and ack are
// synchronised with two flops, so the far side can use any clock.

`default_nettype none
/* verilator lint_off WIDTHTRUNC */

module noc_link_rx #(parameter FW = 16) (
  input  wire          clk, rst_n,
  input  wire [3:0]    d_in,
  input  wire          req_in,
  output reg           ack_out,
  output reg           out_valid,
  input  wire          out_ready,
  output wire [FW-1:0] out_flit
);
  localparam NIB = (FW + 3) / 4, CW = NIB > 1 ? $clog2(NIB) : 1;
  localparam [CW-1:0] LAST = NIB - 1;
  reg [1:0]       req_s;
  reg [NIB*4-1:0] sh;
  reg [CW-1:0]    cnt;
  assign out_flit = sh[FW-1:0];

  always @(posedge clk) begin
    if (!rst_n) {req_s, ack_out, cnt, out_valid, sh} <= 0;
    else begin
      req_s <= {req_s[0], req_in};
      if (out_valid && out_ready) out_valid <= 1'b0;
      if (!ack_out && req_s[1] && !out_valid) begin   // next nibble, if room
        sh      <= {sh[NIB*4-5:0], d_in};
        ack_out <= 1'b1;
        cnt     <= cnt == LAST ? 0 : cnt + 1'b1;
        if (cnt == LAST) out_valid <= 1'b1;
      end else if (ack_out && !req_s[1])
        ack_out <= 1'b0;
    end
  end
endmodule

module noc_link_tx #(parameter FW = 16) (
  input  wire          clk, rst_n,
  output wire [3:0]    d_out,
  output reg           req_out,
  input  wire          ack_in,
  input  wire          in_valid,
  output wire          in_ready,
  input  wire [FW-1:0] in_flit
);
  localparam NIB = (FW + 3) / 4, CW = NIB > 1 ? $clog2(NIB) : 1;
  localparam [CW-1:0] LAST = NIB - 1;
  localparam SETUP = 2'd0, REQ = 2'd1, WAIT_HI = 2'd2, WAIT_LO = 2'd3;
  reg [1:0]       ack_s, st;
  reg [NIB*4-1:0] sh;
  reg [CW-1:0]    cnt;
  reg             busy;
  assign in_ready = ~busy;
  assign d_out    = sh[NIB*4-1 -: 4];

  always @(posedge clk) begin
    if (!rst_n) {ack_s, req_out, busy, cnt, st, sh} <= 0;
    else begin
      ack_s <= {ack_s[0], ack_in};
      if (!busy) begin
        if (in_valid) begin sh <= in_flit; busy <= 1'b1; cnt <= 0; st <= SETUP; end
      end else case (st)
        SETUP:   st <= REQ;                     // data out a cycle before req
        REQ:     begin req_out <= 1'b1; st <= WAIT_HI; end
        WAIT_HI: if (ack_s[1])  begin req_out <= 1'b0; st <= WAIT_LO; end
        WAIT_LO: if (!ack_s[1]) begin
                   if (cnt == LAST) busy <= 1'b0;
                   else begin cnt <= cnt + 1'b1; sh <= sh << 4; st <= SETUP; end
                 end
      endcase
    end
  end
endmodule
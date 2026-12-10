// Off-chip link: one flit sent as NIB nibbles, most significant nibble first,
// each nibble with a 4-phase req/ack handshake:
//
//   sender:   put nibble on data, then raise req
//   receiver: sees req high, latches data, raises ack
//   sender:   sees ack high, drops req
//   receiver: sees req low, drops ack
//
// req and ack are each synchronised with two flops, so the two sides can run
// on unrelated clocks, or one side can be bit-banged in software
// (e.g. MicroPython on the devboard's RP2350).
// Both sides start at nibble 0 after reset.

`default_nettype none

module noc_link_rx #(
  parameter FW = 16
) (
  input  wire          clk,
  input  wire          rst_n,
  input  wire [3:0]    d_in,
  input  wire          req_in,
  output reg           ack_out,
  output wire          out_valid,
  input  wire          out_ready,
  output wire [FW-1:0] out_flit
);
  localparam NIB = (FW + 3) / 4;
  localparam CW  = (NIB > 1) ? $clog2(NIB) : 1;
  localparam [CW-1:0] CNT_LAST = NIB - 1;

  reg          req_m, req_s;
  reg [NIB*4-1:0] sh;
  reg [CW-1:0] cnt;
  reg          full;

  assign out_valid = full;
  assign out_flit  = sh[FW-1:0];

  always @(posedge clk) begin
    if (!rst_n) begin
      req_m   <= 1'b0;
      req_s   <= 1'b0;
      ack_out <= 1'b0;
      cnt     <= {CW{1'b0}};
      full    <= 1'b0;
      sh      <= {NIB*4{1'b0}};
    end else begin
      req_m <= req_in;
      req_s <= req_m;

      if (full && out_ready)
        full <= 1'b0;

      if (!ack_out) begin
        // Wait for the next nibble, but only if there is room for it.
        if (req_s && !full) begin
          sh      <= {sh[NIB*4-5:0], d_in};
          ack_out <= 1'b1;
          if (cnt == CNT_LAST) begin
            cnt  <= {CW{1'b0}};
            full <= 1'b1;
          end else begin
            cnt <= cnt + 1'b1;
          end
        end
      end else if (!req_s) begin
        ack_out <= 1'b0;
      end
    end
  end
endmodule


module noc_link_tx #(
  parameter FW = 16
) (
  input  wire          clk,
  input  wire          rst_n,
  output wire [3:0]    d_out,
  output reg           req_out,
  input  wire          ack_in,
  input  wire          in_valid,
  output wire          in_ready,
  input  wire [FW-1:0] in_flit
);
  localparam NIB = (FW + 3) / 4;
  localparam CW  = (NIB > 1) ? $clog2(NIB) : 1;
  localparam [CW-1:0] CNT_LAST = NIB - 1;
  localparam S_SETUP = 2'd0, S_REQ = 2'd1, S_WAIT_HI = 2'd2, S_WAIT_LO = 2'd3;

  reg             ack_m, ack_s;
  reg [NIB*4-1:0] sh;
  reg [CW-1:0]    cnt;
  reg [1:0]       st;
  reg             busy;

  assign in_ready = ~busy;
  assign d_out    = sh[NIB*4-1 -: 4];

  always @(posedge clk) begin
    if (!rst_n) begin
      ack_m   <= 1'b0;
      ack_s   <= 1'b0;
      req_out <= 1'b0;
      busy    <= 1'b0;
      cnt     <= {CW{1'b0}};
      st      <= S_SETUP;
      sh      <= {NIB*4{1'b0}};
    end else begin
      ack_m <= ack_in;
      ack_s <= ack_m;

      if (!busy) begin
        if (in_valid) begin
          sh   <= in_flit;                        // zero-extends into the pad bits
          busy <= 1'b1;
          cnt  <= {CW{1'b0}};
          st   <= S_SETUP;
        end
      end else begin
        case (st)
          S_SETUP:   st <= S_REQ;                 // data has been out for a cycle
          S_REQ:     begin req_out <= 1'b1; st <= S_WAIT_HI; end
          S_WAIT_HI: if (ack_s)  begin req_out <= 1'b0; st <= S_WAIT_LO; end
          S_WAIT_LO: if (!ack_s) begin
                       if (cnt == CNT_LAST) begin
                         busy <= 1'b0;
                       end else begin
                         cnt <= cnt + 1'b1;
                         sh  <= {sh[NIB*4-5:0], 4'b0};
                         st  <= S_SETUP;
                       end
                     end
        endcase
      end
    end
  end
endmodule
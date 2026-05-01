module posit_dec_mul_exact #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10
)(
  input  wire                  sa,
  input  wire signed [SCALE_W-1:0] ea,
  input  wire [FM-1:0]          ma,
  input  wire                  za,
  input  wire                  na,

  input  wire                  sb,
  input  wire signed [SCALE_W-1:0] eb,
  input  wire [FM-1:0]          mb,
  input  wire                  zb,
  input  wire                  nb,

  output reg                   so,
  output reg  signed [SCALE_W-1:0] eo,
  output reg  [FM-1:0]         mo,
  output reg                   zo,
  output reg                   no
);

  reg [2*FM-1:0] prod;
  reg [FM:0] tmp; // (ma*mb)>>17 yields up to 19 bits when FM=18

  always @(*) begin
    zo = za | zb;
    no = na | nb;
    so = sa ^ sb;
    eo = ea + eb;
    mo = 0;

    if (no) begin
      zo = 1'b0;
      mo = 0;
      eo = 0;
      so = 1'b0;
    end else if (zo) begin
      mo = 0;
      eo = 0;
      so = 1'b0;
    end else begin
      prod = ma * mb;

      // tmp = (ma*mb) >> (FM-1)  => >>17
      tmp = prod >> (FM-1);

      // normalize to keep hidden-1 at bit FM-1 (bit17). if tmp[FM] is 1 => shift right 1 and scale++
      if (tmp[FM]) begin
        mo = tmp[FM:1]; // 18 bits
        eo = eo + 1;
      end else begin
        mo = tmp[FM-1:0];
      end
    end
  end
endmodule

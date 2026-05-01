module posit16_es1_decode_noloop #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10
)(
  input  wire [15:0] p,
  output reg          sign,
  output reg  signed [SCALE_W-1:0] scale,
  output reg  [FM-1:0] mant_mag,
  output reg          is_zero,
  output reg          is_nar
);

  reg [15:0] mag;
  reg        regime_bit;
  integer    run_len;
  integer    term_pos;
  integer    idx;
  reg        exp_bit;

  integer    frac_len;
  reg [15:0] frac_raw;
  reg [15:0] frac_mask;
  reg [15:0] frac_left;

  always @(*) begin
    is_zero  = (p == 16'b0);
    is_nar   = (p == 16'b1000_0000_0000_0000);
    sign     = p[15];

    scale    = 0;
    mant_mag = 0;

    if (!is_zero && !is_nar) begin
      mag = sign ? (~p + 16'b1) : p;

      regime_bit = mag[14];

      // no loops: find termination position and run_len
      if (mag[13] != regime_bit) begin run_len = 1;  term_pos = 13; end
      else if (mag[12] != regime_bit) begin run_len = 2;  term_pos = 12; end
      else if (mag[11] != regime_bit) begin run_len = 3;  term_pos = 11; end
      else if (mag[10] != regime_bit) begin run_len = 4;  term_pos = 10; end
      else if (mag[9]  != regime_bit) begin run_len = 5;  term_pos = 9;  end
      else if (mag[8]  != regime_bit) begin run_len = 6;  term_pos = 8;  end
      else if (mag[7]  != regime_bit) begin run_len = 7;  term_pos = 7;  end
      else if (mag[6]  != regime_bit) begin run_len = 8;  term_pos = 6;  end
      else if (mag[5]  != regime_bit) begin run_len = 9;  term_pos = 5;  end
      else if (mag[4]  != regime_bit) begin run_len = 10; term_pos = 4;  end
      else if (mag[3]  != regime_bit) begin run_len = 11; term_pos = 3;  end
      else if (mag[2]  != regime_bit) begin run_len = 12; term_pos = 2;  end
      else if (mag[1]  != regime_bit) begin run_len = 13; term_pos = 1;  end
      else if (mag[0]  != regime_bit) begin run_len = 14; term_pos = 0;  end
      else begin run_len = 15; term_pos = -1; end

      if (term_pos == -1) idx = -1;
      else                idx = term_pos - 1;

      // k (ES=1 => *2)
      if (regime_bit) scale = (run_len - 1) * 2;
      else            scale = -run_len * 2;

      // exponent bit
      exp_bit = 1'b0;
      if (idx >= 0) begin
        exp_bit = mag[idx];
        idx = idx - 1;
      end
      scale = scale + exp_bit;

      // fraction
      if (idx < 0) frac_len = 0;
      else         frac_len = idx + 1;

      if (frac_len <= 0)        frac_mask = 16'h0000;
      else if (frac_len >= 16)  frac_mask = 16'hFFFF;
      else                      frac_mask = (16'h0001 << frac_len) - 16'h0001;

      frac_raw = mag & frac_mask;

      if (frac_len == 0)        frac_left = 16'h0000;
      else if (frac_len >= 16)  frac_left = frac_raw;
      else                      frac_left = frac_raw << (16 - frac_len);

      // mantissa = {1, frac_left[15:0], 0} when FM=18
      mant_mag = {1'b1, frac_left, 1'b0};
    end
  end

endmodule 
/*
module posit16_es1_decode_noloop #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10
)(
  input  wire [15:0] p,
  output reg          sign,
  output reg  signed [SCALE_W-1:0] scale,
  output reg  [FM-1:0] mant_mag,
  output reg          is_zero,
  output reg          is_nar
);

  reg [15:0] mag;
  reg        regime_bit;
  integer    term_pos;
  integer    idx;
  reg        exp_bit;
  reg signed [SCALE_W-1:0] base_scale;

  always @(*) begin
    is_zero  = (p == 16'b0);
    is_nar   = (p == 16'b1000_0000_0000_0000);
    sign     = p[15];

    scale    = {SCALE_W{1'b0}};
    mant_mag = {1'b1, {(FM-2){1'b0}}, 1'b0};

    if (!is_zero && !is_nar) begin
      mag = sign ? (~p + 16'b1) : p;
      regime_bit = mag[14];

      // --------------------------------------------------------
      // Regime termination detection + direct base scale mapping
      // ES = 1, so scale = 2*k + exp
      // --------------------------------------------------------
      if (regime_bit) begin
        casex (mag[13:0])
          14'b0?: begin term_pos = 13; base_scale =  0;  end
          14'b10?: begin term_pos = 12; base_scale =  2;  end
          14'b110?: begin term_pos = 11; base_scale =  4;  end
          14'b1110?: begin term_pos = 10; base_scale =  6;  end
          14'b11110?: begin term_pos =  9; base_scale =  8;  end
          14'b111110?: begin term_pos =  8; base_scale = 10;  end
          14'b1111110?: begin term_pos =  7; base_scale = 12;  end
          14'b11111110?: begin term_pos =  6; base_scale = 14;  end
          14'b111111110?: begin term_pos =  5; base_scale = 16;  end
          14'b1111111110?: begin term_pos =  4; base_scale = 18;  end
          14'b11111111110?: begin term_pos =  3; base_scale = 20;  end
          14'b111111111110?: begin term_pos =  2; base_scale = 22;  end
          14'b1111111111110?: begin term_pos =  1; base_scale = 24;  end
          14'b11111111111110: begin term_pos =  0; base_scale = 26;  end
          default:            begin term_pos = -1; base_scale = 28;  end
        endcase
      end
      else begin
        casex (mag[13:0])
          14'b1?: begin term_pos = 13; base_scale =  -2; end
          14'b01?: begin term_pos = 12; base_scale =  -4; end
          14'b001?: begin term_pos = 11; base_scale =  -6; end
          14'b0001?: begin term_pos = 10; base_scale =  -8; end
          14'b00001?: begin term_pos =  9; base_scale = -10; end
          14'b000001?: begin term_pos =  8; base_scale = -12; end
          14'b0000001?: begin term_pos =  7; base_scale = -14; end
          14'b00000001?: begin term_pos =  6; base_scale = -16; end
          14'b000000001?: begin term_pos =  5; base_scale = -18; end
          14'b0000000001?: begin term_pos =  4; base_scale = -20; end
          14'b00000000001?: begin term_pos =  3; base_scale = -22; end
          14'b000000000001?: begin term_pos =  2; base_scale = -24; end
          14'b0000000000001?: begin term_pos =  1; base_scale = -26; end
          14'b00000000000001: begin term_pos =  0; base_scale = -28; end
          default:            begin term_pos = -1; base_scale = -30; end
        endcase
      end

      // --------------------------------------------------------
      // Exponent bit
      // --------------------------------------------------------
      exp_bit = 1'b0;
      if (term_pos >= 1) begin
        exp_bit = mag[term_pos-1];
        idx     = term_pos - 2;
      end
      else begin
        idx = -1;
      end

      scale = base_scale + {{(SCALE_W-1){1'b0}}, exp_bit};

      // --------------------------------------------------------
      // Mantissa packing (optimized: avoid dynamic mask/shift)
      // mant_mag = {1, frac_left[15:0], 0} for FM=18
      // --------------------------------------------------------
      case (idx)
        -1: mant_mag = {1'b1, 16'b0, 1'b0};
         0: mant_mag = {1'b1, mag[0],            15'b0, 1'b0};
         1: mant_mag = {1'b1, mag[1:0],          14'b0, 1'b0};
         2: mant_mag = {1'b1, mag[2:0],          13'b0, 1'b0};
         3: mant_mag = {1'b1, mag[3:0],          12'b0, 1'b0};
         4: mant_mag = {1'b1, mag[4:0],          11'b0, 1'b0};
         5: mant_mag = {1'b1, mag[5:0],          10'b0, 1'b0};
         6: mant_mag = {1'b1, mag[6:0],           9'b0, 1'b0};
         7: mant_mag = {1'b1, mag[7:0],           8'b0, 1'b0};
         8: mant_mag = {1'b1, mag[8:0],           7'b0, 1'b0};
         9: mant_mag = {1'b1, mag[9:0],           6'b0, 1'b0};
        10: mant_mag = {1'b1, mag[10:0],          5'b0, 1'b0};
        11: mant_mag = {1'b1, mag[11:0],          4'b0, 1'b0};
        12: mant_mag = {1'b1, mag[12:0],          3'b0, 1'b0};
        default: mant_mag = {1'b1, 16'b0, 1'b0};
      endcase
    end
  end

endmodule
*/
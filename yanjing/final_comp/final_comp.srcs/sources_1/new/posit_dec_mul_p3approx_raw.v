module posit_dec_mul_p3approx_raw #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10,
  parameter integer G        = 4,
  parameter integer K_MAX    = 8
)(
  input  wire                      clk,
  input  wire                      rst_n,

  // raw input from pre-add result of operand A
  input  wire                      s1_valid,
  input  wire                      s1_sign,
  input  wire signed [SCALE_W-1:0] s1_e_base,
  input  wire [FM+G:0]             s1_raw_mag,

  // raw input from pre-add result of operand B
  input  wire                      s2_valid,
  input  wire                      s2_sign,
  input  wire signed [SCALE_W-1:0] s2_e_base,
  input  wire [FM+G:0]             s2_raw_mag,

  // normalized decode-domain output
  output reg                       so,
  output reg  signed [SCALE_W-1:0] eo,
  output reg  [FM-1:0]             mo,
  output reg                       zo,
  output reg                       no
);

  localparam integer RAW_W = FM + G + 1;
  localparam integer OUT_W = RAW_W + K_MAX + 2;
  localparam integer REF_W = FM - 1 + G;   // binary-point reference in raw domain

  // ------------------------------------------------------------
  // clog2
  // ------------------------------------------------------------
  function integer clog2;
    input integer value;
    integer i;
    begin
      value = value - 1;
      for (i = 0; value > 0; i = i + 1)
        value = value >> 1;
      clog2 = (i < 1) ? 1 : i;
    end
  endfunction

  // ------------------------------------------------------------
  // LOD on raw magnitude
  // ------------------------------------------------------------
  function integer lod_raw;
    input [RAW_W-1:0] x;
    integer i;
    begin
      lod_raw = -1;
      for (i = RAW_W-1; i >= 0; i = i - 1) begin
        if ((lod_raw == -1) && x[i])
          lod_raw = i;
      end
    end
  endfunction

  // ------------------------------------------------------------
  // LOD on output datapath
  // ------------------------------------------------------------
  function integer lod_out;
    input [OUT_W-1:0] x;
    integer i;
    begin
      lod_out = -1;
      for (i = OUT_W-1; i >= 0; i = i - 1) begin
        if ((lod_out == -1) && x[i])
          lod_out = i;
      end
    end
  endfunction

  // ============================================================
  // Stage 1: latch raw inputs and compute effective k1
  // ============================================================
  reg                       v_r1;
  reg                       so_r1;
  reg signed [SCALE_W-1:0]  ebase_r1;
  reg [RAW_W-1:0]           s1mag_r1;
  reg [RAW_W-1:0]           s2mag_r1;
  integer                   k1_r1;

  integer k1_tmp;
  integer k1_eff_tmp;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v_r1     <= 1'b0;
      so_r1    <= 1'b0;
      ebase_r1 <= {SCALE_W{1'b0}};
      s1mag_r1 <= {RAW_W{1'b0}};
      s2mag_r1 <= {RAW_W{1'b0}};
      k1_r1    <= 0;
    end else begin
      v_r1     <= s1_valid & s2_valid &
                  (s1_raw_mag != {RAW_W{1'b0}}) &
                  (s2_raw_mag != {RAW_W{1'b0}});
      so_r1    <= s1_sign ^ s2_sign;
      ebase_r1 <= s1_e_base + s2_e_base;
      s1mag_r1 <= s1_raw_mag;
      s2mag_r1 <= s2_raw_mag;

      k1_tmp     = lod_raw(s2_raw_mag);
      k1_eff_tmp = k1_tmp - REF_W;

      if (k1_tmp < 0)
        k1_r1 <= 0;
      else if (k1_eff_tmp > K_MAX)
        k1_r1 <= K_MAX;
      else if (k1_eff_tmp < -K_MAX)
        k1_r1 <= -K_MAX;
      else
        k1_r1 <= k1_eff_tmp;
    end
  end

  // ============================================================
  // Stage 2: dominant shift
  // t1 = s1 shifted by effective k1
  // ============================================================
  wire [OUT_W-1:0] s1ext_r1;
  assign s1ext_r1 = {{(OUT_W-RAW_W){1'b0}}, s1mag_r1};

  reg [OUT_W-1:0] t1_c;

  always @(*) begin
    if (k1_r1 >= 0)
      t1_c = s1ext_r1 << k1_r1;
    else
      t1_c = s1ext_r1 >> (-k1_r1);
  end

  reg                      v_r2;
  reg                      so_r2;
  reg signed [SCALE_W-1:0] ebase_r2;
  reg [OUT_W-1:0]          t1_r2;
  integer                  k1_r2;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v_r2     <= 1'b0;
      so_r2    <= 1'b0;
      ebase_r2 <= {SCALE_W{1'b0}};
      t1_r2    <= {OUT_W{1'b0}};
      k1_r2    <= 0;
    end else begin
      v_r2     <= v_r1;
      so_r2    <= so_r1;
      ebase_r2 <= ebase_r1;
      t1_r2    <= t1_c;
      k1_r2    <= k1_r1;
    end
  end

  // ============================================================
  // Stage 3: fixed-window secondary term
  // k0 = k1 - 1  => t0 = t1 >> 1
  // P3 ¡Ö t1 + t0
  // ============================================================
  wire [OUT_W-1:0] t0_c;
  wire [OUT_W-1:0] sum_c;

  assign t0_c  = t1_r2 >> 1;
  assign sum_c = t1_r2 + t0_c;

  reg                      v_r3;
  reg                      so_r3;
  reg signed [SCALE_W-1:0] ebase_r3;
  reg [OUT_W-1:0]          sum_r3;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v_r3     <= 1'b0;
      so_r3    <= 1'b0;
      ebase_r3 <= {SCALE_W{1'b0}};
      sum_r3   <= {OUT_W{1'b0}};
    end else begin
      v_r3     <= v_r2;
      so_r3    <= so_r2;
      ebase_r3 <= ebase_r2;
      sum_r3   <= sum_c;
    end
  end

  // ============================================================
  // Stage 4: normalize to decode-domain output
  //
  // raw input value:
  //   s_raw * 2^(e_base - REF_W)
  //
  // product value:
  //   sum_r3 * 2^(ebase_r3 - 2*REF_W)
  //
  // decode-domain output value:
  //   mo * 2^(eo - (FM-1))
  //
  // so:
  //   eo = ebase_r3 + shift_c - 2*REF_W + (FM-1)
  //      = ebase_r3 + shift_c - (FM-1) - 2*G
  // ============================================================
  integer msb_c;
  integer shift_c;
  integer eo_tmp;

  reg                      so_c;
  reg signed [SCALE_W-1:0] eo_c;
  reg [FM-1:0]             mo_c;
  reg                      zo_c;
  reg                      no_c;
  reg [OUT_W-1:0]          norm_c;

  always @(*) begin
    so_c    = 1'b0;
    eo_c    = {SCALE_W{1'b0}};
    mo_c    = {FM{1'b0}};
    zo_c    = 1'b1;
    no_c    = 1'b0;
    norm_c  = {OUT_W{1'b0}};
    msb_c   = -1;
    shift_c = 0;
    eo_tmp  = 0;

    if (!v_r3 || (sum_r3 == {OUT_W{1'b0}})) begin
      so_c = 1'b0;
      eo_c = {SCALE_W{1'b0}};
      mo_c = {FM{1'b0}};
      zo_c = 1'b1;
      no_c = 1'b0;
    end else begin
      so_c = so_r3;
      zo_c = 1'b0;
      no_c = 1'b0;

      msb_c   = lod_out(sum_r3);
      shift_c = msb_c - (FM - 1);

      if (shift_c > 0)
        norm_c = sum_r3 >> shift_c;
      else if (shift_c < 0)
        norm_c = sum_r3 << (-shift_c);
      else
        norm_c = sum_r3;

      mo_c = norm_c[FM-1:0];

      eo_tmp = ebase_r3 + shift_c  - (G);
      eo_c   = eo_tmp[SCALE_W-1:0];
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      so <= 1'b0;
      eo <= {SCALE_W{1'b0}};
      mo <= {FM{1'b0}};
      zo <= 1'b1;
      no <= 1'b0;
    end else begin
      so <= so_c;
      eo <= eo_c;
      mo <= mo_c;
      zo <= zo_c;
      no <= no_c;
    end
  end

endmodule
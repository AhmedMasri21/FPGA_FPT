module posit_dec_addsub_pipe2 #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        sa,
  input  wire signed [SCALE_W-1:0]   ea,
  input  wire [FM-1:0]               ma,
  input  wire                        za,
  input  wire                        na,

  input  wire                        sb,
  input  wire signed [SCALE_W-1:0]   eb,
  input  wire [FM-1:0]               mb,
  input  wire                        zb,
  input  wire                        nb,

  input  wire                        op_sub, // 0:add, 1:a-b

  output reg                         so,
  output reg  signed [SCALE_W-1:0]   eo,
  output reg  [FM-1:0]               mo,
  output reg                         zo,
  output reg                         no,

  // ------------------------------------------------------------
  // extra raw outputs for P3 approximate path
  // ------------------------------------------------------------
  output reg                         raw_valid,
  output reg                         raw_sign,
  output reg  signed [SCALE_W-1:0]   raw_e_base,
  output reg  [FM+4:0]               raw_mag
);

  localparam integer G = 4;
  localparam integer W = FM + G;   // 22 when FM=18

  // ============================================================
  // stage-1 combinational
  // ============================================================
  reg                        no_c1, zo_c1, so_c1;
  reg signed [SCALE_W-1:0]   eo_c1;
  reg [FM-1:0]               mo_c1;

  reg                        bypass_c1;     // stage1 already final result
  reg                        sum_valid_c1;  // stage2 needs normalize

  reg signed [SCALE_W-1:0]   e_big_c1, e_sml_c1;
  reg [FM-1:0]               m_big_c1, m_sml_c1;
  reg                        s_big_c1, s_sml_c1;
  reg signed [SCALE_W-1:0]   diff_c1;
  reg [W-1:0]                big_ext_c1, sml_ext_c1, sml_shift_c1;
  reg signed [W:0]           a_sig_c1, b_sig_c1, sum_sig_c1;
  reg signed [SCALE_W-1:0]   e_base_c1;

  // ============================================================
  // stage-1 registers
  // ============================================================
  reg                        no_r1, zo_r1, so_r1;
  reg signed [SCALE_W-1:0]   eo_r1;
  reg [FM-1:0]               mo_r1;

  reg                        bypass_r1;
  reg                        sum_valid_r1;
  reg signed [W:0]           sum_sig_r1;
  reg signed [SCALE_W-1:0]   e_base_r1;

  integer msb;
  integer shl;

  reg                        sum_sign;
  reg [W:0]                  sum_abs;
  reg [W:0]                  mag;
  reg [W-1:0]                mag_w;

  // LOD for W=22
  function integer lod22;
    input [21:0] x;
    begin
      if      (x[21]) lod22 = 21;
      else if (x[20]) lod22 = 20;
      else if (x[19]) lod22 = 19;
      else if (x[18]) lod22 = 18;
      else if (x[17]) lod22 = 17;
      else if (x[16]) lod22 = 16;
      else if (x[15]) lod22 = 15;
      else if (x[14]) lod22 = 14;
      else if (x[13]) lod22 = 13;
      else if (x[12]) lod22 = 12;
      else if (x[11]) lod22 = 11;
      else if (x[10]) lod22 = 10;
      else if (x[9])  lod22 = 9;
      else if (x[8])  lod22 = 8;
      else if (x[7])  lod22 = 7;
      else if (x[6])  lod22 = 6;
      else if (x[5])  lod22 = 5;
      else if (x[4])  lod22 = 4;
      else if (x[3])  lod22 = 3;
      else if (x[2])  lod22 = 2;
      else if (x[1])  lod22 = 1;
      else if (x[0])  lod22 = 0;
      else            lod22 = -1;
    end
  endfunction

  // ============================================================
  // stage-1: compare / align / signed add
  // ============================================================
  always @(*) begin
    // defaults
    no_c1        = 1'b0;
    zo_c1        = 1'b0;
    so_c1        = 1'b0;
    eo_c1        = {SCALE_W{1'b0}};
    mo_c1        = {FM{1'b0}};
    bypass_c1    = 1'b0;
    sum_valid_c1 = 1'b0;
    sum_sig_c1   = {(W+1){1'b0}};
    e_base_c1    = {SCALE_W{1'b0}};

    e_big_c1     = {SCALE_W{1'b0}};
    e_sml_c1     = {SCALE_W{1'b0}};
    m_big_c1     = {FM{1'b0}};
    m_sml_c1     = {FM{1'b0}};
    s_big_c1     = 1'b0;
    s_sml_c1     = 1'b0;
    diff_c1      = {SCALE_W{1'b0}};
    big_ext_c1   = {W{1'b0}};
    sml_ext_c1   = {W{1'b0}};
    sml_shift_c1 = {W{1'b0}};
    a_sig_c1     = {(W+1){1'b0}};
    b_sig_c1     = {(W+1){1'b0}};

    no_c1 = na | nb;

    if (no_c1) begin
      bypass_c1 = 1'b1;
      zo_c1     = 1'b0;
      so_c1     = 1'b0;
      eo_c1     = 0;
      mo_c1     = 0;
    end
    else if (za && zb) begin
      bypass_c1 = 1'b1;
      zo_c1     = 1'b1;
      so_c1     = 1'b0;
      eo_c1     = 0;
      mo_c1     = 0;
    end
    else if (za) begin
      bypass_c1 = 1'b1;
      zo_c1     = zb;
      so_c1     = sb ^ op_sub;
      eo_c1     = eb;
      mo_c1     = mb;
    end
    else if (zb) begin
      bypass_c1 = 1'b1;
      zo_c1     = za;
      so_c1     = sa;
      eo_c1     = ea;
      mo_c1     = ma;
    end
    else begin
      // pick bigger exponent operand
      if (ea >= eb) begin
        e_big_c1 = ea;   m_big_c1 = ma;   s_big_c1 = sa;
        e_sml_c1 = eb;   m_sml_c1 = mb;   s_sml_c1 = sb ^ op_sub;
      end else begin
        e_big_c1 = eb;   m_big_c1 = mb;   s_big_c1 = sb ^ op_sub;
        e_sml_c1 = ea;   m_sml_c1 = ma;   s_sml_c1 = sa;
      end

      diff_c1    = e_big_c1 - e_sml_c1;
      big_ext_c1 = {m_big_c1, {G{1'b0}}};
      sml_ext_c1 = {m_sml_c1, {G{1'b0}}};

      if (diff_c1 <= 0) begin
        sml_shift_c1 = sml_ext_c1;
      end else if (diff_c1 >= (W-1)) begin
        sml_shift_c1 = {W{1'b0}};
      end else begin
        sml_shift_c1 = (sml_ext_c1 >> diff_c1);
      end

      a_sig_c1   = s_big_c1 ? -$signed({1'b0, big_ext_c1}) :  $signed({1'b0, big_ext_c1});
      b_sig_c1   = s_sml_c1 ? -$signed({1'b0, sml_shift_c1}) : $signed({1'b0, sml_shift_c1});
      sum_sig_c1 = a_sig_c1 + b_sig_c1;
      e_base_c1  = e_big_c1;

      sum_valid_c1 = 1'b1;
    end
  end

  // ============================================================
  // stage-1 registers
  // ============================================================
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      no_r1        <= 1'b0;
      zo_r1        <= 1'b1;
      so_r1        <= 1'b0;
      eo_r1        <= 0;
      mo_r1        <= 0;
      bypass_r1    <= 1'b0;
      sum_valid_r1 <= 1'b0;
      sum_sig_r1   <= 0;
      e_base_r1    <= 0;
    end else begin
      no_r1        <= no_c1;
      zo_r1        <= zo_c1;
      so_r1        <= so_c1;
      eo_r1        <= eo_c1;
      mo_r1        <= mo_c1;
      bypass_r1    <= bypass_c1;
      sum_valid_r1 <= sum_valid_c1;
      sum_sig_r1   <= sum_sig_c1;
      e_base_r1    <= e_base_c1;
    end
  end

  // ============================================================
  // stage-2: abs / normalize / output reg
  // ============================================================
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      no         <= 1'b0;
      zo         <= 1'b1;
      so         <= 1'b0;
      eo         <= 0;
      mo         <= 0;

      raw_valid  <= 1'b0;
      raw_sign   <= 1'b0;
      raw_e_base <= 0;
      raw_mag    <= 0;
    end else begin
      if (bypass_r1) begin
        no <= no_r1;
        zo <= zo_r1;
        so <= so_r1;
        eo <= eo_r1;
        mo <= mo_r1;

        raw_valid  <= 1'b0;
        raw_sign   <= 1'b0;
        raw_e_base <= 0;
        raw_mag    <= 0;
      end
      else if (sum_valid_r1) begin
        if (sum_sig_r1 == {(W+1){1'b0}}) begin
          no <= 1'b0;
          zo <= 1'b1;
          so <= 1'b0;
          eo <= 0;
          mo <= 0;

          raw_valid  <= 1'b0;
          raw_sign   <= 1'b0;
          raw_e_base <= 0;
          raw_mag    <= 0;
        end else begin
          sum_sign = sum_sig_r1[W];
          sum_abs  = sum_sign ? (-sum_sig_r1) : sum_sig_r1;

          // -------- raw outputs for approximate P3 path --------
          raw_valid  <= 1'b1;
          raw_sign   <= sum_sign;
          raw_e_base <= e_base_r1;
          raw_mag    <= sum_abs;

          // -------- normal normalized outputs --------
          mag = sum_abs;
          no  <= 1'b0;
          zo  <= 1'b0;
          so  <= sum_sign;
          eo  <= e_base_r1;

          if (mag[W]) begin
            mag = mag >> 1;
            eo  <= e_base_r1 + 1'b1;
          end else begin
            mag_w = mag[W-1:0];
            msb   = lod22(mag_w);
            shl   = (W-1) - msb;
            if (shl > 0) begin
              mag = mag << shl;
              eo  <= e_base_r1 - shl;
            end
          end

          mo <= mag[W-1 : W-FM];
        end
      end
      else begin
        no <= 1'b0;
        zo <= 1'b1;
        so <= 1'b0;
        eo <= 0;
        mo <= 0;

        raw_valid  <= 1'b0;
        raw_sign   <= 1'b0;
        raw_e_base <= 0;
        raw_mag    <= 0;
      end
    end
  end

endmodule
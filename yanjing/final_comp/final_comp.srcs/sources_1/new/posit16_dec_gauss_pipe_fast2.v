`timescale 1ns / 1ps

module posit16_dec_gauss_pipe_fast2 #(
  parameter integer N        = 16,
  parameter integer ES       = 1,
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10,
  parameter integer K_MAX    = 8,
  parameter integer TRUNC_W  = 18
)(
  input  wire              clk,
  input  wire              rst_n,

  input  wire [N-1:0]      ar,
  input  wire [N-1:0]      ai,
  input  wire [N-1:0]      br,
  input  wire [N-1:0]      bi,

  output wire [N-1:0]      yr,
  output wire [N-1:0]      yi
);

  // ============================================================
  // S0: input registers
  // ============================================================
  reg [N-1:0] ar_r0, ai_r0, br_r0, bi_r0;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ar_r0 <= 0;
      ai_r0 <= 0;
      br_r0 <= 0;
      bi_r0 <= 0;
    end else begin
      ar_r0 <= ar;
      ai_r0 <= ai;
      br_r0 <= br;
      bi_r0 <= bi;
    end
  end

  // ============================================================
  // S1: decode + registers
  // ============================================================
  wire sar_c1, sai_c1, sbr_c1, sbi_c1;
  wire zar_c1, zai_c1, zbr_c1, zbi_c1;
  wire nar_c1, nai_c1, nbr_c1, nbi_c1;
  wire signed [SCALE_W-1:0] ear_c1, eai_c1, ebr_c1, ebi_c1;
  wire [FM-1:0]             mar_c1, mai_c1, mbr_c1, mbi_c1;

  posit16_es1_decode_noloop #(.FM(FM), .SCALE_W(SCALE_W)) u_d_ar (
    .p(ar_r0), .sign(sar_c1), .scale(ear_c1), .mant_mag(mar_c1), .is_zero(zar_c1), .is_nar(nar_c1)
  );

  posit16_es1_decode_noloop #(.FM(FM), .SCALE_W(SCALE_W)) u_d_ai (
    .p(ai_r0), .sign(sai_c1), .scale(eai_c1), .mant_mag(mai_c1), .is_zero(zai_c1), .is_nar(nai_c1)
  );

  posit16_es1_decode_noloop #(.FM(FM), .SCALE_W(SCALE_W)) u_d_br (
    .p(br_r0), .sign(sbr_c1), .scale(ebr_c1), .mant_mag(mbr_c1), .is_zero(zbr_c1), .is_nar(nbr_c1)
  );

  posit16_es1_decode_noloop #(.FM(FM), .SCALE_W(SCALE_W)) u_d_bi (
    .p(bi_r0), .sign(sbi_c1), .scale(ebi_c1), .mant_mag(mbi_c1), .is_zero(zbi_c1), .is_nar(nbi_c1)
  );

  reg sar_r1, sai_r1, sbr_r1, sbi_r1;
  reg zar_r1, zai_r1, zbr_r1, zbi_r1;
  reg nar_r1, nai_r1, nbr_r1, nbi_r1;
  reg signed [SCALE_W-1:0] ear_r1, eai_r1, ebr_r1, ebi_r1;
  reg [FM-1:0]             mar_r1, mai_r1, mbr_r1, mbi_r1;
  reg out_nar_any_r1;

  wire out_nar_any_c1 = nar_c1 | nai_c1 | nbr_c1 | nbi_c1;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sar_r1 <= 1'b0; sai_r1 <= 1'b0; sbr_r1 <= 1'b0; sbi_r1 <= 1'b0;
      zar_r1 <= 1'b1; zai_r1 <= 1'b1; zbr_r1 <= 1'b1; zbi_r1 <= 1'b1;
      nar_r1 <= 1'b0; nai_r1 <= 1'b0; nbr_r1 <= 1'b0; nbi_r1 <= 1'b0;
      ear_r1 <= 0; eai_r1 <= 0; ebr_r1 <= 0; ebi_r1 <= 0;
      mar_r1 <= 0; mai_r1 <= 0; mbr_r1 <= 0; mbi_r1 <= 0;
      out_nar_any_r1 <= 1'b0;
    end else begin
      sar_r1 <= sar_c1; sai_r1 <= sai_c1; sbr_r1 <= sbr_c1; sbi_r1 <= sbi_c1;
      zar_r1 <= zar_c1; zai_r1 <= zai_c1; zbr_r1 <= zbr_c1; zbi_r1 <= zbi_c1;
      nar_r1 <= nar_c1; nai_r1 <= nai_c1; nbr_r1 <= nbr_c1; nbi_r1 <= nbi_c1;
      ear_r1 <= ear_c1; eai_r1 <= eai_c1; ebr_r1 <= ebr_c1; ebi_r1 <= ebi_c1;
      mar_r1 <= mar_c1; mai_r1 <= mai_c1; mbr_r1 <= mbr_c1; mbi_r1 <= mbi_c1;
      out_nar_any_r1 <= out_nar_any_c1;
    end
  end

  // ============================================================
  // S2/S3: pre-adds use 2-cycle pipelined addsub
  // ============================================================
  wire s_asum_p2, s_bsum_p2;
  wire signed [SCALE_W-1:0] e_asum_p2, e_bsum_p2;
  wire [FM-1:0]             m_asum_p2, m_bsum_p2;
  wire z_asum_p2, z_bsum_p2, n_asum_p2, n_bsum_p2;

  wire                       rawv_asum_p2, rawv_bsum_p2;
  wire                       raws_asum_p2, raws_bsum_p2;
  wire signed [SCALE_W-1:0]  rawe_asum_p2, rawe_bsum_p2;
  wire [FM+4:0]              rawm_asum_p2, rawm_bsum_p2;

  posit_dec_addsub_pipe2 #(.FM(FM), .SCALE_W(SCALE_W)) u_add_asum (
    .clk(clk),
    .rst_n(rst_n),
    .sa(sar_r1), .ea(ear_r1), .ma(mar_r1), .za(zar_r1), .na(nar_r1),
    .sb(sai_r1), .eb(eai_r1), .mb(mai_r1), .zb(zai_r1), .nb(nai_r1),
    .op_sub(1'b0),
    .so(s_asum_p2), .eo(e_asum_p2), .mo(m_asum_p2), .zo(z_asum_p2), .no(n_asum_p2),
    .raw_valid(rawv_asum_p2),
    .raw_sign(raws_asum_p2),
    .raw_e_base(rawe_asum_p2),
    .raw_mag(rawm_asum_p2)
  );

  posit_dec_addsub_pipe2 #(.FM(FM), .SCALE_W(SCALE_W)) u_add_bsum (
    .clk(clk),
    .rst_n(rst_n),
    .sa(sbr_r1), .ea(ebr_r1), .ma(mbr_r1), .za(zbr_r1), .na(nbr_r1),
    .sb(sbi_r1), .eb(ebi_r1), .mb(mbi_r1), .zb(zbi_r1), .nb(nbi_r1),
    .op_sub(1'b0),
    .so(s_bsum_p2), .eo(e_bsum_p2), .mo(m_bsum_p2), .zo(z_bsum_p2), .no(n_bsum_p2),
    .raw_valid(rawv_bsum_p2),
    .raw_sign(raws_bsum_p2),
    .raw_e_base(rawe_bsum_p2),
    .raw_mag(rawm_bsum_p2)
  );

  // delay decoded operands by 2 cycles to align with pre-add outputs
  reg sar_r2, sai_r2, sbr_r2, sbi_r2;
  reg zar_r2, zai_r2, zbr_r2, zbi_r2;
  reg nar_r2, nai_r2, nbr_r2, nbi_r2;
  reg signed [SCALE_W-1:0] ear_r2, eai_r2, ebr_r2, ebi_r2;
  reg [FM-1:0]             mar_r2, mai_r2, mbr_r2, mbi_r2;
  reg out_nar_any_r2;

  reg sar_r3, sai_r3, sbr_r3, sbi_r3;
  reg zar_r3, zai_r3, zbr_r3, zbi_r3;
  reg nar_r3, nai_r3, nbr_r3, nbi_r3;
  reg signed [SCALE_W-1:0] ear_r3, eai_r3, ebr_r3, ebi_r3;
  reg [FM-1:0]             mar_r3, mai_r3, mbr_r3, mbi_r3;
  reg out_nar_any_r3;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sar_r2 <= 1'b0; sai_r2 <= 1'b0; sbr_r2 <= 1'b0; sbi_r2 <= 1'b0;
      zar_r2 <= 1'b1; zai_r2 <= 1'b1; zbr_r2 <= 1'b1; zbi_r2 <= 1'b1;
      nar_r2 <= 1'b0; nai_r2 <= 1'b0; nbr_r2 <= 1'b0; nbi_r2 <= 1'b0;
      ear_r2 <= 0; eai_r2 <= 0; ebr_r2 <= 0; ebi_r2 <= 0;
      mar_r2 <= 0; mai_r2 <= 0; mbr_r2 <= 0; mbi_r2 <= 0;
      out_nar_any_r2 <= 1'b0;

      sar_r3 <= 1'b0; sai_r3 <= 1'b0; sbr_r3 <= 1'b0; sbi_r3 <= 1'b0;
      zar_r3 <= 1'b1; zai_r3 <= 1'b1; zbr_r3 <= 1'b1; zbi_r3 <= 1'b1;
      nar_r3 <= 1'b0; nai_r3 <= 1'b0; nbr_r3 <= 1'b0; nbi_r3 <= 1'b0;
      ear_r3 <= 0; eai_r3 <= 0; ebr_r3 <= 0; ebi_r3 <= 0;
      mar_r3 <= 0; mai_r3 <= 0; mbr_r3 <= 0; mbi_r3 <= 0;
      out_nar_any_r3 <= 1'b0;
    end else begin
      sar_r2 <= sar_r1; sai_r2 <= sai_r1; sbr_r2 <= sbr_r1; sbi_r2 <= sbi_r1;
      zar_r2 <= zar_r1; zai_r2 <= zai_r1; zbr_r2 <= zbr_r1; zbi_r2 <= zbi_r1;
      nar_r2 <= nar_r1; nai_r2 <= nai_r1; nbr_r2 <= nbr_r1; nbi_r2 <= nbi_r1;
      ear_r2 <= ear_r1; eai_r2 <= eai_r1; ebr_r2 <= ebr_r1; ebi_r2 <= ebi_r1;
      mar_r2 <= mar_r1; mai_r2 <= mai_r1; mbr_r2 <= mbr_r1; mbi_r2 <= mbi_r1;
      out_nar_any_r2 <= out_nar_any_r1;

      sar_r3 <= sar_r2; sai_r3 <= sai_r2; sbr_r3 <= sbr_r2; sbi_r3 <= sbi_r2;
      zar_r3 <= zar_r2; zai_r3 <= zai_r2; zbr_r3 <= zbr_r2; zbi_r3 <= zbi_r2;
      nar_r3 <= nar_r2; nai_r3 <= nai_r2; nbr_r3 <= nbr_r2; nbi_r3 <= nbi_r2;
      ear_r3 <= ear_r2; eai_r3 <= eai_r2; ebr_r3 <= ebr_r2; ebi_r3 <= ebi_r2;
      mar_r3 <= mar_r2; mai_r3 <= mai_r2; mbr_r3 <= mbr_r2; mbi_r3 <= mbi_r2;
      out_nar_any_r3 <= out_nar_any_r2;
    end
  end

  // ============================================================
  // S4: P1/P2 exact mul + P3 approx mul + regs
  // ============================================================
  wire s_p1_c4, s_p2_c4, s_p3_c4;
  wire signed [SCALE_W-1:0] e_p1_c4, e_p2_c4, e_p3_c4;
  wire [FM-1:0]             m_p1_c4, m_p2_c4, m_p3_c4;
  wire z_p1_c4, z_p2_c4, z_p3_c4;
  wire n_p1_c4, n_p2_c4, n_p3_c4;

  posit_dec_mul_exact #(.FM(FM), .SCALE_W(SCALE_W)) u_mul_p1 (
    .sa(sar_r3), .ea(ear_r3), .ma(mar_r3), .za(zar_r3), .na(nar_r3),
    .sb(sbr_r3), .eb(ebr_r3), .mb(mbr_r3), .zb(zbr_r3), .nb(nbr_r3),
    .so(s_p1_c4), .eo(e_p1_c4), .mo(m_p1_c4), .zo(z_p1_c4), .no(n_p1_c4)
  );

  posit_dec_mul_exact #(.FM(FM), .SCALE_W(SCALE_W)) u_mul_p2 (
    .sa(sai_r3), .ea(eai_r3), .ma(mai_r3), .za(zai_r3), .na(nai_r3),
    .sb(sbi_r3), .eb(ebi_r3), .mb(mbi_r3), .zb(zbi_r3), .nb(nbi_r3),
    .so(s_p2_c4), .eo(e_p2_c4), .mo(m_p2_c4), .zo(z_p2_c4), .no(n_p2_c4)
  );

  posit_dec_mul_p3approx_raw #(
    .FM(FM),
    .SCALE_W(SCALE_W),
    .G(4),
    .K_MAX(K_MAX)
  ) u_mul_p3 (
    .clk(clk),
    .rst_n(rst_n),

    .s1_valid(rawv_asum_p2),
    .s1_sign(raws_asum_p2),
    .s1_e_base(rawe_asum_p2),
    .s1_raw_mag(rawm_asum_p2),

    .s2_valid(rawv_bsum_p2),
    .s2_sign(raws_bsum_p2),
    .s2_e_base(rawe_bsum_p2),
    .s2_raw_mag(rawm_bsum_p2),

    .so(s_p3_c4),
    .eo(e_p3_c4),
    .mo(m_p3_c4),
    .zo(z_p3_c4),
    .no(n_p3_c4)
  );

  reg s_p1_r4, s_p2_r4, s_p3_r4;
  reg signed [SCALE_W-1:0] e_p1_r4, e_p2_r4, e_p3_r4;
  reg [FM-1:0]             m_p1_r4, m_p2_r4, m_p3_r4;
  reg z_p1_r4, z_p2_r4, z_p3_r4;
  reg n_p1_r4, n_p2_r4, n_p3_r4;
  reg out_nar_any_r4;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_p1_r4 <= 1'b0; s_p2_r4 <= 1'b0; s_p3_r4 <= 1'b0;
      e_p1_r4 <= 0; e_p2_r4 <= 0; e_p3_r4 <= 0;
      m_p1_r4 <= 0; m_p2_r4 <= 0; m_p3_r4 <= 0;
      z_p1_r4 <= 1'b1; z_p2_r4 <= 1'b1; z_p3_r4 <= 1'b1;
      n_p1_r4 <= 1'b0; n_p2_r4 <= 1'b0; n_p3_r4 <= 1'b0;
      out_nar_any_r4 <= 1'b0;
    end else begin
      s_p1_r4 <= s_p1_c4; s_p2_r4 <= s_p2_c4; s_p3_r4 <= s_p3_c4;
      e_p1_r4 <= e_p1_c4; e_p2_r4 <= e_p2_c4; e_p3_r4 <= e_p3_c4;
      m_p1_r4 <= m_p1_c4; m_p2_r4 <= m_p2_c4; m_p3_r4 <= m_p3_c4;
      z_p1_r4 <= z_p1_c4; z_p2_r4 <= z_p2_c4; z_p3_r4 <= z_p3_c4;
      n_p1_r4 <= n_p1_c4; n_p2_r4 <= n_p2_c4; n_p3_r4 <= n_p3_c4;
      out_nar_any_r4 <= out_nar_any_r3;
    end
  end

  // ============================================================
  // Extra delay for exact P1/P2 to align with pipelined raw P3
  // ============================================================
  reg s_p1_r5, s_p1_r6, s_p1_r7, s_p1_r8;
  reg signed [SCALE_W-1:0] e_p1_r5, e_p1_r6, e_p1_r7, e_p1_r8;
  reg [FM-1:0]             m_p1_r5, m_p1_r6, m_p1_r7, m_p1_r8;
  reg z_p1_r5, z_p1_r6, z_p1_r7, z_p1_r8;
  reg n_p1_r5, n_p1_r6, n_p1_r7, n_p1_r8;

  reg s_p2_r5d, s_p2_r6d, s_p2_r7d, s_p2_r8d, s_p2_r9d, s_p2_r10d;
  reg signed [SCALE_W-1:0] e_p2_r5d, e_p2_r6d, e_p2_r7d, e_p2_r8d, e_p2_r9d, e_p2_r10d;
  reg [FM-1:0]             m_p2_r5d, m_p2_r6d, m_p2_r7d, m_p2_r8d, m_p2_r9d, m_p2_r10d;
  reg z_p2_r5d, z_p2_r6d, z_p2_r7d, z_p2_r8d, z_p2_r9d, z_p2_r10d;
  reg n_p2_r5d, n_p2_r6d, n_p2_r7d, n_p2_r8d, n_p2_r9d, n_p2_r10d;

  reg out_nar_any_r5, out_nar_any_r6, out_nar_any_r7, out_nar_any_r8, out_nar_any_r9, out_nar_any_r10;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_p1_r5 <= 1'b0; s_p1_r6 <= 1'b0; s_p1_r7 <= 1'b0; s_p1_r8 <= 1'b0;
      e_p1_r5 <= 0;    e_p1_r6 <= 0;    e_p1_r7 <= 0;    e_p1_r8 <= 0;
      m_p1_r5 <= 0;    m_p1_r6 <= 0;    m_p1_r7 <= 0;    m_p1_r8 <= 0;
      z_p1_r5 <= 1'b1; z_p1_r6 <= 1'b1; z_p1_r7 <= 1'b1; z_p1_r8 <= 1'b1;
      n_p1_r5 <= 1'b0; n_p1_r6 <= 1'b0; n_p1_r7 <= 1'b0; n_p1_r8 <= 1'b0;

      s_p2_r5d <= 1'b0; s_p2_r6d <= 1'b0; s_p2_r7d <= 1'b0; s_p2_r8d <= 1'b0; s_p2_r9d <= 1'b0; s_p2_r10d <= 1'b0;
      e_p2_r5d <= 0;    e_p2_r6d <= 0;    e_p2_r7d <= 0;    e_p2_r8d <= 0;    e_p2_r9d <= 0;    e_p2_r10d <= 0;
      m_p2_r5d <= 0;    m_p2_r6d <= 0;    m_p2_r7d <= 0;    m_p2_r8d <= 0;    m_p2_r9d <= 0;    m_p2_r10d <= 0;
      z_p2_r5d <= 1'b1; z_p2_r6d <= 1'b1; z_p2_r7d <= 1'b1; z_p2_r8d <= 1'b1; z_p2_r9d <= 1'b1; z_p2_r10d <= 1'b1;
      n_p2_r5d <= 1'b0; n_p2_r6d <= 1'b0; n_p2_r7d <= 1'b0; n_p2_r8d <= 1'b0; n_p2_r9d <= 1'b0; n_p2_r10d <= 1'b0;

      out_nar_any_r5  <= 1'b0;
      out_nar_any_r6  <= 1'b0;
      out_nar_any_r7  <= 1'b0;
      out_nar_any_r8  <= 1'b0;
      out_nar_any_r9  <= 1'b0;
      out_nar_any_r10 <= 1'b0;
    end else begin
      s_p1_r5 <= s_p1_r4; e_p1_r5 <= e_p1_r4; m_p1_r5 <= m_p1_r4; z_p1_r5 <= z_p1_r4; n_p1_r5 <= n_p1_r4;
      s_p1_r6 <= s_p1_r5; e_p1_r6 <= e_p1_r5; m_p1_r6 <= m_p1_r5; z_p1_r6 <= z_p1_r5; n_p1_r6 <= n_p1_r5;
      s_p1_r7 <= s_p1_r6; e_p1_r7 <= e_p1_r6; m_p1_r7 <= m_p1_r6; z_p1_r7 <= z_p1_r6; n_p1_r7 <= n_p1_r6;
      s_p1_r8 <= s_p1_r7; e_p1_r8 <= e_p1_r7; m_p1_r8 <= m_p1_r7; z_p1_r8 <= z_p1_r7; n_p1_r8 <= n_p1_r7;

      s_p2_r5d  <= s_p2_r4;   e_p2_r5d  <= e_p2_r4;   m_p2_r5d  <= m_p2_r4;   z_p2_r5d  <= z_p2_r4;   n_p2_r5d  <= n_p2_r4;
      s_p2_r6d  <= s_p2_r5d;  e_p2_r6d  <= e_p2_r5d;  m_p2_r6d  <= m_p2_r5d;  z_p2_r6d  <= z_p2_r5d;  n_p2_r6d  <= n_p2_r5d;
      s_p2_r7d  <= s_p2_r6d;  e_p2_r7d  <= e_p2_r6d;  m_p2_r7d  <= m_p2_r6d;  z_p2_r7d  <= z_p2_r6d;  n_p2_r7d  <= n_p2_r6d;
      s_p2_r8d  <= s_p2_r7d;  e_p2_r8d  <= e_p2_r7d;  m_p2_r8d  <= m_p2_r7d;  z_p2_r8d  <= z_p2_r7d;  n_p2_r8d  <= n_p2_r7d;
      s_p2_r9d  <= s_p2_r8d;  e_p2_r9d  <= e_p2_r8d;  m_p2_r9d  <= m_p2_r8d;  z_p2_r9d  <= z_p2_r8d;  n_p2_r9d  <= n_p2_r8d;
      s_p2_r10d <= s_p2_r9d;  e_p2_r10d <= e_p2_r9d;  m_p2_r10d <= m_p2_r9d;  z_p2_r10d <= z_p2_r9d;  n_p2_r10d <= n_p2_r9d;

      out_nar_any_r5  <= out_nar_any_r4;
      out_nar_any_r6  <= out_nar_any_r5;
      out_nar_any_r7  <= out_nar_any_r6;
      out_nar_any_r8  <= out_nar_any_r7;
      out_nar_any_r9  <= out_nar_any_r8;
      out_nar_any_r10 <= out_nar_any_r9;
    end
  end

  // ============================================================
  // S5/S6: Re = P1-P2, tmp = P3-P1, both via pipe2
  // ============================================================
  wire s_re_p2, s_tmp_p2;
  wire signed [SCALE_W-1:0] e_re_p2, e_tmp_p2;
  wire [FM-1:0]             m_re_p2, m_tmp_p2;
  wire z_re_p2, z_tmp_p2;
  wire n_re_p2, n_tmp_p2;

  posit_dec_addsub_pipe2 #(.FM(FM), .SCALE_W(SCALE_W)) u_sub_re (
    .clk(clk),
    .rst_n(rst_n),
    .sa(s_p1_r8),  .ea(e_p1_r8),  .ma(m_p1_r8),  .za(z_p1_r8),  .na(n_p1_r8),
    .sb(s_p2_r8d), .eb(e_p2_r8d), .mb(m_p2_r8d), .zb(z_p2_r8d), .nb(n_p2_r8d),
    .op_sub(1'b1),
    .so(s_re_p2), .eo(e_re_p2), .mo(m_re_p2), .zo(z_re_p2), .no(n_re_p2)
  );

  posit_dec_addsub_pipe2 #(.FM(FM), .SCALE_W(SCALE_W)) u_sub_tmp (
    .clk(clk),
    .rst_n(rst_n),
    .sa(s_p3_r4), .ea(e_p3_r4), .ma(m_p3_r4), .za(z_p3_r4), .na(n_p3_r4),
    .sb(s_p1_r8), .eb(e_p1_r8), .mb(m_p1_r8), .zb(z_p1_r8), .nb(n_p1_r8),
    .op_sub(1'b1),
    .so(s_tmp_p2), .eo(e_tmp_p2), .mo(m_tmp_p2), .zo(z_tmp_p2), .no(n_tmp_p2)
  );

  // ============================================================
  // S7/S8: Im = tmp - P2 via pipe2
  // tmp_p2 is 2 cycles later than inputs to u_sub_tmp,
  // so aligned P2 must also be delayed by 2 more cycles.
  // ============================================================
  wire s_im_p2;
  wire signed [SCALE_W-1:0] e_im_p2;
  wire [FM-1:0]             m_im_p2;
  wire z_im_p2, n_im_p2;

  posit_dec_addsub_pipe2 #(.FM(FM), .SCALE_W(SCALE_W)) u_sub_im (
    .clk(clk),
    .rst_n(rst_n),
    .sa(s_tmp_p2),   .ea(e_tmp_p2),   .ma(m_tmp_p2),   .za(z_tmp_p2),   .na(n_tmp_p2),
    .sb(s_p2_r10d),  .eb(e_p2_r10d),  .mb(m_p2_r10d),  .zb(z_p2_r10d),  .nb(n_p2_r10d),
    .op_sub(1'b1),
    .so(s_im_p2), .eo(e_im_p2), .mo(m_im_p2), .zo(z_im_p2), .no(n_im_p2)
  );

  // ============================================================
  // Delay Re by 2 cycles to align with Im
  // ============================================================
  reg s_re_r7, s_re_r8;
  reg signed [SCALE_W-1:0] e_re_r7, e_re_r8;
  reg [FM-1:0]             m_re_r7, m_re_r8;
  reg z_re_r7, z_re_r8;
  reg n_re_r7, n_re_r8;

  reg out_nar_any_r11, out_nar_any_r12;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_re_r7 <= 1'b0; s_re_r8 <= 1'b0;
      e_re_r7 <= 0; e_re_r8 <= 0;
      m_re_r7 <= 0; m_re_r8 <= 0;
      z_re_r7 <= 1'b1; z_re_r8 <= 1'b1;
      n_re_r7 <= 1'b0; n_re_r8 <= 1'b0;
      out_nar_any_r11 <= 1'b0;
      out_nar_any_r12 <= 1'b0;
    end else begin
      s_re_r7 <= s_re_p2; e_re_r7 <= e_re_p2; m_re_r7 <= m_re_p2; z_re_r7 <= z_re_p2; n_re_r7 <= n_re_p2;
      s_re_r8 <= s_re_r7; e_re_r8 <= e_re_r7; m_re_r8 <= m_re_r7; z_re_r8 <= z_re_r7; n_re_r8 <= n_re_r7;

      out_nar_any_r11 <= out_nar_any_r10;
      out_nar_any_r12 <= out_nar_any_r11;
    end
  end

  // ============================================================
  // S9: encode pipe1
  // ============================================================
  wire yr_zero_c9 = z_re_r8;
  wire yi_zero_c9 = z_im_p2;

  wire yr_nar_c9  = out_nar_any_r12 | n_re_r8;
  wire yi_nar_c9  = out_nar_any_r12 | n_im_p2;

  posit16_es1_encode_pipe1 #(.N(N), .ES(ES), .FM(FM), .SCALE_W(SCALE_W)) u_enc_r (
    .clk(clk),
    .rst_n(rst_n),
    .sign(s_re_r8),
    .scale(e_re_r8),
    .mant_mag(m_re_r8),
    .is_zero(yr_zero_c9),
    .is_nar(yr_nar_c9),
    .p(yr)
  );

  posit16_es1_encode_pipe1 #(.N(N), .ES(ES), .FM(FM), .SCALE_W(SCALE_W)) u_enc_i (
    .clk(clk),
    .rst_n(rst_n),
    .sign(s_im_p2),
    .scale(e_im_p2),
    .mant_mag(m_im_p2),
    .is_zero(yi_zero_c9),
    .is_nar(yi_nar_c9),
    .p(yi)
  );

endmodule
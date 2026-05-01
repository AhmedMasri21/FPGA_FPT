module p3_approx_unit #(
  parameter integer FM       = 18,
  parameter integer K_MAX    = 8,
  parameter integer TRUNC_W  = 18,
  parameter integer OUT_W    = (FM + K_MAX + 2)
)(
  input  wire                 clk,
  input  wire                 rst_n,
  input  wire [FM-1:0]        s1_mag,
  input  wire [FM-1:0]        s2_mag,
  input  wire                 s2_sign,
  output reg  [OUT_W-1:0]     p3_tc
);

  // ----------------------------
  // clog2 (pure Verilog)
  // ----------------------------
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

  localparam integer K_W = clog2(FM-1);

  // ----------------------------
  // Stage 0 combinational
  // ----------------------------
  wire [FM-1:0] s1_trunc_c;

  generate
    if (TRUNC_W >= FM) begin : GEN_TRUNC_FULL
      assign s1_trunc_c = s1_mag;
    end else begin : GEN_TRUNC_PART
      assign s1_trunc_c = { s1_mag[FM-1:FM-TRUNC_W], {(FM-TRUNC_W){1'b0}} };
    end
  endgenerate

  wire [K_W-1:0] k1_raw_c;
  wire           k1_valid_c;

  lod #(.W(FM-1)) u_lod (
    .x     (s2_mag[FM-2:0]),
    .k     (k1_raw_c),
    .valid (k1_valid_c)
  );

  wire [K_W-1:0] k1_clamped_c;
  assign k1_clamped_c =
      (!k1_valid_c) ? {K_W{1'b0}} :
      (k1_raw_c > K_MAX[K_W-1:0]) ? K_MAX[K_W-1:0] :
      k1_raw_c;

  // ----------------------------
  // S1 regs
  // ----------------------------
  reg [FM-1:0]    s1_trunc_r1;
  reg [K_W-1:0]   k1_r1;
  reg             s2_sign_r1;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_trunc_r1 <= {FM{1'b0}};
      k1_r1       <= {K_W{1'b0}};
      s2_sign_r1  <= 1'b0;
    end else begin
      s1_trunc_r1 <= s1_trunc_c;
      k1_r1       <= k1_clamped_c;
      s2_sign_r1  <= s2_sign;
    end
  end

  // ----------------------------
  // S2: shift
  // ----------------------------
  wire [OUT_W-1:0] s1_ext_r1;
  assign s1_ext_r1 = {{(OUT_W-FM){1'b0}}, s1_trunc_r1};

  // wire [OUT_W-1:0] t1_c;
  // assign t1_c = s1_ext_r1 << k1_r1;
  reg [OUT_W-1:0] t1_c;
integer sh_amt_c;

always @(*) begin
  sh_amt_c = k1_r1 - (FM-1);

  if (sh_amt_c >= 0)
    t1_c = s1_ext_r1 << sh_amt_c;
  else
    t1_c = s1_ext_r1 >> (-sh_amt_c);
end


  reg [OUT_W-1:0] t1_r2;
  reg             s2_sign_r2;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      t1_r2      <= {OUT_W{1'b0}};
      s2_sign_r2 <= 1'b0;
    end else begin
      t1_r2      <= t1_c;
      s2_sign_r2 <= s2_sign_r1;
    end
  end

  // ----------------------------
  // S3: fixed shift + add
  // ----------------------------
  wire [OUT_W-1:0] t0_c;
  wire [OUT_W-1:0] sum_u_c;

  assign t0_c   = t1_r2 >> 1;
  assign sum_u_c = t1_r2 + t0_c;



  reg [OUT_W-1:0] sum_u_r3;
  reg             s2_sign_r3;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sum_u_r3    <= {OUT_W{1'b0}};
      s2_sign_r3  <= 1'b0;
    end else begin
      sum_u_r3    <= sum_u_c;
      s2_sign_r3  <= s2_sign_r2;
    end
  end

  // ----------------------------
  // S4: sign correction
  // ----------------------------
  wire [OUT_W-1:0] p3_tc_c;
  assign p3_tc_c = s2_sign_r3 ? (~sum_u_r3 + {{(OUT_W-1){1'b0}},1'b1}) : sum_u_r3;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      p3_tc <= {OUT_W{1'b0}};
    end else begin
      p3_tc <= p3_tc_c;
    end
  end

endmodule


/*module p3_approx_unit #(
  parameter integer FM       = 18,
  parameter integer K_MAX    = 8,
  parameter integer TRUNC_W  = 18,
  parameter integer OUT_W    = (FM + K_MAX + 2)
)(
  input  wire [FM-1:0] s1_mag,
  input  wire [FM-1:0] s2_mag,
  input  wire          s2_sign,
  output wire [OUT_W-1:0] p3_tc
);

  // ----------------------------
  // clog2 (pure Verilog)
  // ----------------------------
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

  // ----------------------------
  // Local constants (Vivado-safe)
  // ----------------------------
  localparam integer K_W = clog2(FM);

  // ----------------------------
  // Truncation
  // ----------------------------
  wire [FM-1:0] s1_trunc;

  generate
    if (TRUNC_W >= FM) begin
      assign s1_trunc = s1_mag;
    end else begin
      assign s1_trunc = { s1_mag[FM-1:FM-TRUNC_W], {(FM-TRUNC_W){1'b0}} };
    end
  endgenerate

  // ----------------------------
  // LOD
  // ----------------------------
  wire [K_W-1:0] k1_raw;
  wire           k1_valid;

  lod #(.W(FM)) u_lod (
    .x     (s2_mag),
    .k     (k1_raw),
    .valid (k1_valid)
  );

  // ----------------------------
  // Clamp k1 into [0..K_MAX]
  // ----------------------------
  wire [K_W-1:0] k1_clamped;

  assign k1_clamped =
      (!k1_valid) ? {K_W{1'b0}} :
      (k1_raw > K_MAX[K_W-1:0]) ? K_MAX[K_W-1:0] :
      k1_raw;

  // ----------------------------
  // Shift (binary barrel)
  // ----------------------------
  wire [OUT_W-1:0] s1_ext = {{(OUT_W-FM){1'b0}}, s1_trunc};

  wire [OUT_W-1:0] t1 = s1_ext << k1_clamped;

  // fixed shift (wiring)
  wire [OUT_W-1:0] t0 = t1 >> 1;

  wire [OUT_W-1:0] sum_u = t1 + t0;

  // ----------------------------
  // Sign correction (2's complement)
  // ----------------------------
  assign p3_tc = s2_sign ? (~sum_u + {{(OUT_W-1){1'b0}},1'b1}) : sum_u;

endmodule  */
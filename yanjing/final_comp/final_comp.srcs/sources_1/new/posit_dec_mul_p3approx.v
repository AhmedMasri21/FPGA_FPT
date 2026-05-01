
module posit_dec_mul_p3approx #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10,
  parameter integer K_MAX    = 8,
  parameter integer TRUNC_W  = 18
)(
  input  wire                      clk,
  input  wire                      rst_n,

  input  wire                      sa,
  input  wire signed [SCALE_W-1:0] ea,
  input  wire [FM-1:0]             ma,
  input  wire                      za,
  input  wire                      na,

  input  wire                      sb,
  input  wire signed [SCALE_W-1:0] eb,
  input  wire [FM-1:0]             mb,
  input  wire                      zb,
  input  wire                      nb,

  output reg                       so,
  output reg  signed [SCALE_W-1:0] eo,
  output reg  [FM-1:0]             mo,
  output reg                       zo,
  output reg                       no
);

  localparam integer OUT_W = FM + K_MAX + 2;

  // ------------------------------------------------------------
  // P3 core output (pipelined)
  // ------------------------------------------------------------
  wire [OUT_W-1:0] p3_tc;

  p3_approx_unit #(
    .FM(FM), .K_MAX(K_MAX), .TRUNC_W(TRUNC_W), .OUT_W(OUT_W)
  ) u_p3 (
    .clk     (clk),
    .rst_n   (rst_n),
    .s1_mag  (ma),
    .s2_mag  (mb),
    .s2_sign (1'b0),
    .p3_tc   (p3_tc)
  );

  // ------------------------------------------------------------
  // Align sideband with p3_approx_unit latency
  // p3_approx_unit latency = 4 cycles
  // ------------------------------------------------------------
  reg                       so_d1, so_d2, so_d3, so_d4;
  reg                       zo_d1, zo_d2, zo_d3, zo_d4;
  reg                       no_d1, no_d2, no_d3, no_d4;
  reg signed [SCALE_W-1:0]  eo_d1, eo_d2, eo_d3, eo_d4;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      so_d1 <= 1'b0; so_d2 <= 1'b0; so_d3 <= 1'b0; so_d4 <= 1'b0;
      zo_d1 <= 1'b1; zo_d2 <= 1'b1; zo_d3 <= 1'b1; zo_d4 <= 1'b1;
      no_d1 <= 1'b0; no_d2 <= 1'b0; no_d3 <= 1'b0; no_d4 <= 1'b0;
      eo_d1 <= {SCALE_W{1'b0}};
      eo_d2 <= {SCALE_W{1'b0}};
      eo_d3 <= {SCALE_W{1'b0}};
      eo_d4 <= {SCALE_W{1'b0}};
    end else begin
      so_d1 <= sa ^ sb;
      zo_d1 <= za | zb;
      no_d1 <= na | nb;
      eo_d1 <= ea + eb;

      so_d2 <= so_d1;
      zo_d2 <= zo_d1;
      no_d2 <= no_d1;
      eo_d2 <= eo_d1;

      so_d3 <= so_d2;
      zo_d3 <= zo_d2;
      no_d3 <= no_d2;
      eo_d3 <= eo_d2;

      so_d4 <= so_d3;
      zo_d4 <= zo_d3;
      no_d4 <= no_d3;
      eo_d4 <= eo_d3;
    end
  end

  // ------------------------------------------------------------
  // Tree-style LOD function for OUT_W
  // For your current config OUT_W = 28
  // ------------------------------------------------------------
  function integer lod_tree_out;
    input [OUT_W-1:0] x;
    reg [31:0] t;
    integer base;
    begin
      t    = 32'd0;
      t[OUT_W-1:0] = x;
      base = 0;

      // hierarchical / tree-style search
      if (|t[31:16]) begin
        base = base + 16;
        t    = t >> 16;
      end
      if (|t[15:8]) begin
        base = base + 8;
        t    = t >> 8;
      end
      if (|t[7:4]) begin
        base = base + 4;
        t    = t >> 4;
      end
      if (|t[3:2]) begin
        base = base + 2;
        t    = t >> 2;
      end
      if (t[1]) begin
        base = base + 1;
      end

      lod_tree_out = base;
    end
  endfunction

  // ------------------------------------------------------------
  // Final normalize (combinational), then register output
  // ------------------------------------------------------------
  reg [OUT_W-1:0] pu_c;
  reg [OUT_W-1:0] norm_c;
  integer msb_c;
  integer shift_c;

  reg                      so_c;
  reg signed [SCALE_W-1:0] eo_c;
  reg [FM-1:0]             mo_c;
  reg                      zo_c;
  reg                      no_c;

  always @(*) begin
    so_c = so_d4;
    eo_c = eo_d4;
    mo_c = {FM{1'b0}};
    zo_c = zo_d4;
    no_c = no_d4;

    pu_c   = p3_tc;
    norm_c = {OUT_W{1'b0}};
    msb_c  = 0;
    shift_c = 0;

    if (no_d4) begin
      so_c = 1'b0;
      eo_c = {SCALE_W{1'b0}};
      mo_c = {FM{1'b0}};
      zo_c = 1'b0;
      no_c = 1'b1;
    end
    else if (zo_d4) begin
      so_c = 1'b0;
      eo_c = {SCALE_W{1'b0}};
      mo_c = {FM{1'b0}};
      zo_c = 1'b1;
      no_c = 1'b0;
    end
    else begin
      if (pu_c == {OUT_W{1'b0}}) begin
        so_c = 1'b0;
        eo_c = {SCALE_W{1'b0}};
        mo_c = {FM{1'b0}};
        zo_c = 1'b1;
        no_c = 1'b0;
      end else begin
        msb_c   = lod_tree_out(pu_c);
        shift_c = msb_c - (FM-1);

        if (shift_c > 0) begin
          norm_c = pu_c >> shift_c;
          eo_c   = eo_d4 + shift_c;
        end
        else if (shift_c < 0) begin
          norm_c = pu_c << (-shift_c);
          eo_c   = eo_d4 + shift_c;
        end
        else begin
          norm_c = pu_c;
          eo_c   = eo_d4;
        end

        mo_c = norm_c[FM-1:0];
      end
    end
  end

  // ------------------------------------------------------------
  // Registered outputs
  // ------------------------------------------------------------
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
/*module posit_dec_mul_p3approx #(
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10,
  parameter integer K_MAX    = 8,
  parameter integer TRUNC_W  = 18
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

  localparam integer OUT_W = FM + K_MAX + 2; // like you used
  wire [OUT_W-1:0] p3_tc;

  // magnitude only into approx unit
  p3_approx_unit #(
    .FM(FM), .K_MAX(K_MAX), .TRUNC_W(TRUNC_W), .OUT_W(OUT_W)
  ) u_p3 (
    .s1_mag  (ma),
    .s2_mag  (mb),
    .s2_sign (1'b0),
    .p3_tc   (p3_tc)
  );

  // simple MSB normalize for OUT_W up to 28 (FM=18,K_MAX=8 => OUT_W=28)
  integer msb;

  function integer lod28;
    input [OUT_W-1:0] x;
    begin
      if      (x[OUT_W-1]) lod28 = OUT_W-1;
      else if (x[OUT_W-2]) lod28 = OUT_W-2;
      else if (x[OUT_W-3]) lod28 = OUT_W-3;
      else if (x[OUT_W-4]) lod28 = OUT_W-4;
      else if (x[OUT_W-5]) lod28 = OUT_W-5;
      else if (x[OUT_W-6]) lod28 = OUT_W-6;
      else if (x[OUT_W-7]) lod28 = OUT_W-7;
      else if (x[OUT_W-8]) lod28 = OUT_W-8;
      else if (x[OUT_W-9]) lod28 = OUT_W-9;
      else if (x[OUT_W-10]) lod28 = OUT_W-10;
      else if (x[OUT_W-11]) lod28 = OUT_W-11;
      else if (x[OUT_W-12]) lod28 = OUT_W-12;
      else if (x[OUT_W-13]) lod28 = OUT_W-13;
      else if (x[OUT_W-14]) lod28 = OUT_W-14;
      else if (x[OUT_W-15]) lod28 = OUT_W-15;
      else if (x[OUT_W-16]) lod28 = OUT_W-16;
      else if (x[OUT_W-17]) lod28 = OUT_W-17;
      else if (x[OUT_W-18]) lod28 = OUT_W-18;
      else if (x[OUT_W-19]) lod28 = OUT_W-19;
      else if (x[OUT_W-20]) lod28 = OUT_W-20;
      else if (x[OUT_W-21]) lod28 = OUT_W-21;
      else if (x[OUT_W-22]) lod28 = OUT_W-22;
      else if (x[OUT_W-23]) lod28 = OUT_W-23;
      else if (x[OUT_W-24]) lod28 = OUT_W-24;
      else if (x[OUT_W-25]) lod28 = OUT_W-25;
      else if (x[OUT_W-26]) lod28 = OUT_W-26;
      else if (x[OUT_W-27]) lod28 = OUT_W-27;
      else lod28 = -1;
    end
  endfunction

  reg [OUT_W-1:0] pu;
  reg [OUT_W-1:0] norm;
  integer shift;

  always @(*) begin
    zo = za | zb;
    no = na | nb;
    so = sa ^ sb;
    eo = ea + eb;
    mo = 0;

    if (no) begin
      zo = 1'b0; so = 1'b0; eo = 0; mo = 0;
    end else if (zo) begin
      so = 1'b0; eo = 0; mo = 0;
    end else begin
      pu = p3_tc;

      if (pu == {OUT_W{1'b0}}) begin
        zo = 1'b1; so = 1'b0; eo = 0; mo = 0;
      end else begin
        msb = lod28(pu);
        // want hidden-1 at bit (FM-1) => position FM-1
        shift = msb - (FM-1);

        if (shift > 0) begin
          norm = pu >> shift;
          eo = eo + shift;
        end else if (shift < 0) begin
          norm = pu << (-shift);
          eo = eo + shift;
        end else begin
          norm = pu;
        end

        mo = norm[FM-1:0];
      end
    end
  end

endmodule */






// module posit_dec_mul_p3approx #(
//   parameter integer FM       = 18,
//   parameter integer SCALE_W  = 10,
//   parameter integer K_MAX    = 8,
//   parameter integer TRUNC_W  = 18
// )(
//   input  wire                      clk,    // kept for interface compatibility
//   input  wire                      rst_n,  // kept for interface compatibility

//   input  wire                      sa,
//   input  wire signed [SCALE_W-1:0] ea,
//   input  wire [FM-1:0]             ma,
//   input  wire                      za,
//   input  wire                      na,

//   input  wire                      sb,
//   input  wire signed [SCALE_W-1:0] eb,
//   input  wire [FM-1:0]             mb,
//   input  wire                      zb,
//   input  wire                      nb,

//   output reg                       so,
//   output reg  signed [SCALE_W-1:0] eo,
//   output reg  [FM-1:0]             mo,
//   output reg                       zo,
//   output reg                       no
// );

//   // ------------------------------------------------------------
//   // clog2
//   // ------------------------------------------------------------
//   function integer clog2;
//     input integer value;
//     integer i;
//     begin
//       value = value - 1;
//       for (i = 0; value > 0; i = i + 1)
//         value = value >> 1;
//       clog2 = (i < 1) ? 1 : i;
//     end
//   endfunction

//   localparam integer K_W = clog2(FM);

//   // ------------------------------------------------------------
//   // Optional truncation on s1
//   // ------------------------------------------------------------
//   wire [FM-1:0] ma_trunc;

//   generate
//     if (TRUNC_W >= FM) begin : GEN_TRUNC_FULL
//       assign ma_trunc = ma;
//     end else begin : GEN_TRUNC_PART
//       assign ma_trunc = {ma[FM-1:FM-TRUNC_W], {(FM-TRUNC_W){1'b0}}};
//     end
//   endgenerate

//   // ------------------------------------------------------------
//   // LOD on s2
//   // NOTE:
//   // 1) This keeps your current paper-consistent behavior.
//   // 2) If mb is already normalized and you want stronger operand
//   //    dependence, you may later switch to LOD on mb[FM-2:0].
//   // ------------------------------------------------------------
//   wire [K_W-1:0] k1_raw;
//   wire           k1_valid;

//   lod #(.W(FM)) u_lod (
//     .x     (mb),
//     .k     (k1_raw),
//     .valid (k1_valid)
//   );

//   reg [K_W-1:0] k1_clamped;
//   always @(*) begin
//     if (!k1_valid)
//       k1_clamped = {K_W{1'b0}};
//     else if (k1_raw > K_MAX[K_W-1:0])
//       k1_clamped = K_MAX[K_W-1:0];
//     else
//       k1_clamped = k1_raw;
//   end

//   // ------------------------------------------------------------
//   // Core approximation:
//   // P3 â‰? s1 * (2^k1 + 2^(k1-1))
//   //    = (s1 + (s1 >> 1)) * 2^k1
//   //
//   // This avoids:
//   // - wide variable left shift
//   // - wide output-domain LOD normalization
//   // - internal multi-stage registers
//   // ------------------------------------------------------------
//   reg [FM:0] base_sum;
//   reg [FM-1:0] mo_c;
//   reg signed [SCALE_W-1:0] eo_c;
//   reg so_c, zo_c, no_c;

//   always @(*) begin
//     so_c = sa ^ sb;
//     zo_c = za | zb;
//     no_c = na | nb;
//     eo_c = ea + eb;
//     mo_c = {FM{1'b0}};

//     if (no_c) begin
//       so_c = 1'b0;
//       eo_c = {SCALE_W{1'b0}};
//       mo_c = {FM{1'b0}};
//       zo_c = 1'b0;
//       no_c = 1'b1;
//     end
//     else if (zo_c) begin
//       so_c = 1'b0;
//       eo_c = {SCALE_W{1'b0}};
//       mo_c = {FM{1'b0}};
//       zo_c = 1'b1;
//       no_c = 1'b0;
//     end
//     else begin
//       // base_sum = s1 + s1/2 (dual-term approximation core)
//       base_sum = {1'b0, ma_trunc} + ({1'b0, ma_trunc} >> 1);

//       // normalize only once, in narrow width
//       if (base_sum[FM]) begin
//         mo_c = base_sum[FM:1];
//         eo_c = ea + eb + $signed({{(SCALE_W-K_W-1){1'b0}}, 1'b0, k1_clamped}) + 1;
//       end
//       else begin
//         mo_c = base_sum[FM-1:0];
//         eo_c = ea + eb + $signed({{(SCALE_W-K_W-1){1'b0}}, 1'b0, k1_clamped});
//       end
//     end
//   end

//   // ------------------------------------------------------------
//   // Combinational outputs
//   // Top-level S4 registers will capture them.
//   // ------------------------------------------------------------
//   always @(*) begin
//     so = so_c;
//     eo = eo_c;
//     mo = mo_c;
//     zo = zo_c;
//     no = no_c;
//   end

// endmodule

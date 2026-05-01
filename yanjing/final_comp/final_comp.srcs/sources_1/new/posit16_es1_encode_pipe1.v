module posit16_es1_encode_pipe1 #(
  parameter integer N        = 16,
  parameter integer ES       = 1,
  parameter integer FM       = 18,
  parameter integer SCALE_W  = 10
)(
  input  wire                        clk,
  input  wire                        rst_n,

  input  wire                        sign,
  input  wire signed [SCALE_W-1:0]   scale,
  input  wire [FM-1:0]               mant_mag,
  input  wire                        is_zero,
  input  wire                        is_nar,

  output reg  [N-1:0]                p
);

  reg  signed [SCALE_W-1:0] k;
  reg  [ES-1:0]             expv;
  reg  signed [SCALE_W-1:0] k_abs;
  reg  [4:0]                L;
  reg  [5:0]                rem;

  reg  [N-2:0]              regime_aligned;
  reg  [FM-1:0]             payload;
  reg  [FM-1:0]             tail_ext;
  reg  [N-2:0]              tail_body;
  reg  [N-2:0]              rem_mask;
  reg  [N-2:0]              body;
  reg  [N-1:0]              mag;
  reg  [N:0]                regime_val_w;

  reg  [N-1:0]              p_c;
  integer sh;

  always @(*) begin
    p_c            = {N{1'b0}};
    mag            = {N{1'b0}};
    body           = {(N-1){1'b0}};
    regime_aligned = {(N-1){1'b0}};
    payload        = {FM{1'b0}};
    tail_ext       = {FM{1'b0}};
    tail_body      = {(N-1){1'b0}};
    rem_mask       = {(N-1){1'b0}};
    regime_val_w   = {(N+1){1'b0}};
    L              = 5'd0;
    rem            = 6'd0;
    k_abs          = {SCALE_W{1'b0}};
    expv           = {ES{1'b0}};
    k              = {SCALE_W{1'b0}};
    sh             = 0;

    if (is_zero) begin
      p_c = {N{1'b0}};
    end else if (is_nar) begin
      p_c = {1'b1, {(N-1){1'b0}}};
    end else begin
      k    = (scale >>> ES);
      expv = scale[ES-1:0];

      if (k > (N-2)) begin
        mag = {1'b0, {(N-2){1'b1}}, 1'b0};
      end else if (k < -(N-2)) begin
        mag = {1'b0, {(N-2){1'b0}}, 1'b1};
      end else begin
        if (k < 0) k_abs = -k;
        else       k_abs =  k;

        if (k >= 0) L = k[4:0] + 5'd2;
        else        L = k_abs[4:0] + 5'd1;

        if (k >= 0) begin
          regime_val_w = ({(N+1){1'b0}} | ({{N{1'b0}},1'b1} << L)) - {{N-1{1'b0}},2'b10};
        end else begin
          regime_val_w = {{N{1'b0}},1'b1};
        end

        sh = (N-1) - L;
        if (sh < 0) sh = 0;
        regime_aligned = regime_val_w[N-2:0] << sh;

        rem = (N-1) - L;

        payload = {expv[0], mant_mag[FM-2:0]};

        if (rem == 0) begin
          tail_ext = {FM{1'b0}};
        end else if (rem >= FM) begin
          tail_ext = payload << (rem - FM);
        end else begin
          tail_ext = payload >> (FM - rem);
        end

        tail_body = tail_ext[N-2:0];

        if (rem == 0) rem_mask = {(N-1){1'b0}};
        else          rem_mask = ({(N-1){1'b1}} >> ((N-1) - rem));

        body = regime_aligned | (tail_body & rem_mask);
        mag  = {1'b0, body};
      end

      if (sign) p_c = (~mag) + {{(N-1){1'b0}}, 1'b1};
      else      p_c = mag;
    end
  end

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) p <= {N{1'b0}};
    else        p <= p_c;
  end

endmodule
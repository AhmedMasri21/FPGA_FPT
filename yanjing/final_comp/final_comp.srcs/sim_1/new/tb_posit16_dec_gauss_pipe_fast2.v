`timescale 1ns / 1ps

module tb_posit16_dec_gauss_pipe_fast2;

  parameter integer N       = 16;
  parameter integer ES      = 1;
  parameter integer FM      = 18;
  parameter integer SCALE_W = 10;
  parameter integer K_MAX   = 8;
  parameter integer TRUNC_W = 18;

  reg               clk;
  reg               rst_n;
  reg  [N-1:0]      ar;
  reg  [N-1:0]      ai;
  reg  [N-1:0]      br;
  reg  [N-1:0]      bi;
  wire [N-1:0]      yr;
  wire [N-1:0]      yi;

  posit16_dec_gauss_pipe_fast2 #(
    .N(N),
    .ES(ES),
    .FM(FM),
    .SCALE_W(SCALE_W),
    .K_MAX(K_MAX),
    .TRUNC_W(TRUNC_W)
  ) dut (
    .clk(clk),
    .rst_n(rst_n),
    .ar(ar),
    .ai(ai),
    .br(br),
    .bi(bi),
    .yr(yr),
    .yi(yi)
  );

  // clock
  initial begin
    clk = 1'b0;
    forever #5 clk = ~clk;
  end

  // task: apply one vector
  task apply_vec;
    input [15:0] in_ar;
    input [15:0] in_ai;
    input [15:0] in_br;
    input [15:0] in_bi;
    begin
      @(negedge clk);
      ar = in_ar;
      ai = in_ai;
      br = in_br;
      bi = in_bi;
      $display("[%0t] INPUT  ar=%h ai=%h br=%h bi=%h", $time, in_ar, in_ai, in_br, in_bi);
    end
  endtask

  initial begin
    rst_n = 1'b0;
    ar    = 16'h0000;
    ai    = 16'h0000;
    br    = 16'h0000;
    bi    = 16'h0000;

    // reset
    repeat(3) @(negedge clk);
    rst_n = 1'b1;

    // 4 fixed test vectors
    apply_vec(16'h4000, 16'h2000, 16'h4000, 16'h2000);
    apply_vec(16'h4800, 16'h3000, 16'h3800, 16'h1800);
    apply_vec(16'h5000, 16'h1000, 16'h2800, 16'h4400);
    apply_vec(16'h3800, 16'hC000, 16'h2400, 16'hB000);

    // clear input
    @(negedge clk);
    ar = 16'h0000;
    ai = 16'h0000;
    br = 16'h0000;
    bi = 16'h0000;

    // wait pipeline flush
    repeat(20) @(negedge clk);

    $finish;
  end

  always @(posedge clk) begin
    if (rst_n) begin
      $display("[%0t] OUTPUT yr=%h yi=%h", $time, yr, yi);
    end
  end

endmodule
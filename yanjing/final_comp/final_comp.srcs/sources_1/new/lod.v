//两个版本  第一是严格符合结构图的  第二个是更树形
module lod #(
  parameter integer W = 8
)(
  input  wire [W-1:0] x,
  output reg  [clog2(W)-1:0] k,
  output reg                 valid
);

  // ----------------------------
  // clog2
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
  // 4-bit LOD
  // output:
  //   pos[1:0] = index of leading one
  //   v        = valid
  // coding:
  //   11 -> bit3
  //   10 -> bit2
  //   01 -> bit1
  //   00 -> bit0
  // ----------------------------
  function [1:0] lod4_pos;
    input [3:0] din;
    begin
      if      (din[3]) lod4_pos = 2'b11;
      else if (din[2]) lod4_pos = 2'b10;
      else if (din[1]) lod4_pos = 2'b01;
      else             lod4_pos = 2'b00;
    end
  endfunction

  function lod4_valid;
    input [3:0] din;
    begin
      lod4_valid = |din;
    end
  endfunction

  reg        high_valid;
  reg        low_valid;
  reg [1:0]  h_pos;
  reg [1:0]  l_pos;

  always @(*) begin
    // default
    k     = {clog2(W){1'b0}};
    valid = |x;

    // this implementation is intended for W=8
    if (W == 8) begin
      // upper 4-bit and lower 4-bit
      high_valid = lod4_valid(x[7:4]);
      low_valid  = lod4_valid(x[3:0]);

      h_pos = lod4_pos(x[7:4]);
      l_pos = lod4_pos(x[3:0]);

      // B[2] = high_valid
      // B[1:0] = high_valid ? h_pos : l_pos
      if (high_valid)
        k = {1'b1, h_pos};
      else if (low_valid)
        k = {1'b0, l_pos};
      else
        k = 3'b000;
    end
    else begin
      // fallback: priority style for non-8-bit cases
      // keeps interface consistent
      if      (W <= 1) k = 0;
      else begin
        k = {clog2(W){1'b0}};
        if      (x[W-1]) k = W-1;
        else if (W>1  && x[W-2]) k = W-2;
        else if (W>2  && x[W-3]) k = W-3;
        else if (W>3  && x[W-4]) k = W-4;
        else if (W>4  && x[W-5]) k = W-5;
        else if (W>5  && x[W-6]) k = W-6;
        else if (W>6  && x[W-7]) k = W-7;
        else if (W>7  && x[W-8]) k = W-8;
        else if (W>8  && x[W-9]) k = W-9;
        else if (W>9  && x[W-10]) k = W-10;
        else if (W>10 && x[W-11]) k = W-11;
        else if (W>11 && x[W-12]) k = W-12;
        else if (W>12 && x[W-13]) k = W-13;
        else if (W>13 && x[W-14]) k = W-14;
        else if (W>14 && x[W-15]) k = W-15;
        else if (W>15 && x[W-16]) k = W-16;
        else if (W>16 && x[W-17]) k = W-17;
        else if (W>17 && x[W-18]) k = W-18;
        else if (W>18 && x[W-19]) k = W-19;
        else if (W>19 && x[W-20]) k = W-20;
        else if (W>20 && x[W-21]) k = W-21;
        else if (W>21 && x[W-22]) k = W-22;
        else if (W>22 && x[W-23]) k = W-23;
        else if (W>23 && x[W-24]) k = W-24;
        else if (W>24 && x[W-25]) k = W-25;
        else if (W>25 && x[W-26]) k = W-26;
        else if (W>26 && x[W-27]) k = W-27;
        else if (W>27 && x[W-28]) k = W-28;
        else if (W>28 && x[W-29]) k = W-29;
        else if (W>29 && x[W-30]) k = W-30;
        else if (W>30 && x[W-31]) k = W-31;
      end
    end
  end

endmodule
/*
module lod #(
  parameter integer W = 18
)(
  input  wire [W-1:0] x,
  output reg  [(clog2(W))-1:0] k,
  output reg                   valid
);

  // ----------------------------
  // clog2 (must appear BEFORE use)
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
  // Tree-style LOD function
  // Supports W <= 32 comfortably
  // ----------------------------
  function [(clog2(W))-1:0] lod_tree;
    input [W-1:0] din;
    reg [31:0] t;
    integer base;
    begin
      t = 32'd0;
      t[W-1:0] = din;
      base = 0;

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

      lod_tree = base[(clog2(W))-1:0];
    end
  endfunction

  always @(*) begin
    valid = (x != {W{1'b0}});
    if (valid)
      k = lod_tree(x);
    else
      k = {clog2(W){1'b0}};
  end

endmodule */

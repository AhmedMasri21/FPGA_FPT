# VHDL No-DSP POSIT16 Multiplier Design Hierarchy

Y = A x B

A = 16-bit posit input
B = 16-bit posit input
Y = 16-bit posit output

Target: ZCU106

| Parameter | Value | Meaning                     |
| --------- | ----: | --------------------------- |
| N       |    16 | Total posit word width      |
| ES      |     1 | Posit exponent size         |
| FM      |    18 | Internal mantissa width     |
| SCALE_W |    10 | Internal signed scale width |

Design Configured for -------------------> posit<16,1>


Main Top-Level Entity 

posit16_mul_exact_nodsp_top

| Port    | Direction | Width | Description                     |
| ------- | --------- | ----: | ------------------------------- |
| clk   | input     |     1 | Clock signal                    |
| rst_n | input     |     1 | Active-low reset                |
| a     | input     |    16 | Raw posit input operand A       |
| b     | input     |    16 | Raw posit input operand B       |
| y     | output    |    16 | Raw posit multiplication result |


Data Path :

raw posit16 A ----> decoder A ----\
                                    \
                                     ---> decoded multiplier ---> encoder ---> raw posit16 Y
                                    /
raw posit16 B ----> decoder B ----/

The decoder converts each raw POSIT number to :

sign
scale
mantissa magnitude
zero flag
NaR flag


Design Hierarchy :

posit16_mul_exact_nodsp_top
├── dec_a_i : posit16_es1_decode_nopkg
├── dec_b_i : posit16_es1_decode_nopkg
├── mul_i   : posit_dec_mul_exact_nodsp
│   └── mul_nodsp_i : unsigned_shift_add_mul_nodsp (implements the multiplication without the usage of DSP slice )
└── enc_i   : posit16_es1_encode_nopkg


The decoder :
posit16_es1_encode_nopkg ------------------ > It converts the decoded result back into a raw posit<16,1> value


from  sign		|
scale			|
mantissa magnitude	|--------------------------------> reconstructs: sign | regime | exponent | fraction
zero flag		|
NaR flag  		|




** For this design the included file lod_generic_nopkg.vhd was not used due to the simplicity of the POSIT being implemented, it will be intended to be used for other POSIT format (non standards and standards)



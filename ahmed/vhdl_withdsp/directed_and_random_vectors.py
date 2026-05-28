# directed_and_random_vectors.py  --  COMPLETE CORRECTED VERSION
# Generates complex_vectors.txt with format:
#   ar ai br bi ref_yr ref_yi     (6 hex values per line, space-separated)
# Compatible with tb_complex_dsp_vs_nodsp_fileio.vhd when CHECK_REF = true.

from pathlib import Path
import random
import math

# ------------------------------------------------------------------ #
# Posit(16, ES=1) decoder                                            #
# Returns the real-number value represented by the 16-bit pattern p. #
# ------------------------------------------------------------------ #
def decode_posit16(p: int) -> float:
    p &= 0xFFFF
    if p == 0:      return 0.0
    if p == 0x8000: return float('nan')

    sign = (p >> 15) & 1
    mag  = ((-p) & 0xFFFF) if sign else p

    regime_bit = (mag >> 14) & 1
    run_len    = 1
    term_pos   = -1
    for i in range(13, -1, -1):
        if ((mag >> i) & 1) != regime_bit:
            term_pos = i
            break
        run_len += 1

    k = (run_len - 1) if regime_bit else (-run_len)

    exp      = ((mag >> (term_pos - 1)) & 1) if term_pos >= 1 else 0
    scale    = k * 2 + exp                    # 2 = 2^ES, ES = 1

    frac  = 1.0
    idx   = term_pos - 2
    for j in range(1, 18):                    # FM-1 = 17 fraction bits max
        if idx >= 0:
            frac += ((mag >> idx) & 1) * (2 ** -j)
            idx  -= 1

    val = frac * (2 ** scale)
    return -val if sign else val


# ------------------------------------------------------------------ #
# Posit(16, ES=1) encoder                                            #
# Returns the 16-bit pattern for real-number value v.                #
# Truncates fraction bits (same rounding as the VHDL encoder).       #
# ------------------------------------------------------------------ #
def encode_posit16(v: float) -> int:
    if v == 0:                        return 0x0000
    if math.isnan(v) or math.isinf(v): return 0x8000

    sign = 1 if v < 0 else 0
    av   = abs(v)

    # Clamp to maxpos / minpos range  (posit16 maxpos ≈ 268435456)
    MAX_VAL = (2 ** 28) * (1 + (1 - 2**-17))  # approximate, good enough
    MIN_VAL = 2 ** -30
    if av > MAX_VAL: av = MAX_VAL
    if av < MIN_VAL: av = MIN_VAL

    scale = int(math.floor(math.log2(av)))
    k     = scale // 2          # floor division handles negatives correctly
    exp   = scale - k * 2       # always 0 or 1

    frac  = av / (2 ** scale) - 1.0   # fractional part in [0, 1)

    # Build unsigned magnitude in the 15-bit field [bit14 downto bit0]
    out     = 0
    bit_pos = 14

    if k >= 0:
        # Write k+1 ones then a 0 terminator
        for _ in range(min(k + 1, 15)):
            if bit_pos >= 0:
                out    |= (1 << bit_pos)
                bit_pos -= 1
        if bit_pos >= 0:
            bit_pos -= 1         # terminator bit 0 already in out
    else:
        # Write -k zeros then a 1 terminator
        for _ in range(min(-k, 15)):
            if bit_pos >= 0:
                bit_pos -= 1     # write 0
        if bit_pos >= 0:
            out    |= (1 << bit_pos)
            bit_pos -= 1         # terminator bit 1

    # Write exponent bit (ES = 1)
    if bit_pos >= 0:
        out    |= (exp << bit_pos)
        bit_pos -= 1

    # Write fraction bits (truncate, same as VHDL)
    f = frac
    while bit_pos >= 0:
        f      *= 2
        bit     = int(f)
        out    |= (bit << bit_pos)
        f      -= bit
        bit_pos -= 1

    if sign:
        return ((~out) + 1) & 0xFFFF
    return out & 0x7FFF


# ------------------------------------------------------------------ #
# Test vector generation                                             #
# ------------------------------------------------------------------ #
N          = 16
NUM_RANDOM = 10000

# Update these paths to match your project directory
OUT_PATH   = Path(r"C:\Users\40491140\Documents\posit_multiplier"
                  r"\fpt2026_complexpositmultiplier\ahmed\vhdl_withdsp"
                  r"\complex_vectors.txt")

# Directed test cases — chosen to exercise edge cases
directed = [
    (0x4000, 0x0000, 0x4000, 0x0000),  # (1+0j)*(1+0j)  = 1+0j
    (0x4000, 0x0000, 0x0000, 0x4000),  # (1+0j)*(0+1j)  = 0+1j
    (0x0000, 0x4000, 0x0000, 0x4000),  # (0+1j)*(0+1j)  = -1+0j
    (0x4000, 0x4000, 0x4000, 0x4000),  # (1+1j)*(1+1j)  = 0+2j
    (0x5000, 0x0000, 0x5000, 0x0000),  # (2+0j)*(2+0j)  = 4+0j
    (0xC000, 0x0000, 0x4000, 0x0000),  # (-1+0j)*(1+0j) = -1+0j
    (0x0000, 0x0000, 0x4000, 0x4000),  # (0+0j)*(1+1j)  = 0+0j
    (0x8000, 0x0000, 0x4000, 0x0000),  # NaR*(1+0j)     = NaR
]

all_rows = list(directed)
for _ in range(NUM_RANDOM):
    all_rows.append(tuple(random.getrandbits(N) for _ in range(4)))

with OUT_PATH.open("w") as f:
    for ar, ai, br, bi in all_rows:
        # Decode inputs to float
        v_ar = decode_posit16(ar)
        v_ai = decode_posit16(ai)
        v_br = decode_posit16(br)
        v_bi = decode_posit16(bi)

        # If any input is NaR, both outputs are NaR
        if any(math.isnan(x) for x in [v_ar, v_ai, v_br, v_bi]):
            ref_yr = 0x8000
            ref_yi = 0x8000
        else:
            # Exact complex multiplication in float64 then encode to posit16
            yr_float = v_ar * v_br - v_ai * v_bi
            yi_float = v_ar * v_bi + v_ai * v_br
            ref_yr   = encode_posit16(yr_float)
            ref_yi   = encode_posit16(yi_float)

        f.write(f"{ar:04X} {ai:04X} {br:04X} {bi:04X} {ref_yr:04X} {ref_yi:04X}\n")

print(f"Wrote {len(all_rows)} vectors to {OUT_PATH}")
print("First 8 directed tests:")
print(f"  {'ar':>4} {'ai':>4} {'br':>4} {'bi':>4}  {'ref_yr':>6} {'ref_yi':>6}")
for ar,ai,br,bi in directed:
    vr=decode_posit16(ar); vi=decode_posit16(ai)
    wr=decode_posit16(br); wi=decode_posit16(bi)
    if any(math.isnan(x) for x in [vr,vi,wr,wi]):
        ry,iy = 0x8000, 0x8000
    else:
        ry = encode_posit16(vr*wr - vi*wi)
        iy = encode_posit16(vr*wi + vi*wr)
    print(f"  {ar:04X} {ai:04X} {br:04X} {bi:04X}  {ry:04X}   {iy:04X}")


    
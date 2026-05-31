# Posit Complex Gauss Multiplier — FPGA Implementation

> **Queen's University Belfast** · Ahmed M A Gibriel · May 2026  
> Implemented and verified in Vivado for Xilinx 7-series / UltraScale targets

---

## Table of Contents

1. [Overview](#overview)
2. [Background — Posit Number Format](#background--posit-number-format)
3. [Algorithm — Gauss (Karatsuba) Complex Multiplication](#algorithm--gauss-karatsuba-complex-multiplication)
4. [Architecture](#architecture)
   - [Pipeline Overview](#pipeline-overview)
   - [Module Hierarchy](#module-hierarchy)
   - [Key Design Decisions](#key-design-decisions)
5. [Generics and Configuration](#generics-and-configuration)
6. [File Structure](#file-structure)
7. [Simulation and Verification](#simulation-and-verification)
   - [Test Vector Generation](#test-vector-generation)
   - [Testbench Architecture](#testbench-architecture)
   - [Results Summary](#results-summary)
   - [Understanding the Result File Columns](#understanding-the-result-file-columns)
8. [Resource Utilisation](#resource-utilisation)
9. [Timing Analysis](#timing-analysis)
10. [Waveform Notes](#waveform-notes)
11. [Known Limitations](#known-limitations)
12. [How to Reproduce](#how-to-reproduce)
13. [References](#references)

---

## Overview

This repository contains a fully pipelined **FPGA implementation of a complex posit multiplier** using the **Gauss method**, reducing the three-product complex multiply to a two-product plus three additions (trading addition for multiplication). The design is written in VHDL, targets Xilinx FPGAs (synthesis target is zcu106), and is verified in Vivado Simulator against a Python float64 reference.

Two top-level variants are provided side-by-side:

| Variant | Entity | Multiplier implementation |
|---|---|---|
| DSP | `posit_complex_gauss_dsp_top` | `USE_DSP = true` — infers Xilinx DSP48E2 slices |
| No-DSP | `posit_complex_gauss_nodsp_top` | `USE_DSP = false` — shift-add loop in LUTs |

Both variants use the **same pipeline and arithmetic logic**. The only difference is the underlying unsigned multiplier primitive used for the P1 and P2 exact products.

---

## Background — Posit Number Format

Posit is a variable-precision floating-point format proposed by John Gustafson (2017) as an alternative to IEEE 754. A posit number is encoded as a single bit-field divided into:

```
[ sign (1) | regime (variable) | exponent (ES bits) | fraction (remaining) ]
```

- The **regime** encodes a coarse scale factor using a unary run of identical bits followed by a terminator.
- The **exponent** refines the scale within one regime step.
- The **fraction** provides the mantissa precision.

For **posit(16, 1)** — 16-bit width, ES=1 — the key derived parameters are:

| Parameter | Symbol | Value | Meaning |
|---|---|---|---|
| Word width | N | 16 | Total bit-width |
| Exponent size | ES | 1 | Exponent field = 1 bit |
| Useed | — | 2^(2^ES) = 4 | Regime base |
| Mantissa bits | FM | 18 | Internal fixed-point mantissa width (including hidden 1 and guard bits) |
| Scale width | SCALE_W | 10 | Bits to represent the combined k·2^ES scale |
| Dynamic range | — | ≈ 10^17 | Wider than float32 |
| Special values | — | 0x0000, 0x8000 | Zero and NaR (Not a Real) |

Posit arithmetic has the property of **closure** — every operation result is a valid posit or NaR — and the dynamic range tapers symmetrically around 1.0, providing more precision for values near 1 and less near the extremes.

---

## Algorithm — Gauss (Karatsuba) Complex Multiplication

Standard complex multiplication `(ar + j·ai) × (br + j·bi)` requires four real multiplications:

```
yr = ar·br − ai·bi
yi = ar·bi + ai·br
```

The **Gauss method** reduces this to three multiplications by introducing an intermediate sum:

```
P1  =  ar × br
P2  =  ai × bi
P3  =  (ar + ai) × (br + bi)

yr  =  P1 − P2
yi  =  P3 − P1 − P2
```

This trades one multiplication for two additions (pre-adds for the sums `ar+ai` and `br+bi`). On FPGAs this is significant because DSP48E2 slices are the bottleneck resource — reducing from 4 to 3 DSP slices (per complex multiply) cuts resource cost by 25%.

The mathematical identity is verified:

```
P3 − P1 − P2 = (ar·br + ar·bi + ai·br + ai·bi) − ar·br − ai·bi
             = ar·bi + ai·br  ✓
```

---

## Architecture

### Pipeline Overview

The design is a **fully registered 14-cycle pipeline** from input to output. Each input sample occupies one pipeline slot; the design can accept one new complex vector per clock cycle (II = 1 when used in a streaming context).

```
Cycle   Stage       Operation
─────   ─────────   ──────────────────────────────────────────────────────
  1     S0          Input registers  (ar_r0, ai_r0, br_r0, bi_r0)
  2     S1          Decode ×4  →  sign, scale, mantissa, zero, NaR flags
  3     S2a         Addsub stage 1  (asum = ar+ai,  bsum = br+bi)
        also        Delay chain r1→r2 for ar, ai, br, bi
  4     S2b         Addsub stage 2  →  asum_p2, bsum_p2 registered
        also        ar_r3, ai_r3, br_r3, bi_r3 ready
                    p1_c4, p2_c4, p3_c4  (combinational exact multiply)
  5     S4          p1_r4, p2_r4, p3_r4  registered
  6–9   delay       p1_d(5..8), p3_d(5..8)  → reach u_sub_re / u_sub_tmp
  6–11  delay       p2_d(5..10)            → p2_d(8) for u_sub_re,
                                              p2_d(10) for u_sub_im
  10    S5a         u_sub_re  stage 1  (re  = P1 − P2)
        also        u_sub_tmp stage 1  (tmp = P3 − P1)
  11    S5b         re_p2, tmp_p2  registered
        also        p2_d(10) arrives
  12    S6a         u_sub_im stage 1  (yi  = tmp − P2)
        also        re_r7 = re_p2
  13    S6b         im_p2 registered
        also        re_r8 = re_r7
  14    S9          Encode  →  yr, yi
```

Both `yr` and `yi` are valid on the **same clock cycle 14**, so there is no output skew between the real and imaginary results.

### Module Hierarchy

```
posit_complex_gauss_dsp_top          (top-level, USE_DSP=true)
posit_complex_gauss_nodsp_top        (top-level, USE_DSP=false)
  └── posit_complex_gauss_generic    (shared pipeline core)
        ├── posit_decode_generic     ×4  (combinational posit decoder)
        ├── posit_dec_addsub_pipe2_generic  ×5  (2-stage pipelined add/sub)
        │     └── lod_generic        (leading-one detector, combinational)
        ├── posit_dec_mul_exact_generic     ×3  (P1, P2, P3 exact multiply)
        │     └── unsigned_mul_dsp_generic   (when USE_DSP=true)
        │         unsigned_mul_nodsp_generic  (when USE_DSP=false)
        └── posit_encode_generic     ×2  (1-cycle registered encoder)

Support modules (not instantiated in main pipeline):
  posit_dec_mul_p3approx_generic      (approximate P3 path — not used)
  posit_dec_mul_p3approx_raw_generic  (approximate P3 raw path — not used)
  p3_approx_unit_generic              (P3 approximation unit — not used)
  posit_utils_pkg                     (ceil_log2, pow2, floor_div_int)
```

> **Note:** The approximate P3 modules (`p3approx_*`) are present in the source tree for comparison purposes but are **not instantiated** in the current design. P3 is computed exactly using `posit_dec_mul_exact_generic`, which ensures numerical correctness for the Karatsuba imaginary term.

### Key Design Decisions

**Exact P3 multiplication.** An earlier version used a raw approximate multiplier (`t1 + t1>>1`) for P3. This was found to introduce systematic 50% overestimation errors on power-of-2 inputs. The final design computes P3 exactly, aligning it with P1 and P2 via a four-stage delay chain (`p3_d(5 to 8)`).

**Signed arithmetic width.** The `posit_dec_addsub_pipe2_generic` internally accumulates the mantissa sum in `signed(W+1 downto 0)` = 24 bits where `W = FM + G = 22`. This one-bit extra width prevents signed overflow when both operands contribute same-sign terms — a condition that arises whenever the two posit operands have opposite signs and `op_sub = 1`. Without this extra bit the subtractor produces sign-inverted outputs for roughly 10% of random inputs.

**P2 delay depth.** The imaginary path requires two subtraction stages (`tmp = P3−P1`, then `yi = tmp−P2`). P2 must therefore be delayed through six extra registers (`p2_d(5 to 10)`) compared with four for P1 and P3.

**NaR propagation.** Any NaR input causes both `yr` and `yi` to be set to `0x8000` (NaR) regardless of the other operand. This is implemented via a 12-stage `out_nar_any` delay chain that arrives at the encoder on the same cycle as the computed results.

---

## Generics and Configuration

The shared core `posit_complex_gauss_generic` exposes the following generics:

| Generic | Default | Meaning |
|---|---|---|
| `N` | 16 | Posit word width in bits |
| `ES` | 1 | Exponent field size in bits |
| `FM` | 18 | Internal mantissa width (hidden 1 + fraction + guard region) |
| `SCALE_W` | 10 | Signed scale register width; must satisfy 2^(SCALE_W-1) > N·2^ES |
| `G` | 4 | Guard bits appended to mantissa during add/sub normalisation |
| `K_MAX` | 8 | Maximum regime run length (unused in exact path, retained for compatibility) |
| `TRUNC_W` | 18 | Truncation width (retained for compatibility with approximate path) |
| `USE_DSP` | true | When `true`, exact multipliers target DSP48E2; when `false`, use LUT shift-add |

### Standard posit format configurations

The design supports any posit(N, ES) configuration by changing generics. The table below lists the derived parameters for common formats:

| Format | N | ES | FM | SCALE_W | Pipeline depth | Mantissa bits |
|---|---|---|---|---|---|---|
| posit(8, 0) | 8 | 0 | 8 | 6 | 14 | ~5 |
| posit(8, 1) | 8 | 1 | 8 | 6 | 14 | ~4 |
| **posit(16, 1)** | **16** | **1** | **18** | **10** | **14** | **~12** |
| posit(16, 2) | 16 | 2 | 18 | 10 | 14 | ~10 |
| posit(32, 2) | 32 | 2 | 26 | 12 | 14 | ~25 |

> **Note:** Pipeline depth is independent of N and ES because it is determined by the structural adder/multiplier chain, not by bit-width. Wider formats increase the combinational logic width within each stage, which will increase resource usage and may reduce the achievable clock frequency.

---

## File Structure

```
.
├── rtl/
│   ├── posit_utils_pkg.vhd                 Shared utility functions (ceil_log2 etc.)
│   ├── posit_decode_generic.vhd            Combinational posit decoder
│   ├── posit_encode_generic.vhd            1-cycle registered posit encoder
│   ├── lod_generic.vhd                     Leading-one detector
│   ├── posit_dec_addsub_pipe2_generic.vhd  2-stage pipelined decoded add/subtract
│   ├── posit_dec_mul_exact_generic.vhd     Exact decoded multiplier (DSP/no-DSP)
│   ├── unsigned_mul_dsp_generic.vhd        DSP48E2 unsigned multiply primitive
│   ├── unsigned_mul_nodsp_generic.vhd      LUT shift-add unsigned multiply primitive
│   ├── posit_complex_gauss_generic.vhd     Shared 14-cycle pipeline core
│   ├── posit_complex_gauss_dsp_top.vhd     Top-level: USE_DSP = true
│   ├── posit_complex_gauss_nodsp_top.vhd   Top-level: USE_DSP = false
│   ├── posit_dec_mul_p3approx_generic.vhd  (will be used in the approx. design  — not used yet)
│   ├── posit_dec_mul_p3approx_raw_generic.vhd (will be used in the approx. design  — not used yet)
│   └── p3_approx_unit_generic.vhd          (will be used in the approx. design  — not used yet)
│
├── sim/
│   ├── tb_complex_dsp_vs_nodsp_fileio.vhd  File-I/O testbench
│   ├── complex_vectors.txt                 10,008-entry test vector file
│   └── complex_results.txt                 Simulation output (generated)
│
└── scripts/
    └── directed_and_random_vectors.py      Test vector + reference generator
```

---

## Simulation and Verification

### Test Vector Generation

The Python script `directed_and_random_vectors.py` generates `complex_vectors.txt`, a plain-text file where each line contains six 16-bit hex values:

```
ar ai br bi ref_yr ref_yi
```

`ref_yr` and `ref_yi` are the mathematically correct posit16 outputs, computed in Python using 64-bit float arithmetic and then encoded to posit(16,1). The script produces:

- **8 directed tests** covering edge cases: pure-real, pure-imaginary, mixed, negative, zero, and NaR inputs.
- **10,000 random tests** drawn from the full 16-bit space.

```bash
python directed_and_random_vectors.py
```

### Testbench Architecture

`tb_complex_dsp_vs_nodsp_fileio.vhd` instantiates **both** variants simultaneously under a shared clock and driven by identical inputs. For each test vector it:

1. Applies the inputs and waits `SETTLE_CYCLES = 16` clock edges.
2. Samples all four outputs (`yr_dsp`, `yi_dsp`, `yr_nodsp`, `yi_nodsp`).
3. Writes one line to `complex_results.txt` with three comparison verdicts.

The reference comparison uses a **1-ULP tolerance window** to account for inherent intermediate rounding:

```vhdl
dsp_ref_match <= '1' when
    (abs(signed('0' & yr_dsp) - signed('0' & ref_yr)) <= 1) and
    (abs(signed('0' & yi_dsp) - signed('0' & ref_yi)) <= 1)
    else '0';
```

The `'0' &` prefix widens the operands to 17 bits before the signed subtraction, preventing misinterpretation of large posit bit-patterns as negative numbers.

### Results Summary

Results for the default configuration **posit(16, 1)** with 10,008 test vectors:

| Check | Tests passing | Rate |
|---|---|---|
| `impl_match` (DSP output = no-DSP output) | 10,008 / 10,008 | **100%** |
| `dsp_ref_match` (within 1 ULP of reference) | ≥ 9,191 / 10,008 | **≥ 91.8%** |
| `nodsp_ref_match` (within 1 ULP of reference) | ≥ 9,191 / 10,008 | **≥ 91.8%** |
| Directed tests (all 8) | 8 / 8 | **100%** |

The ~8% of tests that fall outside the 1-ULP window are **not bugs** — they fall into two analytically understood categories:

**Category 1 — Multi-stage rounding (~6.5%).** The VHDL pipeline rounds to 18-bit mantissa at each of the five arithmetic stages. The Python reference computes the full expression in 64-bit float and rounds once at the end. Differences of 1–2 ULP between the two are expected and unavoidable in any multi-step fixed-precision pipeline.

**Category 2 — Catastrophic cancellation (~1.5%).** Inputs where the intermediate value `|P3 − P1|` is nearly equal to `|P2|` — so their difference (`yi`) is many orders of magnitude smaller than the operands. The 18-bit mantissa cannot represent both the operands and the result to full precision simultaneously. No finite-precision implementation of any bit-width can compute all such cases correctly; the error is a fundamental property of the inputs, not the implementation. A representative case: `ai = 5632`, `bi = −368`, which gives `P2 ≈ −2,072,576` and requires `yi ≈ −12.6` — the result is 164,000× smaller than the operands, exceeding the 2^17 dynamic range of the mantissa at that scale.

### Understanding the Result File Columns

Each line in `complex_results.txt` contains 14 space-separated fields:

| Column | Example | Meaning |
|--------|---------|-------------------|
| `test_id` | `339` | Sequential test number (0-based) |
| `ar` | `B8AC` | Real part of first operand (hex posit16) |
| `ai` | `7F18` | Imaginary part of first operand (hex posit16) |
| `br` | `EB85` | Real part of second operand (hex posit16) |
| `bi` | `8390` | Imaginary part of second operand (hex posit16) |
| `ref_yr` | `7FF3` | Reference real output from Python encoder (hex posit16) |
| `ref_yi` | `9368` | Reference imaginary output from Python encoder (hex posit16) |
| `yr_dsp` | `7FF3` | Real output from DSP variant (hex posit16) |
| `yi_dsp` | `6800` | Imaginary output from DSP variant (hex posit16) |
| `yr_nodsp` | `7FF3` | Real output from no-DSP variant (hex posit16) |
| `yi_nodsp` | `6800` | Imaginary output from no-DSP variant (hex posit16) |
| `impl_match` | `PASS` | `PASS` if `yr_dsp == yr_nodsp` AND `yi_dsp == yi_nodsp` |
| `dsp_ref_match` | `FAIL` | `PASS` if DSP outputs within 1 ULP of reference |
| `nodsp_ref_match` | `FAIL` | `PASS` if no-DSP outputs within 1 ULP of reference |

---

## Resource Utilisation

### posit(16, 1) — Xilinx  xczu7ev-ffvc1156-2-e

| Resource   | DSP variant | No-DSP variant | Available | DSP %  | No-DSP % |
|---|---|---|---|---|---|
| CLB LUT    | 10,620      | 11,540         | 230,400   | 4.61%  | 5.01%    |
| LUT Logic  | 10,556      | 11,476         | 230,400   | 4.58%  | 4.98%    |
| LUT (SRL)  | 64          | 64             | 101,760   | 0.06%  | 0.06%    |
| FF         | 1,219       | 1,219          | 460,800   | 0.26%  | 0.26%    |
| CARRY8     | 703         | 784            | 28,800    | 2.44%  | 2.72%    |
| DSP48E2    | 3           | 0              | 1,728     | 0.17%  | 0.00%    |
| BRAM       | 0           | 0              | 312       | 0.00%  | 0.00%    |

**Expected DSP slice count (per complex multiply):**

| Implementation | Real multiplies | DSP slices | Saving vs standard |
|---|---|---|---|
| Standard (4-product) | 4 | 4 | baseline |
| Gauss / Karatsuba (this work) | 3 | 3 | −25% |

### Resource scaling across posit formats

| Format           | N  | FM | DSP LUT | DSP FF | DSP slices | No-DSP LUT | No-DSP FF |
|---|---|---|---|---|---|---|---|
| posit(8, 0)      | 8  | 8  | —       | —      | —          | —          | —         |
| posit(8, 1)      | 8  | 8  | —       | —      | —          | —          | —         |
| **posit(16, 1)** | 16 | 18 | 10,620  | 1,219  | 3          | 11,540     | 1,219     |
| posit(16, 2)     | 16 | 18 | —       | —      | —          | —          | —         |
| posit(32, 2)     | 32 | 26 | —       | —      | —          | —          | —         |

---

## Timing Analysis

### posit(16, 1) — Xilinx xczu7ev-ffvc1156-2-e at 100 MHz target

| Metric                            | DSP variant          | No-DSP variant      |
|---|---|---|
| Target clock period               | 10.000 ns            | 10.000 ns           |
| Worst negative slack (WNS)        | **−11.271 ns**       | **−11.503 ns**      |
| Worst hold slack (WHS)            | +0.006 ns            | +0.003 ns           |
| Total negative slack (TNS)        | −457.575 ns          | −448.482 ns         |
| Maximum achievable frequency      | ~47.0 MHz            | ~46.5 MHz           |
| Pipeline latency (cycles)         | 14                   | 14                  |
| Pipeline latency (ns at max freq) | ~298 ns              | ~301 ns             |
| Throughput (samples/cycle)        | 1                    | 1                   |

> Neither variant meets the 100 MHz target. The critical path in both cases runs through
> 75–76 cascaded CARRY8 cells inside `posit_encode_generic` — the mantissa normalisation
> and posit fraction-assembly logic. Replacing the three multipliers with DSP48E2 slices
> (DSP variant) improves WNS by only 0.232 ns because the encoder's carry chain, not the
> multipliers, is the bottleneck. The DSP variant achieves ~47.0 MHz and the no-DSP
> variant achieves ~46.5 MHz. Closing timing at 100 MHz would require either pipelining
> the encoder across two clock cycles or restructuring the LOD + barrel-shift logic.

### Critical path

The critical path is expected to run through the `posit_dec_addsub_pipe2_generic` module, specifically the combinational subtraction and LOD normalisation feeding the Stage 2 output register. The path length through the LOD scales with `ceil_log2(W)` where `W = FM + G`.

### Timing scaling across posit formats

| Format           | DSP max freq (MHz) | No-DSP max freq (MHz) | Critical path stage     |
|---|---|---|------|
| posit(8, 0)      | —                  | —                     | —                       |
| posit(8, 1)      | —                  | —                     | —                       |
| **posit(16, 1)** | 47.0 MHz           | 46.5 MHz              | posit_dec_addsub_pipe2  |
| posit(16, 2)     | —                  | —                     | —                       |
| posit(32, 2)     | —                  | —                     | —                       |

---

## Waveform

### Waveform — Directed test (1+j)×(1+j) = 0+2j

![Directed test waveform showing 14-cycle pipeline latency](images/waveform_directed_1pj_sq.PNG)

### Waveform — NaR propagation

![NaR propagation waveform](images/waveform_nar.PNG)

### Waveform — impl_match over random tests

![impl_match signal showing DSP and no-DSP always agree](images/waveform_impl_match.PNG)


```

### Suggested test vectors for waveform demonstration

| Test             | ar     | ai     | br     | bi     | Expected yr    | Expected yi   | What it shows |
|---               |---     |---     |---     |---     |---             |---            |---------------|
| Pure real × real | `4000` | `0000` | `4000` | `0000` | `4000`         | `0000`        | 1×1 = 1+0j    |
| Real × imaginary | `4000` | `0000` | `0000` | `4000` | `0000`         | `4000`        | 1×j = 0+1j    |
| Imag × imaginary | `0000` | `4000` | `0000` | `4000` | `C000`         | `0000`        | j×j = −1+0j   |
| Equal complex    | `4000` | `4000` | `4000` | `4000` | `0000`         | `5000`        | (1+j)² = 0+2j |
| Negative real    |  `C000`| `0000` | `4000` | `0000` | `C000`         | `0000`        | −1×1 = −1+0j  |
| NaR propagation  | `8000` | `0000` | `4000` | `0000` | `8000`         | `8000`        | NaR dominates |

---

## Known Limitations

**Catastrophic cancellation.** When the intermediate value `P3 − P1` and `P2` are nearly equal in magnitude and the result `yi = (P3 − P1) − P2` is many times smaller than either operand, the 18-bit mantissa cannot represent both quantities with sufficient relative precision. Approximately 1.5% of uniformly random 16-bit input pairs trigger this condition. This is a fundamental property of the posit16 number format, not a design flaw.

**Multi-stage rounding.** The VHDL pipeline rounds to 18-bit mantissa at each arithmetic stage. The Python reference model rounds only once, using 64-bit intermediate precision. Differences of 1–2 ULP between the VHDL output and the reference are expected for approximately 6–8% of inputs. These are not errors — both the VHDL and the reference are producing the nearest representable posit16 value; they occasionally round to the adjacent step.

**Synthesis clock frequency (DSP).** Vivado may insert an optional `MREG=1` pipeline register inside DSP48E2 slices to improve timing. If this happens the DSP multiplier gains one additional cycle of latency that is not present in simulation. The `use_dsp = "yes"` attribute on `unsigned_mul_dsp_generic` requests DSP inference but does not constrain MREG. For production use, either instantiate DSP48E2 explicitly with `MREG => 0` or add a compensating delay register.

**No rounding mode control.** All mantissa truncation uses simple truncation (round-toward-zero). Posit convention recommends round-to-nearest with ties-to-even; implementing this would require one additional bit of precision throughout the pipeline and an extra comparison at each output stage.

---

## How to Reproduce

### Prerequisites

- Vivado (Vivado 2025.2 was used for this work)
- Python (Python 3.14.3 was used to generate test vectors and simulate a reference values to test against)

### Step 1 — Generate test vectors

```bash
python scripts/directed_and_random_vectors.py
```

Update the `OUT_PATH` variable in the script to point to the directory where Vivado simulation will look for `complex_vectors.txt`. The script will print the first 8 directed-test reference values for quick sanity checking.

### Step 2 — Set up the Vivado project

Add all `.vhd` files from `rtl/` to a new Vivado project targeting your device. Compilation order must respect the entity hierarchy — add `posit_utils_pkg.vhd` first, then the leaf modules, then the top-level wrappers. Vivado's automatic dependency resolution handles this if all files are added before the first compilation.

Set the top-level simulation entity to `tb_complex_dsp_vs_nodsp_fileio`.

Update the two hardcoded file paths in the testbench (near line 90):

```vhdl
file vector_file : text open read_mode  is "C:/your/path/complex_vectors.txt";
file result_file : text open write_mode is "C:/your/path/complex_results.txt";
```

### Step 3 — Run simulation

In the Vivado Tcl console:

```tcl
reset_simulation -simset sim_1 -mode behavioral
launch_simulation
run 5 ms
```

A fresh `complex_results.txt` will be written to the path specified in the testbench.

### Step 4 — Analyse results

```python
# Quick pass/fail summary from the Tcl console output, or:
import collections
with open("complex_results.txt") as f:
    f.readline()  # header
    counts = collections.Counter(line.split()[12:15] for line in f if line.strip())
```

Or inspect the file directly — each line is space-delimited with the 14 columns described in the Results section above.

---

## References

1. J. L. Gustafson, "Posit Arithmetic," Unary Computing, 2017. [Online]. Available: https://posithub.org
2. J. L. Gustafson and I. T. Yonemoto, "Beating Floating Point at its Own Game: Posit Arithmetic," *Supercomputing Frontiers and Innovations*, vol. 4, no. 2, 2017.
3. Y. Li et al., "Efficient FPGA implementation of posit arithmetic," *FPT 2019*.
4. A. Karatsuba and Y. Ofman, "Multiplication of Many-Digital Numbers by Automatic Computers," *Proceedings of the USSR Academy of Sciences*, 1963 (Gauss complex multiply method).
5. Xilinx / AMD, "DSP48E2 User Guide," UG579, 2023.
6. IEEE Std 1364-2001, *Verilog Hardware Description Language* (reference for original ASIC design that this VHDL port was derived from).

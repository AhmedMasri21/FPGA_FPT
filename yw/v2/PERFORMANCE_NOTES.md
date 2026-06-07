# Clock-performance notes — complex POSIT Gauss multiplier (v2.0)

Goal: push Fmax of `posit_complex_gauss_dsp_top` above 300 MHz on a
ZCU106 (XCZU7EV-FFVC1156-2).

## Critical-path analysis (original RTL)

Ranked by how badly each limited Fmax:

1. **Exact multiplier `posit_dec_mul_exact_generic` — dominant.**
   Purely combinational: `unsigned_mul_dsp_generic` did `p <= a*b`
   with **no register on the DSP input or output**, and the 18×18
   product fed straight into the normalisation logic before the
   external `p1_r4` register. An unregistered DSP48 + downstream logic
   in one clock tops out ~150–200 MHz. Instantiated 3× (P1/P2/P3).

2. **`posit_dec_addsub_pipe2_generic` stage 2.** `abs()` → 22-bit
   leading-one detector (priority encoder) → barrel left-shift →
   register, all combinational. Used 5× (asum, bsum, re, tmp, im).

3. **`posit_decode_generic`.** Single combinational cone: negate →
   regime priority loop → variable mantissa shift.

## Changes applied (all three, v2.0)

Arithmetic is **bit-identical** to v1.0 everywhere; only register
placement moved. Each block's latency changed, and the top-level
alignment was re-derived from the new latencies.

| Block | v1.0 latency | v2.0 latency | What changed |
|-------|-------------|-------------|--------------|
| `posit_decode_generic` | comb (+1 ext reg) | 2 | Split: stage 1 = sign/zero/NaR + magnitude + regime; stage 2 = exponent + scale + mantissa assembly. |
| `unsigned_mul_dsp/nodsp_generic` | 0 (comb) | `MUL_LAT` (=3) | Pipelined into DSP AREG/MREG/PREG. |
| `posit_dec_mul_exact_generic` | 0 (comb) | `MUL_LAT+1` (=4) | Clocked; side-band delayed to match the multiply; normalisation gets its own output register. |
| `posit_dec_addsub_pipe2_generic` | 2 | 4 | Split into align/shift, signed-add, abs+LOD, normalise — each a short cone. raw_* tied inactive (unused approx-P3 path). |
| `posit_encode_generic` | 2 | 3 | Split: stage 1 = regime params, stage 2 = magnitude assembly (thermometer decode), stage 3 = sign/zero/NaR + 2's-complement. |

The redundant 4-deep `p1_d/p2_d/p3_d` chains (left over from the old
approximate-P3 path) were removed and replaced with the minimum
alignment delays. New **total core latency = 23 register stages**
(output appears 22 clocks after the input register). The full cycle
table is documented at the top of `posit_complex_gauss_generic.vhd`.

`tb_complex_dsp_vs_nodsp_fileio.vhd`: `SETTLE_CYCLES` 16 → 28.

## Verification done

All in Vivado 2024.1:

- **Analysis:** all 12 sources analyse clean (`xvhdl --2008`, exit 0).
- **Functional + alignment:** `tb_pipeline_align_check.vhd` (self-
  checking, no external files). It captures each vector's *settled*
  output (alignment-independent) as golden, then streams the vectors
  back-to-back and confirms a **single consistent latency** reproduces
  every golden value, and that the DSP and no-DSP cores agree on every
  cycle. Result: `consistent-latency count = 1` at 18, `DSP vs no-DSP
  mismatches = 0` → streaming pipeline correctly aligned.
- **Timing:** OOC synthesis for `xczu7ev-ffvc1156-2-e` with a 3.0 ns
  (333 MHz) constraint and retiming (`syn_check.tcl`); see
  `synth_timing.rpt` / `synth_util.rpt`.

### Measured Fmax progression (synthesis, XCZU7EV-2, 3.0 ns target)

| Stage | Change | WNS (ns) | Fmax (MHz) |
|-------|--------|---------:|-----------:|
| baseline | unregistered DSP multiply | — | ~150–200 (unpipelined DSP) |
| decoder + mul + add/sub(3) | pipeline decoder, DSP, split abs/LOD | −0.941 | 254 |
| + add/sub(4) | split align-shift from signed add | −0.178 | 315 |
| **+ encoder(3)** | **split regime params / mag assembly** | **+0.071** | **341 (MET)** |

Final worst path: add/sub stage-1 align-shift (10 logic levels), met
with positive slack. **Timing meets at 333 MHz**, i.e. comfortably
above the 300 MHz goal with margin for place-and-route.

### Resources (OOC synthesis)

3 × DSP48E2 (one per multiplier P1/P2/P3), 3846 LUTs (1.7%),
2353 FFs (0.5%), 0 BRAM — on the ZU7EV.

> Synthesis WNS is optimistic; run full implementation
> (place-and-route) on the real design context to sign off the Fmax.
> The +0.071 ns synth slack at 333 MHz leaves headroom above 300 MHz.

## How to reproduce timing

```tcl
vivado -mode batch -source syn_check.tcl
```
Or in a project: add `timing_300mhz.xdc`, enable retiming
(`set_property STEPS.SYNTH_DESIGN.ARGS.RETIMING true [get_runs synth_1]`),
synthesise, then implement and check WNS on the `clk` domain. Synthesis
WNS is optimistic; confirm with place-and-route for the signed-off Fmax.

## Further headroom if needed

- Increase `MUL_LAT` to 4 (adds DSP A2REG) for even higher DSP Fmax.
- The add/sub stage-1 (align barrel-shift + 24-bit signed add) is the
  next cone if the target tightens further; it can be split similarly.

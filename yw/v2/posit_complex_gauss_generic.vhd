-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 2.1  (timing-closing rewrite)
--
-- Entity: posit_complex_gauss_generic
--
-- Purpose:
--   Generic complex POSIT multiplier using the Gauss method (three terms rather than computing four products, by trading with additions).
--
-- Computes:
--
--   (ar + j ai) × (br + j bi) = yr + j yi
--
-- Gauss form:
--
--   P1 = ar × br
--   P2 = ai × bi
--   P3 = (ar + ai)(br + bi)
--
--   yr = P1 - P2
--   yi = P3 - P1 - P2
--
-- Design style:
--   - ar, ai, br, bi are raw POSIT inputs.
--   - The values are decoded into sign/scale/mantissa.
--   - P1 and P2 are exact decoded multiplications.
--   - P3 is computed with the same exact multiplier (Gauss third term).
--   - Results are encoded back into raw POSIT.
--
-- Generic defaults (POSIT(16,1)): N=16, ES=1, FM=18, SCALE_W=10.
--
-- USE_DSP:  true  -> exact multipliers infer DSP slices.
--           false -> exact multipliers use no-DSP shift-add.
-- MUL_LAT:  multiplier pipeline depth (DSP A/M/P regs), default 3.
--
-- ============================================================
-- v2.1 timing-closing changes (target > 300 MHz, e.g. ZCU106 / ZU7EV):
--   * Decoder is now a 2-cycle pipeline (was combinational).
--   * Exact multiplier is now pipelined (latency MUL_LAT+1) so the
--     multiply maps into the DSP slice registers (was unregistered).
--   * Add/sub is now a 4-cycle pipeline (was 2): align/shift, add,
--     abs+LOD, normalise — each a short cone.
--   The arithmetic is unchanged; only register placement moved. The
--   alignment below is re-derived from the new block latencies.
--
-- PIPELINE CYCLE TABLE (cycle = register edges from raw input):
--   c0  ar/ai/br/bi (combinational primary inputs)
--   c1  *_r0                         input register
--   c3  *_dec                        decoder output (latency 2)
--   c3  out_nar_c                    NaR-of-any (combinational)
--   c7  asum/bsum                    pre-add (addsub latency 4)
--   c7  *_d7                         decoded operands aligned to pre-add
--   c11 p1_m/p2_m/p3_m               exact mul output (latency MUL_LAT+1=4)
--   c12 p1_d12/p3_d12/p2_d12         products aligned to subtractor
--   c16 re_p2/tmp_p2                 P1-P2 and P3-P1 (addsub latency 4)
--   c16 p2_d16                       P2 carried for imaginary sub
--   c20 im_p2                        tmp-P2 (addsub latency 4)
--   c20 re_d20                       real result aligned to imaginary
--   c20 nar_sr(17)                   NaR flag aligned to encoder input
--   c23 yr/yi                        encoder output (latency 3)
--   => TOTAL CORE LATENCY = 23 cycles (testbench SETTLE_CYCLES >= 23).
-- ============================================================




library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity posit_complex_gauss_generic is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10;
        G       : integer := 4;
        K_MAX   : integer := 8;
        TRUNC_W : integer := 18;
        USE_DSP : boolean := true;
        MUL_LAT : integer := 3
    );
    port (
        clk   : in  std_logic;
        rst_n : in  std_logic;

        ar : in  std_logic_vector(N-1 downto 0);
        ai : in  std_logic_vector(N-1 downto 0);
        br : in  std_logic_vector(N-1 downto 0);
        bi : in  std_logic_vector(N-1 downto 0);

        yr : out std_logic_vector(N-1 downto 0);
        yi : out std_logic_vector(N-1 downto 0)
    );
end entity;


architecture rtl of posit_complex_gauss_generic is

    -- Local record type for decoded POSIT values.
    --   s = sign, e = scale, m = mantissa magnitude,
    --   z = zero flag, n = NaR flag
    type dec_t is record
        s : std_logic;
        e : signed(SCALE_W-1 downto 0);
        m : unsigned(FM-1 downto 0);
        z : std_logic;
        n : std_logic;
    end record;

    -- function used for reset to defaults
    function dec_zero return dec_t is
        variable r : dec_t;
    begin
        r.s := '0';
        r.e := (others => '0');
        r.m := (others => '0');
        r.z := '1';
        r.n := '0';
        return r;
    end function;

    -- NaR shift-register depth: from out_nar_c (c3) to encoder input (c20).
    constant NAR_DEPTH : integer := 17;

    -- ============================================================
    -- c1: input registers
    -- ============================================================
    signal ar_r0 : std_logic_vector(N-1 downto 0);
    signal ai_r0 : std_logic_vector(N-1 downto 0);
    signal br_r0 : std_logic_vector(N-1 downto 0);
    signal bi_r0 : std_logic_vector(N-1 downto 0);

    -- ============================================================
    -- c3: decoded (registered) operands from the 2-stage decoder
    -- ============================================================
    signal ar_dec : dec_t;
    signal ai_dec : dec_t;
    signal br_dec : dec_t;
    signal bi_dec : dec_t;

    signal out_nar_c : std_logic;                      -- c3, combinational

    -- ============================================================
    -- c7: pre-adds for the Gauss third term
    -- ============================================================
    signal asum : dec_t;
    signal bsum : dec_t;

    -- ============================================================
    -- c4..c7: decoded operands delayed to align with the pre-adds
    -- ============================================================
    signal ar_d4, ar_d5, ar_d6, ar_d7 : dec_t;
    signal ai_d4, ai_d5, ai_d6, ai_d7 : dec_t;
    signal br_d4, br_d5, br_d6, br_d7 : dec_t;
    signal bi_d4, bi_d5, bi_d6, bi_d7 : dec_t;

    -- ============================================================
    -- c11: pipelined exact multiplier outputs (latency MUL_LAT+1)
    -- ============================================================
    signal p1_m : dec_t;
    signal p2_m : dec_t;
    signal p3_m : dec_t;

    -- ============================================================
    -- c12/c16: products aligned to the subtractors.
    --   p*_d12 feed the real (P1-P2) and temporary (P3-P1) subs.
    --   p2 is carried to c16 for the imaginary sub (im = tmp - P2),
    --   because tmp arrives four cycles after the subs start.
    -- ============================================================
    signal p1_d12 : dec_t;
    signal p3_d12 : dec_t;
    signal p2_d12 : dec_t;
    signal p2_d13 : dec_t;
    signal p2_d14 : dec_t;
    signal p2_d15 : dec_t;
    signal p2_d16 : dec_t;

    -- ============================================================
    -- c16: real and temporary subtraction outputs
    --   re  = P1 - P2 ;  tmp = P3 - P1
    -- ============================================================
    signal re_p2  : dec_t;
    signal tmp_p2 : dec_t;

    -- c20: imaginary output subtraction  im = tmp - P2
    signal im_p2 : dec_t;

    -- c17..c20: real result delayed to align with imaginary result
    signal re_d17 : dec_t;
    signal re_d18 : dec_t;
    signal re_d19 : dec_t;
    signal re_d20 : dec_t;

    -- NaR shift register: nar_sr(i) valid at cycle c3+i; nar_sr(17) @ c20
    signal nar_sr : std_logic_vector(1 to NAR_DEPTH) := (others => '0');

    -- ============================================================
    -- c20: encoder special-case flags
    -- ============================================================
    signal yr_zero_c : std_logic;
    signal yi_zero_c : std_logic;
    signal yr_nar_c  : std_logic;
    signal yi_nar_c  : std_logic;

begin

    -- ============================================================
    -- c1: Register raw inputs (clean synchronous input boundary).
    -- ============================================================
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            ar_r0 <= (others => '0');
            ai_r0 <= (others => '0');
            br_r0 <= (others => '0');
            bi_r0 <= (others => '0');
        elsif rising_edge(clk) then
            ar_r0 <= ar;
            ai_r0 <= ai;
            br_r0 <= br;
            bi_r0 <= bi;
        end if;
    end process;

    -- ============================================================
    -- c3: Decode ar, ai, br, bi (2-stage pipelined decoder; the
    -- outputs are already registered, so no external decode register
    -- is needed).
    -- ============================================================
    u_dec_ar : entity work.posit_decode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk => clk, rst_n => rst_n,
            p        => ar_r0,
            sign     => ar_dec.s,
            scale    => ar_dec.e,
            mant_mag => ar_dec.m,
            is_zero  => ar_dec.z,
            is_nar   => ar_dec.n
        );

    u_dec_ai : entity work.posit_decode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk => clk, rst_n => rst_n,
            p        => ai_r0,
            sign     => ai_dec.s,
            scale    => ai_dec.e,
            mant_mag => ai_dec.m,
            is_zero  => ai_dec.z,
            is_nar   => ai_dec.n
        );

    u_dec_br : entity work.posit_decode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk => clk, rst_n => rst_n,
            p        => br_r0,
            sign     => br_dec.s,
            scale    => br_dec.e,
            mant_mag => br_dec.m,
            is_zero  => br_dec.z,
            is_nar   => br_dec.n
        );

    u_dec_bi : entity work.posit_decode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk => clk, rst_n => rst_n,
            p        => bi_r0,
            sign     => bi_dec.s,
            scale    => bi_dec.e,
            mant_mag => bi_dec.m,
            is_zero  => bi_dec.z,
            is_nar   => bi_dec.n
        );

    out_nar_c <= ar_dec.n or ai_dec.n or br_dec.n or bi_dec.n;

    -- ============================================================
    -- c7: Pre-adds for Gauss P3 (asum = ar+ai, bsum = br+bi).
    -- 4-cycle pipelined add/sub modules.
    -- ============================================================
    u_add_asum : entity work.posit_dec_addsub_pipe2_generic
        generic map (FM => FM, SCALE_W => SCALE_W, G => G)
        port map (
            clk => clk, rst_n => rst_n,
            sa => ar_dec.s, ea => ar_dec.e, ma => ar_dec.m, za => ar_dec.z, na => ar_dec.n,
            sb => ai_dec.s, eb => ai_dec.e, mb => ai_dec.m, zb => ai_dec.z, nb => ai_dec.n,
            op_sub => '0',
            so => asum.s, eo => asum.e, mo => asum.m, zo => asum.z, no => asum.n,
            raw_valid => open, raw_sign => open, raw_e_base => open, raw_mag => open
        );

    u_add_bsum : entity work.posit_dec_addsub_pipe2_generic
        generic map (FM => FM, SCALE_W => SCALE_W, G => G)
        port map (
            clk => clk, rst_n => rst_n,
            sa => br_dec.s, ea => br_dec.e, ma => br_dec.m, za => br_dec.z, na => br_dec.n,
            sb => bi_dec.s, eb => bi_dec.e, mb => bi_dec.m, zb => bi_dec.z, nb => bi_dec.n,
            op_sub => '0',
            so => bsum.s, eo => bsum.e, mo => bsum.m, zo => bsum.z, no => bsum.n,
            raw_valid => open, raw_sign => open, raw_e_base => open, raw_mag => open
        );

    -- ============================================================
    -- c4..c7: delay decoded operands by 4 cycles to align with the
    -- pre-adds, and advance the NaR shift register.
    -- ============================================================
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            ar_d4 <= dec_zero; ar_d5 <= dec_zero; ar_d6 <= dec_zero; ar_d7 <= dec_zero;
            ai_d4 <= dec_zero; ai_d5 <= dec_zero; ai_d6 <= dec_zero; ai_d7 <= dec_zero;
            br_d4 <= dec_zero; br_d5 <= dec_zero; br_d6 <= dec_zero; br_d7 <= dec_zero;
            bi_d4 <= dec_zero; bi_d5 <= dec_zero; bi_d6 <= dec_zero; bi_d7 <= dec_zero;
            nar_sr <= (others => '0');
        elsif rising_edge(clk) then
            ar_d4 <= ar_dec; ar_d5 <= ar_d4; ar_d6 <= ar_d5; ar_d7 <= ar_d6;
            ai_d4 <= ai_dec; ai_d5 <= ai_d4; ai_d6 <= ai_d5; ai_d7 <= ai_d6;
            br_d4 <= br_dec; br_d5 <= br_d4; br_d6 <= br_d5; br_d7 <= br_d6;
            bi_d4 <= bi_dec; bi_d5 <= bi_d4; bi_d6 <= bi_d5; bi_d7 <= bi_d6;

            nar_sr(1) <= out_nar_c;
            for i in 2 to NAR_DEPTH loop
                nar_sr(i) <= nar_sr(i-1);
            end loop;
        end if;
    end process;

    -- ============================================================
    -- c11: Compute P1, P2, P3 with the pipelined exact multiplier.
    --   P1 = ar × br, P2 = ai × bi, P3 = (ar+ai)(br+bi)
    -- ============================================================
    u_mul_p1 : entity work.posit_dec_mul_exact_generic
        generic map (FM => FM, SCALE_W => SCALE_W, USE_DSP => USE_DSP, MUL_LAT => MUL_LAT)
        port map (
            clk => clk, rst_n => rst_n,
            sa => ar_d7.s, ea => ar_d7.e, ma => ar_d7.m, za => ar_d7.z, na => ar_d7.n,
            sb => br_d7.s, eb => br_d7.e, mb => br_d7.m, zb => br_d7.z, nb => br_d7.n,
            so => p1_m.s, eo => p1_m.e, mo => p1_m.m, zo => p1_m.z, no => p1_m.n
        );

    u_mul_p2 : entity work.posit_dec_mul_exact_generic
        generic map (FM => FM, SCALE_W => SCALE_W, USE_DSP => USE_DSP, MUL_LAT => MUL_LAT)
        port map (
            clk => clk, rst_n => rst_n,
            sa => ai_d7.s, ea => ai_d7.e, ma => ai_d7.m, za => ai_d7.z, na => ai_d7.n,
            sb => bi_d7.s, eb => bi_d7.e, mb => bi_d7.m, zb => bi_d7.z, nb => bi_d7.n,
            so => p2_m.s, eo => p2_m.e, mo => p2_m.m, zo => p2_m.z, no => p2_m.n
        );

    u_mul_p3 : entity work.posit_dec_mul_exact_generic
        generic map (FM => FM, SCALE_W => SCALE_W, USE_DSP => USE_DSP, MUL_LAT => MUL_LAT)
        port map (
            clk => clk, rst_n => rst_n,
            sa => asum.s, ea => asum.e, ma => asum.m, za => asum.z, na => asum.n,
            sb => bsum.s, eb => bsum.e, mb => bsum.m, zb => bsum.z, nb => bsum.n,
            so => p3_m.s, eo => p3_m.e, mo => p3_m.m, zo => p3_m.z, no => p3_m.n
        );

    -- ============================================================
    -- c12/c16: align products to the subtractors. P1/P2/P3 share the
    -- same multiplier latency so they stay mutually aligned; P2 is
    -- carried four further cycles for the imaginary subtraction.
    -- ============================================================
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            p1_d12 <= dec_zero;
            p3_d12 <= dec_zero;
            p2_d12 <= dec_zero;
            p2_d13 <= dec_zero;
            p2_d14 <= dec_zero;
            p2_d15 <= dec_zero;
            p2_d16 <= dec_zero;
        elsif rising_edge(clk) then
            p1_d12 <= p1_m;
            p3_d12 <= p3_m;

            p2_d12 <= p2_m;
            p2_d13 <= p2_d12;
            p2_d14 <= p2_d13;
            p2_d15 <= p2_d14;
            p2_d16 <= p2_d15;
        end if;
    end process;

    -- ============================================================
    -- c16: real result (re = P1 - P2) and temporary (tmp = P3 - P1).
    -- ============================================================
    u_sub_re : entity work.posit_dec_addsub_pipe2_generic
        generic map (FM => FM, SCALE_W => SCALE_W, G => G)
        port map (
            clk => clk, rst_n => rst_n,
            sa => p1_d12.s, ea => p1_d12.e, ma => p1_d12.m, za => p1_d12.z, na => p1_d12.n,
            sb => p2_d12.s, eb => p2_d12.e, mb => p2_d12.m, zb => p2_d12.z, nb => p2_d12.n,
            op_sub => '1',
            so => re_p2.s, eo => re_p2.e, mo => re_p2.m, zo => re_p2.z, no => re_p2.n,
            raw_valid => open, raw_sign => open, raw_e_base => open, raw_mag => open
        );

    u_sub_tmp : entity work.posit_dec_addsub_pipe2_generic
        generic map (FM => FM, SCALE_W => SCALE_W, G => G)
        port map (
            clk => clk, rst_n => rst_n,
            sa => p3_d12.s, ea => p3_d12.e, ma => p3_d12.m, za => p3_d12.z, na => p3_d12.n,
            sb => p1_d12.s, eb => p1_d12.e, mb => p1_d12.m, zb => p1_d12.z, nb => p1_d12.n,
            op_sub => '1',
            so => tmp_p2.s, eo => tmp_p2.e, mo => tmp_p2.m, zo => tmp_p2.z, no => tmp_p2.n,
            raw_valid => open, raw_sign => open, raw_e_base => open, raw_mag => open
        );

    -- ============================================================
    -- c20: imaginary result  im = tmp - P2.
    -- tmp arrives at c16; P2 is taken from p2_d16 (same cycle).
    -- ============================================================
    u_sub_im : entity work.posit_dec_addsub_pipe2_generic
        generic map (FM => FM, SCALE_W => SCALE_W, G => G)
        port map (
            clk => clk, rst_n => rst_n,
            sa => tmp_p2.s,  ea => tmp_p2.e,  ma => tmp_p2.m,  za => tmp_p2.z,  na => tmp_p2.n,
            sb => p2_d16.s,  eb => p2_d16.e,  mb => p2_d16.m,  zb => p2_d16.z,  nb => p2_d16.n,
            op_sub => '1',
            so => im_p2.s, eo => im_p2.e, mo => im_p2.m, zo => im_p2.z, no => im_p2.n,
            raw_valid => open, raw_sign => open, raw_e_base => open, raw_mag => open
        );

    -- ============================================================
    -- c17..c20: delay the real result by four cycles to align with
    -- the imaginary result.
    -- ============================================================
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            re_d17 <= dec_zero;
            re_d18 <= dec_zero;
            re_d19 <= dec_zero;
            re_d20 <= dec_zero;
        elsif rising_edge(clk) then
            re_d17 <= re_p2;
            re_d18 <= re_d17;
            re_d19 <= re_d18;
            re_d20 <= re_d19;
        end if;
    end process;

    -- ============================================================
    -- c20 -> c22: Encode final real and imaginary results.
    -- If any original input was NaR, both outputs become NaR.
    -- ============================================================
    yr_zero_c <= re_d20.z;
    yi_zero_c <= im_p2.z;

    yr_nar_c <= nar_sr(NAR_DEPTH) or re_d20.n;
    yi_nar_c <= nar_sr(NAR_DEPTH) or im_p2.n;

    u_enc_r : entity work.posit_encode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk      => clk,
            rst_n    => rst_n,
            sign     => re_d20.s,
            scale    => re_d20.e,
            mant_mag => re_d20.m,
            is_zero  => yr_zero_c,
            is_nar   => yr_nar_c,
            p        => yr
        );

    u_enc_i : entity work.posit_encode_generic
        generic map (N => N, ES => ES, FM => FM, SCALE_W => SCALE_W)
        port map (
            clk      => clk,
            rst_n    => rst_n,
            sign     => im_p2.s,
            scale    => im_p2.e,
            mant_mag => im_p2.m,
            is_zero  => yi_zero_c,
            is_nar   => yi_nar_c,
            p        => yi
        );

end architecture;

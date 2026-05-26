-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 21/05/2026
-- Version: 1.0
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
--   - P3 is approximate using the raw pre-add outputs.
--   - Results are encoded back into raw POSIT.
--

-- Generic defaults:
-- default format is POSIT(16,1):
--   N       = 16
--   ES      = 1
--   FM      = 18
--   SCALE_W = 10
--

--
-- USE_DSP:
--   true  -> P1/P2 exact multipliers use DSP-friendly multiply
--   false -> P1/P2 exact multipliers use no-DSP shift-add multiply
--
-- Important:
--   This top-level depends heavily on pipeline alignment.
--   The delay registers are included to align P1, P2, and P3
--   before the final subtractions.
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
        USE_DSP : boolean := true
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
    --
    -- A decoded value contains:
    --   s = sign
    --   e = scale
    --   m = mantissa magnitude
    --   z = zero flag
    --   n = NaR flag


    type dec_t is record
        s : std_logic;
        e : signed(SCALE_W-1 downto 0);
        m : unsigned(FM-1 downto 0);
        z : std_logic;
        n : std_logic;
    end record;

    type dec_array_t is array (natural range <>) of dec_t;


    -- Local record type for raw pre-add outputs.
    --
    -- These are produced by the decoded add/sub unit and are used
    -- by the raw approximate P3 multiplier.


    type raw_t is record
        valid  : std_logic;
        sign   : std_logic;
        e_base : signed(SCALE_W-1 downto 0);
        mag    : unsigned(FM+G downto 0);
    end record;

   --function used for reset to defaults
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

    -- ============================================================
    -- S0: input registers
    -- ============================================================

    signal ar_r0 : std_logic_vector(N-1 downto 0);
    signal ai_r0 : std_logic_vector(N-1 downto 0);
    signal br_r0 : std_logic_vector(N-1 downto 0);
    signal bi_r0 : std_logic_vector(N-1 downto 0);

    -- ============================================================
    -- S1: decoder combinational outputs and registered decoded values
    -- ============================================================

    signal ar_c1 : dec_t;
    signal ai_c1 : dec_t;
    signal br_c1 : dec_t;
    signal bi_c1 : dec_t;

    signal ar_r1 : dec_t;
    signal ai_r1 : dec_t;
    signal br_r1 : dec_t;
    signal bi_r1 : dec_t;

    signal out_nar_any_c1 : std_logic;
    signal out_nar_any_r1 : std_logic;

    -- ============================================================
    -- Pre-add outputs from ar+ai and br+bi
    -- These correspond to the original Verilog S2/S3 adders.
    -- ============================================================

    signal asum_p2 : dec_t;
    signal bsum_p2 : dec_t;

    signal raw_asum_p2 : raw_t;
    signal raw_bsum_p2 : raw_t;

    -- ============================================================
    -- Delay original decoded values by two cycles so that they
    -- align with the pre-add outputs.
    -- ============================================================

    signal ar_r2, ar_r3 : dec_t;
    signal ai_r2, ai_r3 : dec_t;
    signal br_r2, br_r3 : dec_t;
    signal bi_r2, bi_r3 : dec_t;

    signal out_nar_any_r2 : std_logic;
    signal out_nar_any_r3 : std_logic;

    -- ============================================================
    -- P1, P2, P3 combinational/pipeline outputs and S4 registers
    -- ============================================================

    signal p1_c4 : dec_t;
    signal p2_c4 : dec_t;
    signal p3_c4 : dec_t;

    signal p1_r4 : dec_t;
    signal p2_r4 : dec_t;
    signal p3_r4 : dec_t;

    signal out_nar_any_r4 : std_logic;

    -- ============================================================
    -- Extra delay registers for P1 and P2.
    --
    -- P3 approximate raw path has internal pipeline delay.
    -- P1/P2 must be delayed so subtraction uses matching samples.
    -- ============================================================

    signal p1_d : dec_array_t(5 to 8);
    signal p2_d : dec_array_t(5 to 10);

    signal out_nar_any_r5  : std_logic;
    signal out_nar_any_r6  : std_logic;
    signal out_nar_any_r7  : std_logic;
    signal out_nar_any_r8  : std_logic;
    signal out_nar_any_r9  : std_logic;
    signal out_nar_any_r10 : std_logic;

    -- ============================================================
    -- Real and temporary subtraction outputs
    --
    -- re  = P1 - P2
    -- tmp = P3 - P1
    -- ============================================================

    signal re_p2  : dec_t;
    signal tmp_p2 : dec_t;

    -- ============================================================
    -- Imaginary output subtraction
    --
    -- im = tmp - P2
    -- ============================================================

    signal im_p2 : dec_t;

    -- ============================================================
    -- Delay real result to align with imaginary result.
    -- ============================================================

    signal re_r7 : dec_t;
    signal re_r8 : dec_t;

    signal out_nar_any_r11 : std_logic;
    signal out_nar_any_r12 : std_logic;

    -- ============================================================
    -- Encoder special-case flags
    -- ============================================================

    signal yr_zero_c9 : std_logic;
    signal yi_zero_c9 : std_logic;
    signal yr_nar_c9  : std_logic;
    signal yi_nar_c9  : std_logic;

begin

    -- ============================================================
    -- S0: Register raw inputs.
    --
    -- This gives the design a clean synchronous input boundary.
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
    -- S1: Decode ar, ai, br, bi.
    --
    -- Each raw POSIT input is converted into:
    --   sign, scale, mantissa, zero flag, NaR flag
    -- ============================================================

    u_dec_ar : entity work.posit_decode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => ar_r0,
            sign     => ar_c1.s,
            scale    => ar_c1.e,
            mant_mag => ar_c1.m,
            is_zero  => ar_c1.z,
            is_nar   => ar_c1.n
        );

    u_dec_ai : entity work.posit_decode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => ai_r0,
            sign     => ai_c1.s,
            scale    => ai_c1.e,
            mant_mag => ai_c1.m,
            is_zero  => ai_c1.z,
            is_nar   => ai_c1.n
        );

    u_dec_br : entity work.posit_decode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => br_r0,
            sign     => br_c1.s,
            scale    => br_c1.e,
            mant_mag => br_c1.m,
            is_zero  => br_c1.z,
            is_nar   => br_c1.n
        );

    u_dec_bi : entity work.posit_decode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => bi_r0,
            sign     => bi_c1.s,
            scale    => bi_c1.e,
            mant_mag => bi_c1.m,
            is_zero  => bi_c1.z,
            is_nar   => bi_c1.n
        );

    out_nar_any_c1 <= ar_c1.n or ai_c1.n or br_c1.n or bi_c1.n;

    -- Register decoded values.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            ar_r1 <= dec_zero;
            ai_r1 <= dec_zero;
            br_r1 <= dec_zero;
            bi_r1 <= dec_zero;
            out_nar_any_r1 <= '0';

        elsif rising_edge(clk) then
            ar_r1 <= ar_c1;
            ai_r1 <= ai_c1;
            br_r1 <= br_c1;
            bi_r1 <= bi_c1;
            out_nar_any_r1 <= out_nar_any_c1;
        end if;
    end process;

    -- ============================================================
    -- S2/S3: Pre-adds for Gauss P3.
    --
    -- asum = ar + ai
    -- bsum = br + bi
    --
    -- These adders are 2-cycle pipelined modules.
    -- They also produce raw unnormalised outputs for the raw P3
    -- approximate multiplier.
    -- ============================================================

    u_add_asum : entity work.posit_dec_addsub_pipe2_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            sa => ar_r1.s,
            ea => ar_r1.e,
            ma => ar_r1.m,
            za => ar_r1.z,
            na => ar_r1.n,

            sb => ai_r1.s,
            eb => ai_r1.e,
            mb => ai_r1.m,
            zb => ai_r1.z,
            nb => ai_r1.n,

            op_sub => '0',

            so => asum_p2.s,
            eo => asum_p2.e,
            mo => asum_p2.m,
            zo => asum_p2.z,
            no => asum_p2.n,

            raw_valid  => raw_asum_p2.valid,
            raw_sign   => raw_asum_p2.sign,
            raw_e_base => raw_asum_p2.e_base,
            raw_mag    => raw_asum_p2.mag
        );

    u_add_bsum : entity work.posit_dec_addsub_pipe2_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            sa => br_r1.s,
            ea => br_r1.e,
            ma => br_r1.m,
            za => br_r1.z,
            na => br_r1.n,

            sb => bi_r1.s,
            eb => bi_r1.e,
            mb => bi_r1.m,
            zb => bi_r1.z,
            nb => bi_r1.n,

            op_sub => '0',

            so => bsum_p2.s,
            eo => bsum_p2.e,
            mo => bsum_p2.m,
            zo => bsum_p2.z,
            no => bsum_p2.n,

            raw_valid  => raw_bsum_p2.valid,
            raw_sign   => raw_bsum_p2.sign,
            raw_e_base => raw_bsum_p2.e_base,
            raw_mag    => raw_bsum_p2.mag
        );

    -- ============================================================
    -- Delay decoded operands by two cycles to align with pre-adds.
    -- ============================================================

    process(clk, rst_n)
    begin
        if rst_n = '0' then
            ar_r2 <= dec_zero;
            ai_r2 <= dec_zero;
            br_r2 <= dec_zero;
            bi_r2 <= dec_zero;

            ar_r3 <= dec_zero;
            ai_r3 <= dec_zero;
            br_r3 <= dec_zero;
            bi_r3 <= dec_zero;

            out_nar_any_r2 <= '0';
            out_nar_any_r3 <= '0';

        elsif rising_edge(clk) then
            ar_r2 <= ar_r1;
            ai_r2 <= ai_r1;
            br_r2 <= br_r1;
            bi_r2 <= bi_r1;
            out_nar_any_r2 <= out_nar_any_r1;

            ar_r3 <= ar_r2;
            ai_r3 <= ai_r2;
            br_r3 <= br_r2;
            bi_r3 <= bi_r2;
            out_nar_any_r3 <= out_nar_any_r2;
        end if;
    end process;

    -- ============================================================
    -- S4: Compute P1, P2, P3.
    --
    -- P1 = ar × br, exact
    -- P2 = ai × bi, exact
    -- P3 = (ar + ai)(br + bi), approximate raw
    --
    -- P1 and P2 use the selectable exact multiplier:
    --   USE_DSP true  -> DSP
    --   USE_DSP false -> no-DSP
    -- ============================================================

    u_mul_p1 : entity work.posit_dec_mul_exact_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            USE_DSP => USE_DSP
        )
        port map (
            sa => ar_r3.s,
            ea => ar_r3.e,
            ma => ar_r3.m,
            za => ar_r3.z,
            na => ar_r3.n,

            sb => br_r3.s,
            eb => br_r3.e,
            mb => br_r3.m,
            zb => br_r3.z,
            nb => br_r3.n,

            so => p1_c4.s,
            eo => p1_c4.e,
            mo => p1_c4.m,
            zo => p1_c4.z,
            no => p1_c4.n
        );

    u_mul_p2 : entity work.posit_dec_mul_exact_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            USE_DSP => USE_DSP
        )
        port map (
            sa => ai_r3.s,
            ea => ai_r3.e,
            ma => ai_r3.m,
            za => ai_r3.z,
            na => ai_r3.n,

            sb => bi_r3.s,
            eb => bi_r3.e,
            mb => bi_r3.m,
            zb => bi_r3.z,
            nb => bi_r3.n,

            so => p2_c4.s,
            eo => p2_c4.e,
            mo => p2_c4.m,
            zo => p2_c4.z,
            no => p2_c4.n
        );

    u_mul_p3 : entity work.posit_dec_mul_p3approx_raw_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G,
            K_MAX   => K_MAX
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            s1_valid   => raw_asum_p2.valid,
            s1_sign    => raw_asum_p2.sign,
            s1_e_base  => raw_asum_p2.e_base,
            s1_raw_mag => raw_asum_p2.mag,

            s2_valid   => raw_bsum_p2.valid,
            s2_sign    => raw_bsum_p2.sign,
            s2_e_base  => raw_bsum_p2.e_base,
            s2_raw_mag => raw_bsum_p2.mag,

            so => p3_c4.s,
            eo => p3_c4.e,
            mo => p3_c4.m,
            zo => p3_c4.z,
            no => p3_c4.n
        );

    -- Register P1, P2, P3.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            p1_r4 <= dec_zero;
            p2_r4 <= dec_zero;
            p3_r4 <= dec_zero;
            out_nar_any_r4 <= '0';

        elsif rising_edge(clk) then
            p1_r4 <= p1_c4;
            p2_r4 <= p2_c4;
            p3_r4 <= p3_c4;
            out_nar_any_r4 <= out_nar_any_r3;
        end if;
    end process;

    -- ============================================================
    -- Extra delay for exact P1/P2 to align with pipelined P3.
    --
    -- same as  the original (Yanjing's design) Verilog delay chain.
    --
    -- p1_d(8) is used for:
    --   real = P1 - P2
    --   tmp  = P3 - P1
    --
    -- p2_d(8) is used for real subtraction.
    -- p2_d(10) is used later for imaginary subtraction.
    -- ============================================================

    process(clk, rst_n)
    begin
        if rst_n = '0' then
            for i in p1_d'range loop
                p1_d(i) <= dec_zero;
            end loop;

            for i in p2_d'range loop
                p2_d(i) <= dec_zero;
            end loop;

            out_nar_any_r5  <= '0';
            out_nar_any_r6  <= '0';
            out_nar_any_r7  <= '0';
            out_nar_any_r8  <= '0';
            out_nar_any_r9  <= '0';
            out_nar_any_r10 <= '0';

        elsif rising_edge(clk) then
            p1_d(5) <= p1_r4;
            p1_d(6) <= p1_d(5);
            p1_d(7) <= p1_d(6);
            p1_d(8) <= p1_d(7);

            p2_d(5)  <= p2_r4;
            p2_d(6)  <= p2_d(5);
            p2_d(7)  <= p2_d(6);
            p2_d(8)  <= p2_d(7);
            p2_d(9)  <= p2_d(8);
            p2_d(10) <= p2_d(9);

            out_nar_any_r5  <= out_nar_any_r4;
            out_nar_any_r6  <= out_nar_any_r5;
            out_nar_any_r7  <= out_nar_any_r6;
            out_nar_any_r8  <= out_nar_any_r7;
            out_nar_any_r9  <= out_nar_any_r8;
            out_nar_any_r10 <= out_nar_any_r9;
        end if;
    end process;

    
    -- S5/S6: Real result and temporary imaginary value.
    --
    -- real:
    --   re = P1 - P2
    --
    -- temporary:
    --   tmp = P3 - P1
    --
    -- Both are 2-cycle pipelined add/sub operations.


    u_sub_re : entity work.posit_dec_addsub_pipe2_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            sa => p1_d(8).s,
            ea => p1_d(8).e,
            ma => p1_d(8).m,
            za => p1_d(8).z,
            na => p1_d(8).n,

            sb => p2_d(8).s,
            eb => p2_d(8).e,
            mb => p2_d(8).m,
            zb => p2_d(8).z,
            nb => p2_d(8).n,

            op_sub => '1',

            so => re_p2.s,
            eo => re_p2.e,
            mo => re_p2.m,
            zo => re_p2.z,
            no => re_p2.n,

            raw_valid  => open,
            raw_sign   => open,
            raw_e_base => open,
            raw_mag    => open
        );

    u_sub_tmp : entity work.posit_dec_addsub_pipe2_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            sa => p3_r4.s,
            ea => p3_r4.e,
            ma => p3_r4.m,
            za => p3_r4.z,
            na => p3_r4.n,

            sb => p1_d(8).s,
            eb => p1_d(8).e,
            mb => p1_d(8).m,
            zb => p1_d(8).z,
            nb => p1_d(8).n,

            op_sub => '1',

            so => tmp_p2.s,
            eo => tmp_p2.e,
            mo => tmp_p2.m,
            zo => tmp_p2.z,
            no => tmp_p2.n,

            raw_valid  => open,
            raw_sign   => open,
            raw_e_base => open,
            raw_mag    => open
        );


    -- S7/S8: Imaginary result.
    --
    -- yi = tmp - P2
    --
    -- tmp arrives two cycles after u_sub_tmp starts.
    -- Therefore P2 is taken from p2_d(10), delayed two extra
    -- cycles compared with p2_d(8).


    u_sub_im : entity work.posit_dec_addsub_pipe2_generic
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            sa => tmp_p2.s,
            ea => tmp_p2.e,
            ma => tmp_p2.m,
            za => tmp_p2.z,
            na => tmp_p2.n,

            sb => p2_d(10).s,
            eb => p2_d(10).e,
            mb => p2_d(10).m,
            zb => p2_d(10).z,
            nb => p2_d(10).n,

            op_sub => '1',

            so => im_p2.s,
            eo => im_p2.e,
            mo => im_p2.m,
            zo => im_p2.z,
            no => im_p2.n,

            raw_valid  => open,
            raw_sign   => open,
            raw_e_base => open,
            raw_mag    => open
        );

    -- ============================================================
    -- Delay real result by two cycles to align with imaginary result.
    -- ============================================================

    process(clk, rst_n)
    begin
        if rst_n = '0' then
            re_r7 <= dec_zero;
            re_r8 <= dec_zero;

            out_nar_any_r11 <= '0';
            out_nar_any_r12 <= '0';

        elsif rising_edge(clk) then
            re_r7 <= re_p2;
            re_r8 <= re_r7;

            out_nar_any_r11 <= out_nar_any_r10;
            out_nar_any_r12 <= out_nar_any_r11;
        end if;
    end process;


    -- S9: Encode final real and imaginary results.
    --
    -- If any original input was NaR, both outputs should become NaR.


    yr_zero_c9 <= re_r8.z;
    yi_zero_c9 <= im_p2.z;

    yr_nar_c9 <= out_nar_any_r12 or re_r8.n;
    yi_nar_c9 <= out_nar_any_r12 or im_p2.n;

    u_enc_r : entity work.posit_encode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            clk      => clk,
            rst_n    => rst_n,
            sign     => re_r8.s,
            scale    => re_r8.e,
            mant_mag => re_r8.m,
            is_zero  => yr_zero_c9,
            is_nar   => yr_nar_c9,
            p        => yr
        );

    u_enc_i : entity work.posit_encode_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            clk      => clk,
            rst_n    => rst_n,
            sign     => im_p2.s,
            scale    => im_p2.e,
            mant_mag => im_p2.m,
            is_zero  => yi_zero_c9,
            is_nar   => yi_nar_c9,
            p        => yi
        );

end architecture;
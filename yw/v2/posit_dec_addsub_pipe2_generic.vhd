-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 1.0
-- Description:

-- Entity: posit_dec_addsub_pipe2_generic
--
-- Purpose:
--   Adds or subtracts two decoded POSIT values.
--
-- Inputs:
--   A = sa, ea, ma, za, na
--   B = sb, eb, mb, zb, nb
--
-- op_sub:
--   0 => A + B
--   1 => A - B
--
-- Output:
--   decoded result so, eo, mo, zo, no
--
-- Extra raw outputs:
--   raw_valid
--   raw_sign
--   raw_e_base
--   raw_mag
--
-- These raw outputs are used by the approximate P3 multiplier path.
--=======================================================================
-- (ar + j ai)x(br + j bi) = (ar*br - ai*bi) + j(ar*bi + ai*br)
-- yr = ar*br - ai*bi
-- yi = ar*bi + ai*br
-- P1 = ar*br
-- P2 = ai*bi
-- P3 = (ar + ai) x (br + bi)
-- yr = P1 - P2
-- yi = P3 - P1 - P2
--=======================================================================
--
-- Default configuration:
--   FM      = 18
--   SCALE_W = 10
--   G       = 4 guard bits
--
-- Pipeline (v2.1 timing-closing rewrite, latency 4):
--   Stage 1: compare scales, select big/small, align (barrel-shift)
--   Stage 2: form signed operands, signed add/sub  -> sum_sig
--   Stage 3: absolute value + leading-one detect (register lod_k)
--   Stage 4: normalisation barrel-shift, output register
--
--   v2.0 split the old abs+LOD+shift cone (stages 3/4). v2.1 further
--   splits the align-barrel-shift (stage 1) from the wide signed add
--   (stage 2), which was the remaining > 3 ns path on XCZU7EV-2.
--   LATENCY rises to 4; the top-level alignment and the testbench
--   SETTLE_CYCLES are updated to match.
--
--   The raw_* outputs (for the unused approximate-P3 path) are tied
--   inactive here.
-- ============================================================




library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;



entity posit_dec_addsub_pipe2_generic is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10;
        G       : integer := 4
    );
    port (
        clk   : in  std_logic;
        rst_n : in  std_logic;

        sa : in  std_logic;
        ea : in  signed(SCALE_W-1 downto 0);
        ma : in  unsigned(FM-1 downto 0);
        za : in  std_logic;
        na : in  std_logic;

        sb : in  std_logic;
        eb : in  signed(SCALE_W-1 downto 0);
        mb : in  unsigned(FM-1 downto 0);
        zb : in  std_logic;
        nb : in  std_logic;

        op_sub : in std_logic;

        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic;

        raw_valid  : out std_logic;
        raw_sign   : out std_logic;
        raw_e_base : out signed(SCALE_W-1 downto 0);
        raw_mag    : out unsigned(FM+G downto 0)
    );
end entity;

architecture rtl of posit_dec_addsub_pipe2_generic is

    constant W   : integer := FM + G;
    constant K_W : integer := ceil_log2(W);

    -- ---- Stage 1 registered values (compare + align barrel-shift) ----
    signal bypass_r1    : std_logic := '0';
    signal no_r1        : std_logic := '0';
    signal zo_r1        : std_logic := '1';
    signal so_r1        : std_logic := '0';
    signal eo_r1        : signed(SCALE_W-1 downto 0) := (others => '0');
    signal mo_r1        : unsigned(FM-1 downto 0) := (others => '0');

    signal align_valid_r1 : std_logic := '0';
    signal big_ext_r1     : unsigned(W-1 downto 0) := (others => '0');
    signal sml_sh_r1      : unsigned(W-1 downto 0) := (others => '0');
    signal s_big_r1       : std_logic := '0';
    signal s_sml_r1       : std_logic := '0';
    signal e_big_r1       : signed(SCALE_W-1 downto 0) := (others => '0');

    -- ---- Stage 2 registered values (signed add) ----
    signal bypass_r2    : std_logic := '0';
    signal no_r2        : std_logic := '0';
    signal zo_r2        : std_logic := '1';
    signal so_r2        : std_logic := '0';
    signal eo_r2        : signed(SCALE_W-1 downto 0) := (others => '0');
    signal mo_r2        : unsigned(FM-1 downto 0) := (others => '0');

    signal sum_valid_r2 : std_logic := '0';
    signal sum_sig_r2   : signed(W + 1 downto 0) := (others => '0');
    signal e_base_r2    : signed(SCALE_W-1 downto 0) := (others => '0');

    -- ---- Stage 2 -> 3 combinational: absolute value + LOD ----
    signal sum_sign_s : std_logic;
    signal sum_abs_s  : unsigned(W+1 downto 0);
    signal mag_w_s    : unsigned(W-1 downto 0);
    signal lod_k_s    : unsigned(K_W-1 downto 0);
    signal lod_valid_s: std_logic;

    -- ---- Stage 3 registered values ----
    signal bypass_r3    : std_logic := '0';
    signal no_r3        : std_logic := '0';
    signal zo_r3        : std_logic := '1';
    signal so_r3        : std_logic := '0';
    signal eo_r3        : signed(SCALE_W-1 downto 0) := (others => '0');
    signal mo_r3        : unsigned(FM-1 downto 0) := (others => '0');

    signal sum_valid_r3 : std_logic := '0';
    signal sum_zero_r3  : std_logic := '0';
    signal sum_sign_r3  : std_logic := '0';
    signal sum_abs_r3   : unsigned(W+1 downto 0) := (others => '0');
    signal e_base_r3    : signed(SCALE_W-1 downto 0) := (others => '0');
    signal lod_k_r3     : unsigned(K_W-1 downto 0) := (others => '0');
    signal lod_valid_r3 : std_logic := '0';

begin

    -- ------------------------------------------------------------
    -- Stage 1: NaR/zero handling, scale compare, big/small select,
    -- mantissa alignment (the variable right-shift).
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable e_big_v   : signed(SCALE_W-1 downto 0);
        variable e_sml_v   : signed(SCALE_W-1 downto 0);
        variable m_big_v   : unsigned(FM-1 downto 0);
        variable m_sml_v   : unsigned(FM-1 downto 0);
        variable s_big_v   : std_logic;
        variable s_sml_v   : std_logic;
        variable diff_v    : integer;
        variable big_ext_v : unsigned(W-1 downto 0);
        variable sml_ext_v : unsigned(W-1 downto 0);
        variable sml_sh_v  : unsigned(W-1 downto 0);
    begin
        if rst_n = '0' then
            bypass_r1      <= '0';
            no_r1          <= '0';
            zo_r1          <= '1';
            so_r1          <= '0';
            eo_r1          <= (others => '0');
            mo_r1          <= (others => '0');
            align_valid_r1 <= '0';
            big_ext_r1     <= (others => '0');
            sml_sh_r1      <= (others => '0');
            s_big_r1       <= '0';
            s_sml_r1       <= '0';
            e_big_r1       <= (others => '0');

        elsif rising_edge(clk) then
            no_r1          <= '0';
            zo_r1          <= '1';
            so_r1          <= '0';
            eo_r1          <= (others => '0');
            mo_r1          <= (others => '0');
            bypass_r1      <= '0';
            align_valid_r1 <= '0';
            big_ext_r1     <= (others => '0');
            sml_sh_r1      <= (others => '0');
            s_big_r1       <= '0';
            s_sml_r1       <= '0';
            e_big_r1       <= (others => '0');

            -- NaR dominates.
            if na = '1' or nb = '1' then
                no_r1     <= '1';
                zo_r1     <= '0';
                bypass_r1 <= '1';

            -- Both zero.
            elsif za = '1' and zb = '1' then
                no_r1     <= '0';
                zo_r1     <= '1';
                bypass_r1 <= '1';

            -- A is zero.
            elsif za = '1' then
                no_r1     <= '0';
                zo_r1     <= zb;
                so_r1     <= sb xor op_sub;
                eo_r1     <= eb;
                mo_r1     <= mb;
                bypass_r1 <= '1';

            -- B is zero.
            elsif zb = '1' then
                no_r1     <= '0';
                zo_r1     <= za;
                so_r1     <= sa;
                eo_r1     <= ea;
                mo_r1     <= ma;
                bypass_r1 <= '1';

            else
                -- Choose operand with larger scale as the base.
                if ea >= eb then
                    e_big_v := ea;  m_big_v := ma;  s_big_v := sa;
                    e_sml_v := eb;  m_sml_v := mb;  s_sml_v := sb xor op_sub;
                else
                    e_big_v := eb;  m_big_v := mb;  s_big_v := sb xor op_sub;
                    e_sml_v := ea;  m_sml_v := ma;  s_sml_v := sa;
                end if;

                diff_v := to_integer(e_big_v - e_sml_v);

                big_ext_v := shift_left(resize(m_big_v, W), G);
                sml_ext_v := shift_left(resize(m_sml_v, W), G);

                if diff_v <= 0 then
                    sml_sh_v := sml_ext_v;
                elsif diff_v >= W-1 then
                    sml_sh_v := (others => '0');
                else
                    sml_sh_v := shift_right(sml_ext_v, diff_v);
                end if;

                big_ext_r1     <= big_ext_v;
                sml_sh_r1      <= sml_sh_v;
                s_big_r1       <= s_big_v;
                s_sml_r1       <= s_sml_v;
                e_big_r1       <= e_big_v;
                align_valid_r1 <= '1';
                bypass_r1      <= '0';
            end if;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Stage 2: form signed operands and add -> sum_sig_r2.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable a_sig_v : signed(W + 1 downto 0);
        variable b_sig_v : signed(W + 1 downto 0);
    begin
        if rst_n = '0' then
            bypass_r2    <= '0';
            no_r2        <= '0';
            zo_r2        <= '1';
            so_r2        <= '0';
            eo_r2        <= (others => '0');
            mo_r2        <= (others => '0');
            sum_valid_r2 <= '0';
            sum_sig_r2   <= (others => '0');
            e_base_r2    <= (others => '0');

        elsif rising_edge(clk) then
            bypass_r2    <= bypass_r1;
            no_r2        <= no_r1;
            zo_r2        <= zo_r1;
            so_r2        <= so_r1;
            eo_r2        <= eo_r1;
            mo_r2        <= mo_r1;
            sum_valid_r2 <= align_valid_r1;
            e_base_r2    <= e_big_r1;

            if s_big_r1 = '1' then
                a_sig_v := -signed("00" & std_logic_vector(big_ext_r1));
            else
                a_sig_v := signed("00" & std_logic_vector(big_ext_r1));
            end if;

            if s_sml_r1 = '1' then
                b_sig_v := -signed("00" & std_logic_vector(sml_sh_r1));
            else
                b_sig_v := signed("00" & std_logic_vector(sml_sh_r1));
            end if;

            sum_sig_r2 <= a_sig_v + b_sig_v;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Absolute value of the registered sum (feeds the stage-3 LOD).
    -- ------------------------------------------------------------
    sum_sign_s <= sum_sig_r2(W + 1);

    sum_abs_s <= unsigned(-sum_sig_r2) when sum_sig_r2(W + 1) = '1'
                 else unsigned(sum_sig_r2);

    mag_w_s <= sum_abs_s(W-1 downto 0);

    u_lod : entity work.lod_generic
        generic map (W => W, K_W => K_W)
        port map (x => mag_w_s, k => lod_k_s, valid => lod_valid_s);

    -- ------------------------------------------------------------
    -- Stage 3: register absolute value, LOD result and bypass payload.
    -- ------------------------------------------------------------
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            bypass_r3    <= '0';
            no_r3        <= '0';
            zo_r3        <= '1';
            so_r3        <= '0';
            eo_r3        <= (others => '0');
            mo_r3        <= (others => '0');
            sum_valid_r3 <= '0';
            sum_zero_r3  <= '0';
            sum_sign_r3  <= '0';
            sum_abs_r3   <= (others => '0');
            e_base_r3    <= (others => '0');
            lod_k_r3     <= (others => '0');
            lod_valid_r3 <= '0';

        elsif rising_edge(clk) then
            bypass_r3    <= bypass_r2;
            no_r3        <= no_r2;
            zo_r3        <= zo_r2;
            so_r3        <= so_r2;
            eo_r3        <= eo_r2;
            mo_r3        <= mo_r2;

            sum_valid_r3 <= sum_valid_r2;
            sum_sign_r3  <= sum_sign_s;
            sum_abs_r3   <= sum_abs_s;
            e_base_r3    <= e_base_r2;
            lod_k_r3     <= lod_k_s;
            lod_valid_r3 <= lod_valid_s;

            if sum_sig_r2 = 0 then
                sum_zero_r3 <= '1';
            else
                sum_zero_r3 <= '0';
            end if;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Stage 4: normalisation barrel-shift and output register.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable mag_v : unsigned(W + 1 downto 0);
        variable shl_v : integer;
    begin
        if rst_n = '0' then
            so <= '0';
            eo <= (others => '0');
            mo <= (others => '0');
            zo <= '1';
            no <= '0';

        elsif rising_edge(clk) then

            if bypass_r3 = '1' then
                so <= so_r3;
                eo <= eo_r3;
                mo <= mo_r3;
                zo <= zo_r3;
                no <= no_r3;

            elsif sum_valid_r3 = '1' then

                if sum_zero_r3 = '1' then
                    so <= '0';
                    eo <= (others => '0');
                    mo <= (others => '0');
                    zo <= '1';
                    no <= '0';

                else
                    so <= sum_sign_r3;
                    zo <= '0';
                    no <= '0';
                    eo <= e_base_r3;

                    mag_v := sum_abs_r3;

                    -- If carry bit is set, shift right and increase scale.
                    if mag_v(W) = '1' then
                        mag_v := shift_right(mag_v, 1);
                        eo    <= e_base_r3 + 1;

                    -- Otherwise use LOD to shift left if leading zeros exist.
                    else
                        if lod_valid_r3 = '1' then
                            shl_v := (W - 1) - to_integer(lod_k_r3);

                            if shl_v > 0 then
                                mag_v := shift_left(mag_v, shl_v);
                                eo    <= e_base_r3 - to_signed(shl_v, SCALE_W);
                            end if;
                        end if;
                    end if;

                    mo <= mag_v(W-1 downto W-FM);
                end if;

            else
                so <= '0';
                eo <= (others => '0');
                mo <= (others => '0');
                zo <= '1';
                no <= '0';
            end if;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Raw outputs (for the unused approximate-P3 path) tied inactive.
    -- ------------------------------------------------------------
    raw_valid  <= '0';
    raw_sign   <= '0';
    raw_e_base <= (others => '0');
    raw_mag    <= (others => '0');

end architecture;

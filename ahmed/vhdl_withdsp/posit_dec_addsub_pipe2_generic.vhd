-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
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
-- Pipeline:
--   Stage 1: compare scales, align mantissas, signed add/sub
--   Stage 2: absolute value, LOD normalisation, output register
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

    -- Stage 1 registered values
    signal no_r1        : std_logic := '0';
    signal zo_r1        : std_logic := '1';
    signal so_r1        : std_logic := '0';
    signal eo_r1        : signed(SCALE_W-1 downto 0) := (others => '0');
    signal mo_r1        : unsigned(FM-1 downto 0) := (others => '0');

    signal bypass_r1    : std_logic := '0';
    signal sum_valid_r1 : std_logic := '0';
    signal sum_sig_r1   : signed(W + 1 downto 0) := (others => '0');
    signal e_base_r1    : signed(SCALE_W-1 downto 0) := (others => '0');

    -- LOD-related signals for stage 2
    signal sum_sign_s : std_logic;
    signal sum_abs_s  : unsigned(W+1 downto 0);
    signal mag_w_s    : unsigned(W-1 downto 0);
    signal lod_k_s    : unsigned(K_W-1 downto 0);
    signal lod_valid_s: std_logic;

begin

    -- ------------------------------------------------------------
    -- Absolute value of registered signed sum.
    -- This is combinational logic feeding the stage-2 LOD.
    -- ------------------------------------------------------------
    sum_sign_s <= sum_sig_r1(W + 1);

    sum_abs_s <= unsigned(-sum_sig_r1) when sum_sig_r1(W + 1) = '1'
                 else unsigned(sum_sig_r1);

    mag_w_s <= sum_abs_s(W-1 downto 0);

    -- ------------------------------------------------------------
    -- LOD used for normalisation after add/sub.
    -- ------------------------------------------------------------
    u_lod : entity work.lod_generic
        generic map (
            W   => W,
            K_W => K_W
        )
        port map (
            x     => mag_w_s,
            k     => lod_k_s,
            valid => lod_valid_s
        );

    -- ------------------------------------------------------------
    -- Stage 1: scale compare, mantissa alignment, signed add.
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

        variable a_sig_v   : signed(W + 1 downto 0);
        variable b_sig_v   : signed(W + 1 downto 0);
    begin
        if rst_n = '0' then
            no_r1        <= '0';
            zo_r1        <= '1';
            so_r1        <= '0';
            eo_r1        <= (others => '0');
            mo_r1        <= (others => '0');
            bypass_r1    <= '0';
            sum_valid_r1 <= '0';
            sum_sig_r1   <= (others => '0');
            e_base_r1    <= (others => '0');

        elsif rising_edge(clk) then

            -- Default stage-1 registered outputs.
            no_r1        <= '0';
            zo_r1        <= '1';
            so_r1        <= '0';
            eo_r1        <= (others => '0');
            mo_r1        <= (others => '0');
            bypass_r1    <= '0';
            sum_valid_r1 <= '0';
            sum_sig_r1   <= (others => '0');
            e_base_r1    <= (others => '0');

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
                -- ------------------------------------------------
                -- Choose operand with larger scale as the base.
                -- The smaller mantissa is shifted right.
                -- ------------------------------------------------
                if ea >= eb then
                    e_big_v := ea;
                    m_big_v := ma;
                    s_big_v := sa;

                    e_sml_v := eb;
                    m_sml_v := mb;
                    s_sml_v := sb xor op_sub;
                else
                    e_big_v := eb;
                    m_big_v := mb;
                    s_big_v := sb xor op_sub;

                    e_sml_v := ea;
                    m_sml_v := ma;
                    s_sml_v := sa;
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

                if s_big_v = '1' then
                    a_sig_v := -signed("00" & std_logic_vector(big_ext_v));
                else
                    a_sig_v := signed("00" & std_logic_vector(big_ext_v));
                end if;

                if s_sml_v = '1' then
                    b_sig_v := -signed("00" & std_logic_vector(sml_sh_v));
                else
                    b_sig_v := signed("00" & std_logic_vector(sml_sh_v));
                end if;

                sum_sig_r1   <= a_sig_v + b_sig_v;
                e_base_r1    <= e_big_v;
                sum_valid_r1 <= '1';
                bypass_r1    <= '0';
            end if;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Stage 2: output register and normalisation.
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

            raw_valid  <= '0';
            raw_sign   <= '0';
            raw_e_base <= (others => '0');
            raw_mag    <= (others => '0');

        elsif rising_edge(clk) then

            if bypass_r1 = '1' then
                so <= so_r1;
                eo <= eo_r1;
                mo <= mo_r1;
                zo <= zo_r1;
                no <= no_r1;

                -- raw_valid  <= '0';
                -- raw_sign   <= '0';
                -- raw_e_base <= (others => '0');
                -- raw_mag    <= (others => '0');
                if zo_r1 = '0' and no_r1 = '0' then
                    raw_valid  <= '1';
                    raw_sign   <= so_r1;
                    raw_e_base <= eo_r1;
                    raw_mag    <= resize(shift_left(resize(mo_r1, FM+G), G), FM+G+1);
                else
                    raw_valid  <= '0';
                    raw_sign   <= '0';
                    raw_e_base <= (others => '0');
                    raw_mag    <= (others => '0');
                end if;

            elsif sum_valid_r1 = '1' then

                if sum_sig_r1 = 0 then
                    so <= '0';
                    eo <= (others => '0');
                    mo <= (others => '0');
                    zo <= '1';
                    no <= '0';

                    raw_valid  <= '0';
                    raw_sign   <= '0';
                    raw_e_base <= (others => '0');
                    raw_mag    <= (others => '0');

                else
                    -- Raw outputs for P3 approximate path.
                    raw_valid  <= '1';
                    raw_sign   <= sum_sign_s;
                    raw_e_base <= e_base_r1;
                    raw_mag    <= sum_abs_s(FM+G downto 0);

                    -- Normal decoded output.
                    so <= sum_sign_s;
                    zo <= '0';
                    no <= '0';
                    eo <= e_base_r1;

                    mag_v := sum_abs_s;

                    -- If carry bit is set, shift right and increase scale.
                    if mag_v(W) = '1' then
                        mag_v := shift_right(mag_v, 1);
                        eo    <= e_base_r1 + 1;

                    -- Otherwise use LOD to shift left if leading zeros exist.
                    else
                        if lod_valid_s = '1' then
                            shl_v := (W - 1) - to_integer(lod_k_s);

                            if shl_v > 0 then
                                mag_v := shift_left(mag_v, shl_v);
                                eo    <= e_base_r1 - to_signed(shl_v, SCALE_W);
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

                raw_valid  <= '0';
                raw_sign   <= '0';
                raw_e_base <= (others => '0');
                raw_mag    <= (others => '0');
            end if;
        end if;
    end process;

end architecture;
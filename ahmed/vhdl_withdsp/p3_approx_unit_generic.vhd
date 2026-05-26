-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
--
--

-- Entity: p3_approx_unit_generic
--
-- Purpose:
--   Approximate multiplier core for the P3 path.
--
-- Inputs:
--   s1_mag  : first magnitude
--   s2_mag  : second magnitude
--   s2_sign : sign correction input
--
-- Output:
--   p3_tc   : approximate product in two's complement form
--
-- Pipeline:
--   4 clock cycles
--
-- This module uses LOD


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;


entity p3_approx_unit_generic is
    generic (
        FM      : integer := 18;
        K_MAX   : integer := 8;
        TRUNC_W : integer := 18;
        OUT_W   : integer := 28
    );
    port (
        clk     : in  std_logic;
        rst_n   : in  std_logic;
        s1_mag  : in  unsigned(FM-1 downto 0);
        s2_mag  : in  unsigned(FM-1 downto 0);
        s2_sign : in  std_logic;
        p3_tc   : out unsigned(OUT_W-1 downto 0)
    );
end entity;

architecture rtl of p3_approx_unit_generic is

    constant K_W : integer := ceil_log2(FM);

    signal s1_trunc_c : unsigned(FM-1 downto 0);
    signal lod_x_c    : unsigned(FM-2 downto 0);
    signal k_raw_c    : unsigned(K_W-1 downto 0);
    signal k_valid_c  : std_logic;

    signal s1_trunc_r1 : unsigned(FM-1 downto 0);
    signal k_r1        : unsigned(K_W-1 downto 0);
    signal s2_sign_r1  : std_logic;

    signal t1_r2       : unsigned(OUT_W-1 downto 0);
    signal s2_sign_r2  : std_logic;

    signal sum_u_r3    : unsigned(OUT_W-1 downto 0);
    signal s2_sign_r3  : std_logic;

begin

    -- Truncate s1 if TRUNC_W is smaller than FM.
    process(s1_mag)
    begin
        s1_trunc_c <= (others => '0');

        if TRUNC_W >= FM then
            s1_trunc_c <= s1_mag;
        else
            s1_trunc_c(FM-1 downto FM-TRUNC_W) <= s1_mag(FM-1 downto FM-TRUNC_W);
        end if;
    end process;

    lod_x_c <= s2_mag(FM-2 downto 0);

    u_lod : entity work.lod_generic
        generic map (
            W   => FM-1,
            K_W => K_W
        )
        port map (
            x     => lod_x_c,
            k     => k_raw_c,
            valid => k_valid_c
        );

    -- Stage 1: register truncation and clamped LOD index.
    process(clk, rst_n)
        variable k_int_v : integer;
    begin
        if rst_n = '0' then
            s1_trunc_r1 <= (others => '0');
            k_r1        <= (others => '0');
            s2_sign_r1  <= '0';

        elsif rising_edge(clk) then
            s1_trunc_r1 <= s1_trunc_c;
            s2_sign_r1  <= s2_sign;

            if k_valid_c = '0' then
                k_r1 <= (others => '0');
            else
                k_int_v := to_integer(k_raw_c);

                if k_int_v > K_MAX then
                    k_r1 <= to_unsigned(K_MAX, K_W);
                else
                    k_r1 <= k_raw_c;
                end if;
            end if;
        end if;
    end process;

    -- Stage 2: shift s1 according to leading-one position.
    process(clk, rst_n)
        variable s1_ext_v : unsigned(OUT_W-1 downto 0);
        variable sh_v     : integer;
        variable t1_v     : unsigned(OUT_W-1 downto 0);
    begin
        if rst_n = '0' then
            t1_r2      <= (others => '0');
            s2_sign_r2 <= '0';

        elsif rising_edge(clk) then
            s1_ext_v := resize(s1_trunc_r1, OUT_W);

            -- Mirrors the original idea:
            -- shift amount = k - (FM-1)
            sh_v := to_integer(k_r1) - (FM - 1);

            if sh_v >= 0 then
                t1_v := shift_left(s1_ext_v, sh_v);
            else
                t1_v := shift_right(s1_ext_v, -sh_v);
            end if;

            t1_r2      <= t1_v;
            s2_sign_r2 <= s2_sign_r1;
        end if;
    end process;

    -- Stage 3: add half of shifted value.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            sum_u_r3   <= (others => '0');
            s2_sign_r3 <= '0';

        elsif rising_edge(clk) then
            sum_u_r3   <= t1_r2 + shift_right(t1_r2, 1);
            s2_sign_r3 <= s2_sign_r2;
        end if;
    end process;

    -- Stage 4: sign correction.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            p3_tc <= (others => '0');

        elsif rising_edge(clk) then
            if s2_sign_r3 = '1' then
                p3_tc <= unsigned(-signed(sum_u_r3));
            else
                p3_tc <= sum_u_r3;
            end if;
        end if;
    end process;

end architecture;
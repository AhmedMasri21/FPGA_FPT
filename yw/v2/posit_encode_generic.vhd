-- Queen's University Belfast
-- Author: Yun Wu
-- Date: 07/06/2026
-- Version: 3.0  (timing-closing rewrite)

-- Generic posit encoder.
--
-- BIT-IDENTICAL in behaviour to the original single-cycle encoder
-- (round-to-zero / truncation, same NaR and zero handling), but
-- pipelined for timing.
--
-- v3.0: 3 pipeline stages (was 2).
--   Stage 1 : regime parameters (k, exponent field, run length,
--             regime/terminator bits, post position) from scale.
--   Stage 2 : assemble the magnitude field (the per-bit thermometer
--             decode that was the remaining > 3 ns cone).
--   Stage 3 : apply sign / zero / NaR and two's-complement -> p.
--
--   floor(scale / 2^ES) is an arithmetic shift right by ES (exact
--   floor for a power of two, no divider inferred).
--
-- LATENCY: 3 cycles. Both u_enc_r and u_enc_i change by the same
-- amount, so yr/yi stay aligned with each other and the whole core
-- latency rises by 1. Keep the testbench SETTLE_CYCLES >= core depth.
-- ============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;

entity posit_encode_generic is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        clk      : in  std_logic;
        rst_n    : in  std_logic;
        sign     : in  std_logic;
        scale    : in  signed(SCALE_W-1 downto 0);
        mant_mag : in  unsigned(FM-1 downto 0);
        is_zero  : in  std_logic;
        is_nar   : in  std_logic;
        p        : out std_logic_vector(N-1 downto 0)
    );
end entity;

architecture rtl of posit_encode_generic is

    -- Stage 1 -> Stage 2 registers: regime parameters + side-band.
    signal reg_bit_r1   : std_logic := '0';
    signal term_bit_r1  : std_logic := '0';
    signal term_pres_r1 : std_logic := '0';
    signal run_r1       : integer range 0 to N := 0;
    signal post_r1      : integer range 0 to N := 0;
    signal exp_u_r1     : unsigned(ES-1 downto 0) := (others => '0');
    signal mant_r1      : unsigned(FM-1 downto 0) := (others => '0');
    signal sign_r1      : std_logic := '0';
    signal zero_r1      : std_logic := '0';
    signal nar_r1       : std_logic := '0';

    -- Stage 2 -> Stage 3 registers: assembled magnitude + side-band.
    signal mag_r2     : std_logic_vector(N-2 downto 0) := (others => '0');
    signal sign_r2    : std_logic := '0';
    signal zero_r2    : std_logic := '0';
    signal nar_r2     : std_logic := '0';

begin

    -- ------------------------------------------------------------
    -- STAGE 1 : regime parameters from scale.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable k_v   : integer;
        variable exp_v : integer;
        variable run_v : integer;
    begin
        if rst_n = '0' then
            reg_bit_r1   <= '0';
            term_bit_r1  <= '0';
            term_pres_r1 <= '0';
            run_r1       <= 0;
            post_r1      <= 0;
            exp_u_r1     <= (others => '0');
            mant_r1      <= (others => '0');
            sign_r1      <= '0';
            zero_r1      <= '0';
            nar_r1       <= '0';

        elsif rising_edge(clk) then
            sign_r1 <= sign;
            zero_r1 <= is_zero;
            nar_r1  <= is_nar;
            mant_r1 <= mant_mag;

            -- floor(scale / 2^ES): arithmetic shift right (exact floor).
            k_v := to_integer(shift_right(scale, ES));
            -- exp = scale - k*2^ES, guaranteed in [0, 2^ES).
            exp_v := to_integer(scale) - k_v * pow2(ES);
            if exp_v < 0 then
                exp_v := 0;
            end if;
            exp_u_r1 <= to_unsigned(exp_v, ES);

            -- Regime run + terminator, matching the original saturation.
            if k_v >= 0 then
                run_v        := k_v + 1;     -- run of ones
                reg_bit_r1   <= '1';
                term_bit_r1  <= '0';
            else
                run_v        := -k_v;        -- run of zeros
                reg_bit_r1   <= '0';
                term_bit_r1  <= '1';
            end if;

            if run_v >= N-1 then
                run_v        := N-1;         -- saturate, no room for terminator
                term_pres_r1 <= '0';
                post_r1      <= run_v;
            else
                term_pres_r1 <= '1';
                post_r1      <= run_v + 1;
            end if;

            run_r1 <= run_v;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- STAGE 2 : assemble the magnitude field in parallel.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable mag_v  : std_logic_vector(N-2 downto 0);
        variable d_v    : integer;
        variable dd_v   : integer;
        variable ebit_v : integer;
        variable fidx_v : integer;
    begin
        if rst_n = '0' then
            mag_r2  <= (others => '0');
            sign_r2 <= '0';
            zero_r2 <= '0';
            nar_r2  <= '0';

        elsif rising_edge(clk) then
            sign_r2 <= sign_r1;
            zero_r2 <= zero_r1;
            nar_r2  <= nar_r1;

            mag_v := (others => '0');

            -- d = 0 is the MSB of the magnitude (bit N-2) counting down.
            for pidx in 0 to N-2 loop
                d_v := (N-2) - pidx;

                if d_v < run_r1 then
                    mag_v(pidx) := reg_bit_r1;

                elsif term_pres_r1 = '1' and d_v = run_r1 then
                    mag_v(pidx) := term_bit_r1;

                else
                    dd_v := d_v - post_r1;          -- offset into exp+fraction

                    if dd_v < ES then
                        ebit_v := ES - 1 - dd_v;    -- MSB-first exponent
                        mag_v(pidx) := exp_u_r1(ebit_v);
                    else
                        fidx_v := (FM-2) - (dd_v - ES);
                        if fidx_v >= 0 then
                            mag_v(pidx) := std_logic(mant_r1(fidx_v));
                        else
                            mag_v(pidx) := '0';
                        end if;
                    end if;
                end if;
            end loop;

            mag_r2 <= mag_v;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- STAGE 3 : apply sign, zero and NaR; drive the output.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable full_v : std_logic_vector(N-1 downto 0);
        variable nar_v  : std_logic_vector(N-1 downto 0);
    begin
        if rst_n = '0' then
            p <= (others => '0');

        elsif rising_edge(clk) then
            nar_v := (others => '0');
            nar_v(N-1) := '1';

            if zero_r2 = '1' then
                p <= (others => '0');

            elsif nar_r2 = '1' then
                p <= nar_v;

            else
                full_v := (others => '0');
                full_v(N-2 downto 0) := mag_r2;

                if sign_r2 = '1' then
                    p <= std_logic_vector(unsigned(not full_v) + 1);
                else
                    p <= full_v;
                end if;
            end if;
        end if;
    end process;

end architecture;

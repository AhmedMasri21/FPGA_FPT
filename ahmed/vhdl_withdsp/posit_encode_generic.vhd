-- Queen's University Belfast
-- Author: Ahmed M A Gibriel
-- Date: 30/05/2026
-- Version: 2.0  (timing-closing rewrite)

-- Generic posit encoder.
--
-- This is a drop-in replacement for the original single-cycle
-- encoder. It is BIT-IDENTICAL in behaviour (round-to-zero /
-- truncation, same NaR and zero handling) but:

--      is constant instead of O(N).
--  Replaceing floor_div_int(scale, 2**ES) with an arithmetic
--      shift right by ES (exact floor division for a power of
--      two, no divider inferred).
--
--  Splits the work into TWO pipeline stages:
--        Stage 1 : field assembly  -> register magnitude
--        Stage 2 : sign / 2's-complement, zero, NaR -> register p
--      Each stage is a shallow mux network plus (stage 2) one
--      N-bit add, which fits comfortably inside 10 ns.
--
-- LATENCY: 2 cycles (was 1). Both in the first implemenyation showed as u_enc_r and u_enc_i change by
-- the same amount, so yr/yi stay aligned with each other. The
-- whole core latency rises by 1 (e.g. 14 -> 15); keep the
-- testbench SETTLE_CYCLES >= the new depth.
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

    -- Stage 1 -> Stage 2 pipeline registers.
    signal mag_r1     : std_logic_vector(N-2 downto 0);  -- magnitude bits N-2..0
    signal sign_r1    : std_logic;
    signal is_zero_r1 : std_logic;
    signal is_nar_r1  : std_logic;

begin

    -- STAGE 1 : assemble the magnitude field in parallel.

    process(clk, rst_n)
        variable k_v        : integer;                    
        variable exp_v      : integer;                    
        variable exp_u      : unsigned(ES-1 downto 0);
        variable run_v      : integer;                    
        variable term_pres  : boolean;                    
        variable reg_bit    : std_logic;                  
        variable term_bit   : std_logic;                  
        variable post_v     : integer;                    
        variable mag_v       : std_logic_vector(N-2 downto 0);
        variable d_v, dd_v   : integer;
        variable ebit_v      : integer;
        variable fidx_v      : integer;
    begin
        if rst_n = '0' then
            mag_r1     <= (others => '0');
            sign_r1    <= '0';
            is_zero_r1 <= '0';
            is_nar_r1  <= '0';

        elsif rising_edge(clk) then
            sign_r1    <= sign;
            is_zero_r1 <= is_zero;
            is_nar_r1  <= is_nar;

            -- floor(scale / 2^ES): arithmetic shift right (exact floor).
            k_v := to_integer(shift_right(scale, ES));
            -- exp = scale - k*2^ES, guaranteed in [0, 2^ES).
            exp_v := to_integer(scale) - k_v * pow2(ES);
            if exp_v < 0 then          
                exp_v := 0;
            end if;
            exp_u := to_unsigned(exp_v, ES);

            -- Regime run + terminator, matching the original saturation.
            if k_v >= 0 then
                run_v   := k_v + 1;     -- run of ones
                reg_bit := '1';
                term_bit := '0';
            else
                run_v   := -k_v;        -- run of zeros
                reg_bit := '0';
                term_bit := '1';
            end if;

            if run_v >= N-1 then
                run_v     := N-1;       -- saturate, no room for terminator
                term_pres := false;
            else
                term_pres := true;
            end if;

            if term_pres then
                post_v := run_v + 1;
            else
                post_v := run_v;
            end if;

            mag_v := (others => '0');

            -- d = 0 is the MSB of the magnitude (bit N-2) counting down
            for pidx in 0 to N-2 loop
                d_v := (N-2) - pidx;

                if d_v < run_v then
                    mag_v(pidx) := reg_bit;

                elsif term_pres and d_v = run_v then
                    mag_v(pidx) := term_bit;

                else
                    dd_v := d_v - post_v;          -- offset into exp+fraction

                    if dd_v < ES then
                        ebit_v := ES - 1 - dd_v;   -- MSB-first exponent
                        mag_v(pidx) := exp_u(ebit_v);
                    else
                        fidx_v := (FM-2) - (dd_v - ES);
                        if fidx_v >= 0 then
                            mag_v(pidx) := std_logic(mant_mag(fidx_v));
                        else
                            mag_v(pidx) := '0';
                        end if;
                    end if;
                end if;
            end loop;

            mag_r1 <= mag_v;
        end if;
    end process;

    -- STAGE 2 : apply sign, zero and NaR; drive the output.

    process(clk, rst_n)
        variable full_v : std_logic_vector(N-1 downto 0);
        variable nar_v  : std_logic_vector(N-1 downto 0);
    begin
        if rst_n = '0' then
            p <= (others => '0');

        elsif rising_edge(clk) then
            nar_v := (others => '0');
            nar_v(N-1) := '1';

            if is_zero_r1 = '1' then
                p <= (others => '0');

            elsif is_nar_r1 = '1' then
                p <= nar_v;

            else
                full_v := (others => '0');
                full_v(N-2 downto 0) := mag_r1;

                if sign_r1 = '1' then
                    p <= std_logic_vector(unsigned(not full_v) + 1);
                else
                    p <= full_v;
                end if;
            end if;
        end if;
    end process;

end architecture;
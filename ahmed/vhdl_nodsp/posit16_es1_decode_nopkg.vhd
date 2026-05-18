-- Queen's University Belfast
-- Author: Ahmed M A Gibriel
-- Date: 11/05/2026
-- Version: 1.0
-- Description:
-- POSIT16 ES=1 Decoder
--
-- Converts a raw 16-bit posit into decoded internal fields:
--   sign
--   scale
--   mantissa magnitude
--   zero flag
--   NaR flag
--
-- POSIT format:
--   sign | regime | exponent | fraction
--
-- For posit<16,1>:
--   ES = 1
--   useed = 2^(2^ES) = 4
--
-- Internal scale:
--   scale = 2*k + exponent
--
-- This file uses generics and no package.
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;


entity posit16_es1_decode_nopkg is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        p        : in  std_logic_vector(N-1 downto 0);
        sign     : out std_logic;
        scale    : out signed(SCALE_W-1 downto 0);
        mant_mag : out unsigned(FM-1 downto 0);
        is_zero  : out std_logic;
        is_nar   : out std_logic
    );
end entity;

architecture rtl of posit16_es1_decode_nopkg is
begin

    process(p)
        variable mag_v        : unsigned(N-1 downto 0);
        variable regime_bit_v : std_logic;
        variable run_len_v    : integer;
        variable term_pos_v   : integer;
        variable k_v          : integer;
        variable exp_bit_v    : integer;
        variable scale_int_v  : integer;
        variable mant_v       : unsigned(FM-1 downto 0);
        variable frac_index_v : integer;
    begin

        -- Defaults
        sign     <= p(N-1);
        scale    <= (others => '0');
        mant_mag <= (others => '0');
        is_zero  <= '0';
        is_nar   <= '0';

        -- Zero: all bits are zero.
        if p = std_logic_vector(to_unsigned(0, N)) then
            is_zero <= '1';

        -- NaR: 1000_0000_0000_0000 for N=16.
        elsif p = std_logic_vector(to_unsigned(2**(N-1), N)) then
            is_nar <= '1';

        else
            sign <= p(N-1);

            -- If negative, take two's complement to get magnitude.
            if p(N-1) = '1' then
                mag_v := unsigned(not p) + 1;
            else
                mag_v := unsigned(p);
            end if;

            -- Regime begins at bit N-2.
            regime_bit_v := mag_v(N-2);

            -- Count repeated regime bits.
            run_len_v  := 1;
            term_pos_v := -1;

            for i in N-3 downto 0 loop
                if term_pos_v = -1 then
                    if mag_v(i) = regime_bit_v then
                        run_len_v := run_len_v + 1;
                    else
                        term_pos_v := i;
                    end if;
                end if;
            end loop;

            -- Convert regime to k.
            if regime_bit_v = '1' then
                k_v := run_len_v - 1;
            else
                k_v := -run_len_v;
            end if;

            -- Extract exponent bit.
            -- For ES=1, there is one exponent bit after the regime terminator.
            exp_bit_v := 0;

            if term_pos_v > 0 then
                if mag_v(term_pos_v - 1) = '1' then
                    exp_bit_v := 1;
                else
                    exp_bit_v := 0;
                end if;
            end if;

            -- scale = 2*k + exponent for ES=1.
            scale_int_v := (2 * k_v) + exp_bit_v;
            scale <= to_signed(scale_int_v, SCALE_W);

            -- Build mantissa with hidden leading 1.
            mant_v := (others => '0');
            mant_v(FM-1) := '1';

            -- Fraction starts after exponent bit.
            frac_index_v := term_pos_v - 2;

            for j in FM-2 downto 0 loop
                if frac_index_v >= 0 then
                    mant_v(j) := mag_v(frac_index_v);
                    frac_index_v := frac_index_v - 1;
                else
                    mant_v(j) := '0';
                end if;
            end loop;

            mant_mag <= mant_v;

        end if;

    end process;

end architecture;
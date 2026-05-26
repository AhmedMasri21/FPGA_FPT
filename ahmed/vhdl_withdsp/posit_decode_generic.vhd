-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
-- Description:
-- Generic POSIT Decoder. it can be used for any posit configuration by setting the generics.
-- Default values are set for POSIT16,1
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;

entity posit_decode_generic is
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

architecture rtl of posit_decode_generic is
begin

    process(p)
        variable mag_v        : unsigned(N-1 downto 0);
        variable nar_v        : std_logic_vector(N-1 downto 0);
        variable regime_bit_v : std_logic;
        variable run_len_v    : integer;
        variable term_pos_v   : integer;
        variable k_v          : integer;
        variable exp_v        : integer;
        variable scale_int_v  : integer;
        variable bit_idx_v    : integer;
        variable mant_v       : unsigned(FM-1 downto 0);
    begin
        sign     <= p(N-1);
        scale    <= (others => '0');
        mant_mag <= (others => '0');
        is_zero  <= '0';
        is_nar   <= '0';

        nar_v := (others => '0');
        nar_v(N-1) := '1';

        if unsigned(p) = 0 then
            is_zero <= '1';

        elsif p = nar_v then
            is_nar <= '1';

        else
            sign <= p(N-1);

            -- Negative posit values are converted to positive magnitude.
            if p(N-1) = '1' then
                mag_v := unsigned(not p) + 1;
            else
                mag_v := unsigned(p);
            end if;

            -- Regime decoding.
            regime_bit_v := mag_v(N-2);
            run_len_v    := 1;
            term_pos_v   := -1;

            for i in N-3 downto 0 loop
                if term_pos_v = -1 then
                    if mag_v(i) = regime_bit_v then
                        run_len_v := run_len_v + 1;
                    else
                        term_pos_v := i;
                    end if;
                end if;
            end loop;

            if regime_bit_v = '1' then
                k_v := run_len_v - 1;
            else
                k_v := -run_len_v;
            end if;

            -- Exponent extraction.
            exp_v     := 0;
            bit_idx_v := term_pos_v - 1;

            for e in 0 to ES-1 loop
                exp_v := exp_v * 2;

                if bit_idx_v >= 0 then
                    if mag_v(bit_idx_v) = '1' then
                        exp_v := exp_v + 1;
                    end if;
                    bit_idx_v := bit_idx_v - 1;
                end if;
            end loop;

            -- Generic posit scale.
            scale_int_v := k_v * pow2(ES) + exp_v;
            scale <= to_signed(scale_int_v, SCALE_W);

            -- Mantissa with hidden leading one.
            mant_v := (others => '0');
            mant_v(FM-1) := '1';

            for j in FM-2 downto 0 loop
                if bit_idx_v >= 0 then
                    mant_v(j) := mag_v(bit_idx_v);
                    bit_idx_v := bit_idx_v - 1;
                else
                    mant_v(j) := '0';
                end if;
            end loop;

            mant_mag <= mant_v;
        end if;
    end process;

end architecture;
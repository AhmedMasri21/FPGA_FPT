-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
-- Description:
-- generuc posit encoder. it can be used for any posit configuration by setting the generics.
-- Default values are set for POSIT16,1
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
begin

    process(clk, rst_n)
        variable out_v       : std_logic_vector(N-1 downto 0);
        variable nar_v       : std_logic_vector(N-1 downto 0);
        variable mag_v       : std_logic_vector(N-1 downto 0);
        variable scale_int_v : integer;
        variable exp_base_v  : integer;
        variable k_v         : integer;
        variable exp_v       : integer;
        variable bit_pos_v   : integer;
        variable frac_idx_v  : integer;
        variable exp_bit_idx : integer;
    begin
        if rst_n = '0' then
            p <= (others => '0');

        elsif rising_edge(clk) then
            nar_v := (others => '0');
            nar_v(N-1) := '1';

            if is_zero = '1' then
                p <= (others => '0');

            elsif is_nar = '1' then
                p <= nar_v;

            else
                out_v := (others => '0');

                scale_int_v := to_integer(scale);
                exp_base_v  := pow2(ES);

                -- Convert scale back to k and exponent.
                k_v   := floor_div_int(scale_int_v, exp_base_v);
                exp_v := scale_int_v - k_v * exp_base_v;

                bit_pos_v := N-2;

                -- Regime.
                if k_v >= 0 then
                    for i in 0 to N-2 loop
                        if i <= k_v then
                            if bit_pos_v >= 0 then
                                out_v(bit_pos_v) := '1';
                                bit_pos_v := bit_pos_v - 1;
                            end if;
                        end if;
                    end loop;

                    if bit_pos_v >= 0 then
                        out_v(bit_pos_v) := '0';
                        bit_pos_v := bit_pos_v - 1;
                    end if;

                else
                    for i in 0 to N-2 loop
                        if i <= (-k_v - 1) then
                            if bit_pos_v >= 0 then
                                out_v(bit_pos_v) := '0';
                                bit_pos_v := bit_pos_v - 1;
                            end if;
                        end if;
                    end loop;

                    if bit_pos_v >= 0 then
                        out_v(bit_pos_v) := '1';
                        bit_pos_v := bit_pos_v - 1;
                    end if;
                end if;

                -- Exponent bits.
                for e in 0 to ES-1 loop
                    if bit_pos_v >= 0 then
                        exp_bit_idx := ES - 1 - e;

                        if ((exp_v / pow2(exp_bit_idx)) mod 2) = 1 then
                            out_v(bit_pos_v) := '1';
                        else
                            out_v(bit_pos_v) := '0';
                        end if;

                        bit_pos_v := bit_pos_v - 1;
                    end if;
                end loop;

                -- Fraction bits.
                frac_idx_v := FM-2;

                for i in 0 to N-1 loop
                    if bit_pos_v >= 0 then
                        if frac_idx_v >= 0 then
                            out_v(bit_pos_v) := std_logic(mant_mag(frac_idx_v));
                            frac_idx_v := frac_idx_v - 1;
                        else
                            out_v(bit_pos_v) := '0';
                        end if;

                        bit_pos_v := bit_pos_v - 1;
                    end if;
                end loop;

                -- Apply sign.
                mag_v := out_v;

                if sign = '1' then
                    p <= std_logic_vector(unsigned(not mag_v) + 1);
                else
                    p <= mag_v;
                end if;
            end if;
        end if;
    end process;

end architecture;
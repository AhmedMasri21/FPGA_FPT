
-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 1205/2026
-- Version: 1.1
-- Description:
-- POSIT16 ES=1 Encoder
--
-- Converts decoded internal POSIT fields back into raw posit16,1 format
--
-- Input decoded format:
--   sign
--   scale
--   mantissa magnitude
--   is_zero
--   is_nar
--
-- For posit<16,1>:
--   scale = 2*k + exponent
--
-- The encoder reconstructs:
--   sign | regime | exponent | fraction
--
-- N:
--   rounding and overflow may cause the output to saturate at the maximum or minimum representable value (to be addressed in future versions)


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;





entity posit16_es1_encode_nopkg is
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

architecture rtl of posit16_es1_encode_nopkg is
begin

    process(clk, rst_n)
        variable out_v       : std_logic_vector(N-1 downto 0);
        variable mag_v       : std_logic_vector(N-1 downto 0);
        variable scale_int_v : integer;
        variable k_v         : integer;
        variable exp_v       : integer;
        variable bit_pos_v   : integer;
        variable frac_idx_v  : integer;
    begin
        if rst_n = '0' then
            p <= (others => '0');

        elsif rising_edge(clk) then

            
            -- Special case: zero
            -- ------------------------------------------------
            if is_zero = '1' then
                p <= (others => '0');

            -- ------------------------------------------------


            -- Special case: NaR
            -- For N=16, NaR = x"8000".
            -- ------------------------------------------------
            elsif is_nar = '1' then
                p <= std_logic_vector(to_unsigned(2**(N-1), N));

            else
                -- Start with all zeros.
                out_v := (others => '0');

                -- POSIT sign bit bit N-1.
                -- bilding positive magnitude.
                -- sign  applied at the end.
                bit_pos_v := N-2;

                scale_int_v := to_integer(scale);

                -- ------------------------------------------------
                -- Convert scale into regime k and exponent bit.
                --
                -- For ES=1 (16,1):
                --   scale = 2*k + exponent
                --
                -- exponent is 0 or 1.
                -- ------------------------------------------------
                if scale_int_v >= 0 then
                    k_v   := scale_int_v / 2;
                    exp_v := scale_int_v mod 2;
                else



                    -- Handle negative scale
                    --
                    -- Example:
                    --   scale = -1
                    --   should become k = -1, exp = 1
                    --
                    -- because:
                    --   2*(-1) + 1 = -1
                    if (scale_int_v mod 2) = 0 then
                        k_v   := scale_int_v / 2;
                        exp_v := 0;
                    else
                        k_v   := (scale_int_v - 1) / 2;
                        exp_v := 1;
                    end if;
                end if;






            if k_v >= 0 then
            
                -- Write k+1 ones using a fixed loop bound
                for i in 0 to N-2 loop
                    if i <= k_v then
                        if bit_pos_v >= 0 then
                            out_v(bit_pos_v) := '1';
                            bit_pos_v := bit_pos_v - 1;
                        end if;
                    end if;
                end loop;
            
                -- terminating zero
                if bit_pos_v >= 0 then
                    out_v(bit_pos_v) := '0';
                    bit_pos_v := bit_pos_v - 1;
                end if;

                else
                
                    -- Write -k zeros using a fixed loop bound
                    for i in 0 to N-2 loop
                        if i <= (-k_v - 1) then
                            if bit_pos_v >= 0 then
                                out_v(bit_pos_v) := '0';
                                bit_pos_v := bit_pos_v - 1;
                            end if;
                        end if;
                    end loop;
                
                    -- terminating one
                    if bit_pos_v >= 0 then
                        out_v(bit_pos_v) := '1';
                        bit_pos_v := bit_pos_v - 1;
                    end if;
                
                end if;

                -- ------------------------------------------------
                -- Add exponent bit.
                -- ES = 1, so there is only one exponent bit.
                -- ------------------------------------------------
                if bit_pos_v >= 0 then
                    if exp_v = 1 then
                        out_v(bit_pos_v) := '1';
                    else
                        out_v(bit_pos_v) := '0';
                    end if;

                    bit_pos_v := bit_pos_v - 1;
                end if;

                -- ------------------------------------------------
                -- Add fraction bits.
                --
                -- mant_mag(FM-1) is the hidden leading 1.
                -- It is not stored in the posit fraction field.
                --
                -- Therefore fraction starts at mant_mag(FM-2).
                -- ------------------------------------------------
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
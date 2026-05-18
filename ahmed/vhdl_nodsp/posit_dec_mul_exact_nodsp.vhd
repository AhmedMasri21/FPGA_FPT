-- Queen's University Belfast
-- Author: Ahmed M A Gibriel
-- Date: 11/05/2026
-- Version: 1.0
-- Description:

-- Exact Decoded POSIT Multiplier, No-DSP Version
--
-- This module multiplies two decoded POSIT numbers.
--
-- Input decoded format:
--   sign      : sign bit
--   scale     : signed scale/exponent-like value
--   mantissa  : unsigned fixed-point mantissa magnitude
--   is_zero   : zero flag
--   is_nar    : Not-a-Real flag
--
-- Multiplication rule:
--   sign_out  = sign_a XOR sign_b
--   scale_out = scale_a + scale_b
--   mant_out  = mant_a * mant_b
--
-- Important:
--   This version does NOT use the '*' operator directly.
--   It instantiates unsigned_shift_add_mul_nodsp instead.
--   This is intended to avoid DSP slice inference in Vivado.
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity posit_dec_mul_exact_nodsp is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        -- Operand A decoded fields
        sa : in  std_logic;
        ea : in  signed(SCALE_W-1 downto 0);
        ma : in  unsigned(FM-1 downto 0);
        za : in  std_logic;
        na : in  std_logic;

        -- Operand B decoded fields
        sb : in  std_logic;
        eb : in  signed(SCALE_W-1 downto 0);
        mb : in  unsigned(FM-1 downto 0);
        zb : in  std_logic;
        nb : in  std_logic;

        -- Output decoded fields
        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic
    );
end entity;

architecture rtl of posit_dec_mul_exact_nodsp is

    -- Product of two FM-bit mantissas is 2*FM bits.
    signal prod_s : unsigned(2*FM-1 downto 0);

begin

    -- --------------------------------------------------------
    -- No-DSP unsigned mantissa multiplier.
    --
    -- This performs:
    --   prod_s = ma * mb
    --
    -- But internally it uses shift-add logic instead of '*'.
    -- --------------------------------------------------------
    mul_nodsp_i : entity work.unsigned_shift_add_mul_nodsp
        generic map (
            W => FM
        )
        port map (
            a => ma,
            b => mb,
            p => prod_s
        );

    -- --------------------------------------------------------
    -- Decoded POSIT multiplication logic.
    -- --------------------------------------------------------
    process(sa, ea, ma, za, na, sb, eb, mb, zb, nb, prod_s)
        variable tmp_v : unsigned(FM downto 0);
        variable eo_v  : signed(SCALE_W-1 downto 0);
    begin

        -- Default outputs.
        so <= sa xor sb;
        eo <= (others => '0');
        mo <= (others => '0');
        zo <= '0';
        no <= '0';

        -- NaR dominates over other cases:
        -- If either input is NaR, output is NaR.
        if na = '1' or nb = '1' then
            no <= '1';
            zo <= '0';
            mo <= (others => '0');
            eo <= (others => '0');

        -- Zero handling:
        -- If either input is zero, output is zero.
        elsif za = '1' or zb = '1' then
            zo <= '1';
            no <= '0';
            mo <= (others => '0');
            eo <= (others => '0');

        else
            -- Result sign.
            so <= sa xor sb;

            -- Result scale.
            -- Because:
            --   2^ea * 2^eb = 2^(ea+eb)
            eo_v := ea + eb;

            -- Mantissa fixed-point correction.
            --
            -- ma and mb are stored as fixed-point values with the
            -- hidden leading 1 at bit FM-1.
            --
            -- each mantissa is scaled by 2^(FM-1).
            --
            -- Therefore:
            --   prod_s = ma * mb
            --          is scaled by 2^(2*(FM-1))
            --
            -- To return to the normal mantissa scale,
            -- shift right by FM-1.
            tmp_v := resize(shift_right(prod_s, FM-1), FM+1);

            -- Normalisation.
            --
            -- If tmp_v(FM) is 1, the mantissa is >= 2.0.
            -- In that case:
            --   mantissa = mantissa >> 1
            --   scale    = scale + 1
            if tmp_v(FM) = '1' then
                mo <= tmp_v(FM downto 1);
                eo <= eo_v + 1;
            else
                mo <= tmp_v(FM-1 downto 0);
                eo <= eo_v;
            end if;

            zo <= '0';
            no <= '0';
        end if;

    end process;

end architecture;
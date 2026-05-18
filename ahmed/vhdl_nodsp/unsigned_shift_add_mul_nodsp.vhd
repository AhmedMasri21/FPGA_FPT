-- ============================================================
-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 11/05/2026
-- Version: 1.0
-- Description:
-- Unsigned Shift-Add Multiplier, No-DSP Intended
--
-- Purpose:
--   Computes p = a * b using shift-add logic.
--
-- Why?
--   The direct VHDL operation:
--       p <= a * b;
--   may be mapped by Vivado into DSP slices.
--
-- This version avoids the '*' operator and instead uses:
--   if b(i)=1, add a shifted left by i.
--
-- Trade-off:
--   - Saves DSP usage
--   - Uses more LUTs
--   - May be slower than DSP-based multiplication
-- ============================================================



library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity unsigned_shift_add_mul_nodsp is
    generic (
        W : integer := 18
    );
    port (
        a : in  unsigned(W-1 downto 0);
        b : in  unsigned(W-1 downto 0);
        p : out unsigned(2*W-1 downto 0)
    );
end entity;

architecture rtl of unsigned_shift_add_mul_nodsp is

    -- this architecture should not use DSP resources.
    -- The shift-add code should already avoid DSPs, but this reinforces intent.
    attribute use_dsp : string;
    attribute use_dsp of rtl : architecture is "no";

begin

    process(a, b)
        variable acc_v : unsigned(2*W-1 downto 0);
        variable a_ext : unsigned(2*W-1 downto 0);
    begin
        acc_v := (others => '0');
        a_ext := resize(a, 2*W);

        -- classic shift-add multiplication.
        -- For every '1' bit in b, add a shifted version of a.
        for i in 0 to W-1 loop
            if b(i) = '1' then
                acc_v := acc_v + shift_left(a_ext, i);
            end if;
        end loop;

        p <= acc_v;
    end process;

end architecture;
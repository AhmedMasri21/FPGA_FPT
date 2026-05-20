-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
-- Description:
-- Shard utility functions for POSIT modules
--
-- Purpose:
--   It is used only in simulation to compare against the no-DSP
--   shift-add multiplier
-- ============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package posit_utils_pkg is

    -- Return 2^e.
    function pow2(e : natural) return integer;

    -- Ceiling log2.
    -- Used for LOD index width.
    function ceil_log2(n : positive) return natural;

    -- Integer floor division.
    -- Needed because posit scale can be negative.
    function floor_div_int(x : integer; d : positive) return integer;

end package;


package body posit_utils_pkg is

    function pow2(e : natural) return integer is
        variable r : integer := 1;
    begin
        for i in 1 to e loop
            r := r * 2;
        end loop;
        return r;
    end function;


    function ceil_log2(n : positive) return natural is
        variable v : natural := n - 1;
        variable r : natural := 0;
    begin
        while v > 0 loop
            v := v / 2;
            r := r + 1;
        end loop;

        if r = 0 then
            return 1;
        else
            return r;
        end if;
    end function;


    function floor_div_int(x : integer; d : positive) return integer is
        variable q : integer;
        variable r : integer;
    begin
        q := x / d;
        r := x - q * d;

        if r < 0 then
            q := q - 1;
        end if;

        return q;
    end function;

end package body;
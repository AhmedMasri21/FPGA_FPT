-- ============================================================
-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 11/05/2026
-- Version: 1.0
-- Description:
-- Generic Leading-One Detector
--
-- Purpose:
--   Finds the highest bit position containing '1'.
--
-- Example:
--   x = "00101000"
--   leading one is bit 5
--   k = 5
--   valid = '1'
--
-- If x = 0:
--   valid = '0'
--   k = 0
--
-- This file uses generics, not a VHDL package.
-- ============================================================




library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;


entity lod_generic_nopkg is
    generic (
        W : integer := 18
    );
    port (
        x     : in  unsigned(W-1 downto 0);
        k     : out unsigned(7 downto 0);
        valid : out std_logic
    );
end entity;

architecture rtl of lod_generic_nopkg is
begin

    process(x)
        variable found_v : std_logic;
        variable k_v     : unsigned(7 downto 0);
    begin
        found_v := '0';
        k_v     := (others => '0');

        -- Scan from most significant bit to least significant bit.
        -- The first '1' we find is the leading one.
        for i in W-1 downto 0 loop
            if found_v = '0' and x(i) = '1' then
                found_v := '1';
                k_v     := to_unsigned(i, 8);
            end if;
        end loop;

        valid <= found_v;
        k     <= k_v;
    end process;

end architecture;
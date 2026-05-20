library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- ============================================================
-- Generic Leading-One Detector
--
-- Finds the index of the highest '1' bit in x.
--
-- Example:
--   x = 00101000
--   k = 5
--   valid = 1
--
-- If x is zero:
--   k = 0
--   valid = 0
-- ============================================================

entity lod_generic is
    generic (
        W     : integer := 18;
        K_W   : integer := 8
    );
    port (
        x     : in  unsigned(W-1 downto 0);
        k     : out unsigned(K_W-1 downto 0);
        valid : out std_logic
    );
end entity;

architecture rtl of lod_generic is
begin

    process(x)
        variable found_v : std_logic;
        variable k_v     : unsigned(K_W-1 downto 0);
    begin
        found_v := '0';
        k_v     := (others => '0');

        for i in W-1 downto 0 loop
            if found_v = '0' and x(i) = '1' then
                found_v := '1';
                k_v     := to_unsigned(i, K_W);
            end if;
        end loop;

        valid <= found_v;
        k     <= k_v;
    end process;

end architecture;
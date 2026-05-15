-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 15/05/2026
-- Version: 1.0
-- Description:
-- Simulation Reference Exact Decoded POSIT Multiplier
--
-- This module uses the '*' operator. (no dsp)
--
-- Purpose:
--   It is used only in simulation to compare against the no-DSP
--   shift-add multiplier
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;


entity posit_dec_mul_exact_ref_sim is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        sa : in  std_logic;
        ea : in  signed(SCALE_W-1 downto 0);
        ma : in  unsigned(FM-1 downto 0);
        za : in  std_logic;
        na : in  std_logic;

        sb : in  std_logic;
        eb : in  signed(SCALE_W-1 downto 0);
        mb : in  unsigned(FM-1 downto 0);
        zb : in  std_logic;
        nb : in  std_logic;

        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic
    );
end entity;

architecture sim of posit_dec_mul_exact_ref_sim is
begin

    process(sa, ea, ma, za, na, sb, eb, mb, zb, nb)
        variable prod_v : unsigned(2*FM-1 downto 0);
        variable tmp_v  : unsigned(FM downto 0);
        variable eo_v   : signed(SCALE_W-1 downto 0);
    begin
        so <= sa xor sb;
        eo <= (others => '0');
        mo <= (others => '0');
        zo <= '0';
        no <= '0';

        if na = '1' or nb = '1' then
            no <= '1';
            zo <= '0';

        elsif za = '1' or zb = '1' then
            zo <= '1';
            no <= '0';

        else
            so <= sa xor sb;
            eo_v := ea + eb;

            -- Simulation reference multiplication.
    
            -- for simulation only ()
            prod_v := ma * mb;

            tmp_v := resize(shift_right(prod_v, FM-1), FM+1);

            if tmp_v(FM) = '1' then
                mo <= tmp_v(FM downto 1);
                eo <= eo_v + 1;
            else
                mo <= tmp_v(FM-1 downto 0);
                eo <= eo_v;
            end if;
        end if;
    end process;

end architecture;
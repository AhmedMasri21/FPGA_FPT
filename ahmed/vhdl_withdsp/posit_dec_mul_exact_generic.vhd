-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
--
--
--

-- Description:
-- Generic Exact Decoded POSIT Multiplier
-- This module can be used in synthesis or simulation depending on the value of the USE_DSP generic.    
-- If USE_DSP is true, it will use the DSP-based multiplier, which is intended for synthesis.
-- If USE_DSP is false, it will use the shift-add multiplier, which is intended for simulation and comparison against the DSP version.
-- ============================================================




library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity posit_dec_mul_exact_generic is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10;
        USE_DSP : boolean := true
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

architecture rtl of posit_dec_mul_exact_generic is
    signal prod_s : unsigned(2*FM-1 downto 0);
begin

    gen_dsp : if USE_DSP generate
        u_mul : entity work.unsigned_mul_dsp_generic
            generic map (W => FM)
            port map (a => ma, b => mb, p => prod_s);
    end generate;

    gen_nodsp : if not USE_DSP generate
        u_mul : entity work.unsigned_mul_nodsp_generic
            generic map (W => FM)
            port map (a => ma, b => mb, p => prod_s);
    end generate;

    process(sa, ea, ma, za, na, sb, eb, mb, zb, nb, prod_s)
        variable tmp_v : unsigned(FM downto 0);
        variable eo_v  : signed(SCALE_W-1 downto 0);
    begin
        so <= sa xor sb;
        eo <= (others => '0');
        mo <= (others => '0');
        zo <= '0';
        no <= '0';

        if na = '1' or nb = '1' then
            no <= '1';

        elsif za = '1' or zb = '1' then
            zo <= '1';

        else
            eo_v := ea + eb;

            -- Restore mantissa fixed-point scale.
            tmp_v := resize(shift_right(prod_s, FM-1), FM+1);

            -- Exact multiplication only needs one normalisation check.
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
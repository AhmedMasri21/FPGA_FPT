-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 25/05/2026
-- Version: 1.0
--
--
--



-- Entity: posit_complex_gauss_nodsp_top
--
-- Purpose:
--   Top-level wrapper for the no DSP version of the generic
--   complex POSIT Gauss multiplier.
--
-- Default POSIT format:
--   N       = 16
--   ES      = 1
--   FM      = 18
--   SCALE_W = 10
--
-- This corresponds to:
--   posit<16,1>
--
-- Main function:
--
--   (ar + j ai) × (br + j bi) = yr + j yi
--
-- Internally, the core uses the Gauss method:
--
--   P1 = ar × br
--   P2 = ai × bi
--   P3 = (ar + ai)(br + bi)
--
--   yr = P1 - P2
--   yi = P3 - P1 - P2
--
-- Difference from DSP top:
--   This wrapper sets USE_DSP = false.
--
-- Therefore, the exact P1 and P2 multipliers use the no-DSP
-- shift-add multiplier:
--
--   unsigned_mul_nodsp_generic  rather than unsigned_mul_dsp_generic
--
--   P1 and P2 remain exact multiplications.
--   They are just implemented without DSP slices.



library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity posit_complex_gauss_nodsp_top is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10;
        G       : integer := 4;
        K_MAX   : integer := 8;
        TRUNC_W : integer := 18
    );
    port (
        clk   : in  std_logic;
        rst_n : in  std_logic;

        ar : in  std_logic_vector(N-1 downto 0);
        ai : in  std_logic_vector(N-1 downto 0);
        br : in  std_logic_vector(N-1 downto 0);
        bi : in  std_logic_vector(N-1 downto 0);

        yr : out std_logic_vector(N-1 downto 0);
        yi : out std_logic_vector(N-1 downto 0)
    );
end entity;


architecture rtl of posit_complex_gauss_nodsp_top is
begin

    -- Instantiate the common generic complex multiplier core.
    --
    -- The only important difference here is:
    --
    --   USE_DSP => false
    --
    -- This tells posit_dec_mul_exact_generic to instantiate the
    -- no-DSP exact multiplier for P1 and P2.
    u_core : entity work.posit_complex_gauss_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G,
            K_MAX   => K_MAX,
            TRUNC_W => TRUNC_W,
            USE_DSP => false
        )
        port map (
            clk   => clk,
            rst_n => rst_n,

            ar => ar,
            ai => ai,
            br => br,
            bi => bi,

            yr => yr,
            yi => yi
        );

end architecture;
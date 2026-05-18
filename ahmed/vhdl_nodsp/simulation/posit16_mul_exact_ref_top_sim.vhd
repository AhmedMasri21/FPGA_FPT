-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 15/05/2026
-- Version: 1.0
-- Description:
-- Simulation Reference Top-Level POSIT16,1 Multiplier
--
-- This is used only inside the random comparison testbench.
--
-- It uses:
--   decoder
--   reference exact multiplier using '*' (intended for testing only, not for synthesis becuase upon synthesis it may infer a DSP block, so this is only for simulation)
--   encoder
--
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity posit16_mul_exact_ref_top_sim is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        clk   : in  std_logic;
        rst_n : in  std_logic;

        a     : in  std_logic_vector(N-1 downto 0);
        b     : in  std_logic_vector(N-1 downto 0);

        y     : out std_logic_vector(N-1 downto 0)
    );
end entity;

architecture sim of posit16_mul_exact_ref_top_sim is

    signal sa, sb : std_logic;
    signal za, zb : std_logic;
    signal na, nb : std_logic;

    signal ea, eb : signed(SCALE_W-1 downto 0);
    signal ma, mb : unsigned(FM-1 downto 0);

    signal so : std_logic;
    signal zo : std_logic;
    signal no : std_logic;
    signal eo : signed(SCALE_W-1 downto 0);
    signal mo : unsigned(FM-1 downto 0);

begin

    dec_a_i : entity work.posit16_es1_decode_nopkg
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => a,
            sign     => sa,
            scale    => ea,
            mant_mag => ma,
            is_zero  => za,
            is_nar   => na
        );

    dec_b_i : entity work.posit16_es1_decode_nopkg
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            p        => b,
            sign     => sb,
            scale    => eb,
            mant_mag => mb,
            is_zero  => zb,
            is_nar   => nb
        );

    mul_ref_i : entity work.posit_dec_mul_exact_ref_sim
        generic map (
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            sa => sa,
            ea => ea,
            ma => ma,
            za => za,
            na => na,

            sb => sb,
            eb => eb,
            mb => mb,
            zb => zb,
            nb => nb,

            so => so,
            eo => eo,
            mo => mo,
            zo => zo,
            no => no
        );

    enc_i : entity work.posit16_es1_encode_nopkg
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            clk      => clk,
            rst_n    => rst_n,
            sign     => so,
            scale    => eo,
            mant_mag => mo,
            is_zero  => zo,
            is_nar   => no,
            p        => y
        );

end architecture;
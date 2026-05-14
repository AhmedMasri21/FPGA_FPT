-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 14/05/2026
-- Version: 1.0
-- Description:
-- Top-Level POSIT16 Exact Multiplier, No-DSP Version
--
-- Datapath:
--takes two posit16,1 input, decodes both and then multiplies decoded values of the mantissa and add scales 
--   raw posit A ----> decoder A ----|
--                                   | 
--                                   |----> decoded multiplier --> encoder --> raw posit Y
--                                   |
--   raw posit B ----> decoder B ----|
--
-- This top-level module of the whole design to simulate and synthesize.
-- ============================================================



library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;



entity posit16_mul_exact_nodsp_top is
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

architecture rtl of posit16_mul_exact_nodsp_top is

    -- Decoded signals for operand A
    signal sa : std_logic;
    signal za : std_logic;
    signal na : std_logic;
    signal ea : signed(SCALE_W-1 downto 0);
    signal ma : unsigned(FM-1 downto 0);

    -- Decoded signals for operand B
    signal sb : std_logic;
    signal zb : std_logic;
    signal nb : std_logic;
    signal eb : signed(SCALE_W-1 downto 0);
    signal mb : unsigned(FM-1 downto 0);

    -- Decoded result signals
    signal so : std_logic;
    signal zo : std_logic;
    signal no : std_logic;
    signal eo : signed(SCALE_W-1 downto 0);
    signal mo : unsigned(FM-1 downto 0);

begin

    -- --------------------------------------------------------
    -- Decode operand A.
    -- --------------------------------------------------------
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

    -- --------------------------------------------------------
    -- Decode operand B.
    -- --------------------------------------------------------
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

    -- --------------------------------------------------------
    -- Multiply decoded operands using no-DSP exact multiplier.
    -- --------------------------------------------------------
    mul_i : entity work.posit_dec_mul_exact_nodsp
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

    -- --------------------------------------------------------
    -- Encode decoded result back to raw posit16.
    --
    -- This encoder is registered, so output y updates on clock edge.
    -- --------------------------------------------------------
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
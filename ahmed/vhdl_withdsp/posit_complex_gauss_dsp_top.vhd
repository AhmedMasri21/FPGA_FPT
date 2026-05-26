library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity posit_complex_gauss_dsp_top is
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
        clk   : in std_logic;
        rst_n : in std_logic;

        ar : in std_logic_vector(N-1 downto 0);
        ai : in std_logic_vector(N-1 downto 0);
        br : in std_logic_vector(N-1 downto 0);
        bi : in std_logic_vector(N-1 downto 0);

        yr : out std_logic_vector(N-1 downto 0);
        yi : out std_logic_vector(N-1 downto 0)
    );
end entity;

architecture rtl of posit_complex_gauss_dsp_top is
begin

    u_core : entity work.posit_complex_gauss_generic
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G,
            K_MAX   => K_MAX,
            TRUNC_W => TRUNC_W,
            USE_DSP => true
        )
        port map (
            clk   => clk,
            rst_n => rst_n,
            ar    => ar,
            ai    => ai,
            br    => br,
            bi    => bi,
            yr    => yr,
            yi    => yi
        );

end architecture;
-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
-- Description:


-- Generic POSIT Multiplier using P3 Approximation
-- This module implements a POSIT multiplier that uses a P3 approximation for the product of the
-- mantissas. It is designed to be used in a pipelined fashion, with the approximation unit and
-- leading one detector in the critical path, and the final normalisation and rounding in a later stage.
-- The generics allow it to be configured for different POSIT formats by setting the fraction width
-- (FM), scale width (SCALE_W), maximum K value for the approximation (K_MAX), and the truncation width (TRUNC_W).





library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;

entity posit_dec_mul_p3approx_generic is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10;
        K_MAX   : integer := 8;
        TRUNC_W : integer := 18
    );
    port (
        clk   : in std_logic;
        rst_n : in std_logic;

        sa : in std_logic;
        ea : in signed(SCALE_W-1 downto 0);
        ma : in unsigned(FM-1 downto 0);
        za : in std_logic;
        na : in std_logic;

        sb : in std_logic;
        eb : in signed(SCALE_W-1 downto 0);
        mb : in unsigned(FM-1 downto 0);
        zb : in std_logic;
        nb : in std_logic;

        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic
    );
end entity;

architecture rtl of posit_dec_mul_p3approx_generic is

    constant OUT_W : integer := FM + K_MAX + 2;
    constant K_W   : integer := ceil_log2(OUT_W);

    signal p3_tc_s : unsigned(OUT_W-1 downto 0);

    signal so_d : std_logic_vector(4 downto 1);
    signal zo_d : std_logic_vector(4 downto 1);
    signal no_d : std_logic_vector(4 downto 1);

    type scale_arr_t is array (natural range <>) of signed(SCALE_W-1 downto 0);
    signal eo_d : scale_arr_t(4 downto 1);

    signal lod_k_s     : unsigned(K_W-1 downto 0);
    signal lod_valid_s : std_logic;

begin

    u_p3 : entity work.p3_approx_unit_generic
        generic map (
            FM      => FM,
            K_MAX   => K_MAX,
            TRUNC_W => TRUNC_W,
            OUT_W   => OUT_W
        )
        port map (
            clk     => clk,
            rst_n   => rst_n,
            s1_mag  => ma,
            s2_mag  => mb,
            s2_sign => '0',
            p3_tc   => p3_tc_s
        );

    u_lod : entity work.lod_generic
        generic map (
            W   => OUT_W,
            K_W => K_W
        )
        port map (
            x     => p3_tc_s,
            k     => lod_k_s,
            valid => lod_valid_s
        );

    -- Sideband delay matching p3_approx_unit latency.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            so_d <= (others => '0');
            zo_d <= (others => '1');
            no_d <= (others => '0');

            for i in 1 to 4 loop
                eo_d(i) <= (others => '0');
            end loop;

        elsif rising_edge(clk) then
            so_d(1) <= sa xor sb;
            zo_d(1) <= za or zb;
            no_d(1) <= na or nb;
            eo_d(1) <= ea + eb;

            for i in 2 to 4 loop
                so_d(i) <= so_d(i-1);
                zo_d(i) <= zo_d(i-1);
                no_d(i) <= no_d(i-1);
                eo_d(i) <= eo_d(i-1);
            end loop;
        end if;
    end process;

    -- Final normalisation register.
    process(clk, rst_n)
        variable norm_v  : unsigned(OUT_W-1 downto 0);
        variable shift_v : integer;
    begin
        if rst_n = '0' then
            so <= '0';
            eo <= (others => '0');
            mo <= (others => '0');
            zo <= '1';
            no <= '0';

        elsif rising_edge(clk) then

            if no_d(4) = '1' then
                so <= '0';
                eo <= (others => '0');
                mo <= (others => '0');
                zo <= '0';
                no <= '1';

            elsif zo_d(4) = '1' or p3_tc_s = 0 then
                so <= '0';
                eo <= (others => '0');
                mo <= (others => '0');
                zo <= '1';
                no <= '0';

            else
                so <= so_d(4);
                zo <= '0';
                no <= '0';

                norm_v := p3_tc_s;

                if lod_valid_s = '1' then
                    shift_v := to_integer(lod_k_s) - (FM - 1);

                    if shift_v > 0 then
                        norm_v := shift_right(p3_tc_s, shift_v);
                        eo <= eo_d(4) + to_signed(shift_v, SCALE_W);

                    elsif shift_v < 0 then
                        norm_v := shift_left(p3_tc_s, -shift_v);
                        eo <= eo_d(4) + to_signed(shift_v, SCALE_W);

                    else
                        eo <= eo_d(4);
                    end if;

                    mo <= norm_v(FM-1 downto 0);
                else
                    eo <= (others => '0');
                    mo <= (others => '0');
                    zo <= '1';
                end if;
            end if;
        end if;
    end process;

end architecture;
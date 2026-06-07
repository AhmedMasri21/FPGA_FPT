-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 2.0
-- Description:
-- Unsigned Multiplier without DSP slices.
--
-- v2.0: same MUL_LAT-cycle latency as the DSP version so the
--       DSP / no-DSP cores stay bit- and cycle-aligned in the
--       comparison testbench. The shift-add network is placed
--       between the input register and the first product register;
--       the remaining stages are a shift register. (This variant is
--       only for simulation / LUT comparison, so the long carry
--       chain of the shift-add is not on the synthesis target path.)
-- ============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity unsigned_mul_nodsp_generic is
    generic (
        W       : integer := 18;
        MUL_LAT : integer := 3
    );
    port (
        clk   : in  std_logic;
        rst_n : in  std_logic;
        a     : in  unsigned(W-1 downto 0);
        b     : in  unsigned(W-1 downto 0);
        p     : out unsigned(2*W-1 downto 0)
    );
end entity;

architecture rtl of unsigned_mul_nodsp_generic is

    -- Ask Vivado not to use DSP resources here.
    attribute use_dsp : string;
    attribute use_dsp of rtl : architecture is "no";

    signal a_r : unsigned(W-1 downto 0) := (others => '0');
    signal b_r : unsigned(W-1 downto 0) := (others => '0');

    type prod_pipe_t is array (0 to MUL_LAT-2) of unsigned(2*W-1 downto 0);
    signal prod_r : prod_pipe_t := (others => (others => '0'));

begin

    process(clk, rst_n)
        variable acc_v : unsigned(2*W-1 downto 0);
        variable a_ext : unsigned(2*W-1 downto 0);
    begin
        if rst_n = '0' then
            a_r    <= (others => '0');
            b_r    <= (others => '0');
            prod_r <= (others => (others => '0'));

        elsif rising_edge(clk) then
            -- Stage 1: register operands.
            a_r <= a;
            b_r <= b;

            -- Stage 2: exact shift-add multiplication of registered
            -- operands, captured into the first product register.
            acc_v := (others => '0');
            a_ext := resize(a_r, 2*W);
            for i in 0 to W-1 loop
                if b_r(i) = '1' then
                    acc_v := acc_v + shift_left(a_ext, i);
                end if;
            end loop;
            prod_r(0) <= acc_v;

            -- Stages 3..MUL_LAT: output pipeline.
            for i in 1 to MUL_LAT-2 loop
                prod_r(i) <= prod_r(i-1);
            end loop;
        end if;
    end process;

    p <= prod_r(MUL_LAT-2);

end architecture;

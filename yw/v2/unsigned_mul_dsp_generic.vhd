-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 2.0  (timing-closing rewrite)
-- Description:
-- Unsigned Multiplier using DSP slices.
--
-- v2.0: fully PIPELINED multiplier so the synthesiser packs the
--       multiply into the DSP slice with its internal pipeline
--       registers (A/B input reg, M reg, P output reg).
--
--       The original version did a single combinational `p <= a*b`
--       with no registers, which left the DSP unpipelined and made
--       this the Fmax-limiting path of the whole core (an
--       unregistered 18x18 multiply + downstream normalisation in
--       one clock cannot reach 300 MHz).
--
--   MUL_LAT = number of pipeline stages / latency in clock cycles.
--             3 -> AREG/BREG + MREG + PREG (recommended for >300 MHz).
--             With register retiming enabled the synthesiser will
--             pull all MUL_LAT registers into the DSP slice.
-- ============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity unsigned_mul_dsp_generic is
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

architecture rtl of unsigned_mul_dsp_generic is

    -- Ask Vivado to use DSP resources and to retime the pipeline
    -- registers into the slice.
    attribute use_dsp : string;
    attribute use_dsp of rtl : architecture is "yes";

    -- Input (AREG/BREG) registers.
    signal a_r : unsigned(W-1 downto 0) := (others => '0');
    signal b_r : unsigned(W-1 downto 0) := (others => '0');

    -- Product pipeline registers: index 0 is the multiply result
    -- (MREG), the rest are output stages (PREG / fabric) so that
    -- total latency = MUL_LAT.
    type prod_pipe_t is array (0 to MUL_LAT-2) of unsigned(2*W-1 downto 0);
    signal prod_r : prod_pipe_t := (others => (others => '0'));

begin

    process(clk, rst_n)
    begin
        if rst_n = '0' then
            a_r    <= (others => '0');
            b_r    <= (others => '0');
            prod_r <= (others => (others => '0'));

        elsif rising_edge(clk) then
            -- Stage 1: register operands (DSP A/B reg).
            a_r <= a;
            b_r <= b;

            -- Stage 2: the multiply (DSP M reg).
            prod_r(0) <= a_r * b_r;

            -- Stages 3..MUL_LAT: output pipeline (DSP P reg, retimed).
            for i in 1 to MUL_LAT-2 loop
                prod_r(i) <= prod_r(i-1);
            end loop;
        end if;
    end process;

    p <= prod_r(MUL_LAT-2);

end architecture;

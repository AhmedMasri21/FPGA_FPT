-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 20/05/2026
-- Version: 1.0
-- Description:
-- Unsigned Multiplier using DSP slices
--

-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity unsigned_mul_dsp_generic is
    generic (
        W : integer := 18
    );
    port (
        a : in  unsigned(W-1 downto 0);
        b : in  unsigned(W-1 downto 0);
        p : out unsigned(2*W-1 downto 0)
    );
end entity;

architecture rtl of unsigned_mul_dsp_generic is

    -- Ask Vivado to use DSP resources where possible.
    attribute use_dsp : string;
    attribute use_dsp of rtl : architecture is "yes";

begin

    -- Exact multiplication.
    -- Vivado should infer DSP slices from this operation.
    p <= a * b;  -- this will usually infer a DSP slice even without the use_dsp attribute, but attribute added for clarity for the synthesis tool  .

end architecture;
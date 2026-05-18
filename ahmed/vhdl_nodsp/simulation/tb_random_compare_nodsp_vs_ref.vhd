-- Queen's University Belfast
-- Authort: Ahmed M A Gibriel
-- Date: 15/05/2026
-- Version: 1.0
-- Description:

-- Random Comparison Testbench
-- Comparing no-DSP POSIT16 multiplier vs REF: simulation reference POSIT16 multiplier using '*'
--
-- It writes a CSV-style text file:
--   random_results.csv
--
-- Columns:
--   test_id || a || b || dut_y || ref_y || match
--

-- ============================================================



library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;

library std;
use std.textio.all;



entity tb_random_compare_nodsp_vs_ref is
end entity;

architecture sim of tb_random_compare_nodsp_vs_ref is

    constant N       : integer := 16;
    constant ES      : integer := 1;
    constant FM      : integer := 18;
    constant SCALE_W : integer := 10;

    constant NUM_TESTS : integer := 1000;

    signal clk   : std_logic := '0';
    signal rst_n : std_logic := '0';

    signal a : std_logic_vector(N-1 downto 0) := (others => '0');
    signal b : std_logic_vector(N-1 downto 0) := (others => '0');

    signal dut_y : std_logic_vector(N-1 downto 0);
    signal ref_y : std_logic_vector(N-1 downto 0);

    signal match : std_logic;

begin


    -- 100 MHz simulation clock.
    clk <= not clk after 5 ns;



    match <= '1' when dut_y = ref_y else '0';
    -- --------------------------------------------------------
    -- DUT: no-DSP implementation
    -- --------------------------------------------------------
    dut_i : entity work.posit16_mul_exact_nodsp_top
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            clk   => clk,
            rst_n => rst_n,
            a     => a,
            b     => b,
            y     => dut_y
        );

    -- --------------------------------------------------------
    -- Reference model: uses '*' internally
    -- --------------------------------------------------------
    ref_i : entity work.posit16_mul_exact_ref_top_sim
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W
        )
        port map (
            clk   => clk,
            rst_n => rst_n,
            a     => a,
            b     => b,
            y     => ref_y
        );

    -- --------------------------------------------------------
    -- Random stimulus and file output
    -- --------------------------------------------------------
    stim : process
        file result_file : text open write_mode is "random_results.csv";

        variable L : line;

        -- Simple deterministic LFSR-like states for generating pseudo-random test inputs
        variable lfsr_a : unsigned(15 downto 0) := x"ACE1";
        variable lfsr_b : unsigned(15 downto 0) := x"BEEF";

        variable feedback_a : std_logic;
        variable feedback_b : std_logic;

        variable pass_count : integer := 0;
        variable fail_count : integer := 0;
    begin

        -- CSV header
        write(L, string'("test_id,a,b,dut_y,ref_y,match"));
        writeline(result_file, L);

        -- Reset
        rst_n <= '0';
        a <= x"0000";
        b <= x"0000";

        wait for 50 ns;
        rst_n <= '1';

        wait until rising_edge(clk);

        for test_id in 0 to NUM_TESTS-1 loop

            -- pseudo-random value for A.
            feedback_a := lfsr_a(15) xor lfsr_a(13) xor lfsr_a(12) xor lfsr_a(10);
            lfsr_a := lfsr_a(14 downto 0) & feedback_a;

            -- pseudo-random value for B.
            feedback_b := lfsr_b(15) xor lfsr_b(14) xor lfsr_b(12) xor lfsr_b(3);
            lfsr_b := lfsr_b(14 downto 0) & feedback_b;

            a <= std_logic_vector(lfsr_a);
            b <= std_logic_vector(lfsr_b);

            -- Encoder output is registered
            -- Because both DUT and reference have the same encoder latency,
            -- comparing after the next rising edge aligns them.
            wait until rising_edge(clk);
            wait for 1 ns;

            -- Write result row.
            write(L, test_id);
            write(L, string'(","));

            hwrite(L, a);
            write(L, string'(","));

            hwrite(L, b);
            write(L, string'(","));

            hwrite(L, dut_y);
            write(L, string'(","));

            hwrite(L, ref_y);
            write(L, string'(","));

            if dut_y = ref_y then
                write(L, string'("PASS"));
                pass_count := pass_count + 1;
            else
                write(L, string'("FAIL"));
                fail_count := fail_count + 1;
            end if;

            writeline(result_file, L);

            assert dut_y = ref_y
                report "Mismatch between no-DSP DUT and reference model"
                severity error;

        end loop;

        report "Random comparison finished.";
        report "Pass count = " & integer'image(pass_count);
        report "Fail count = " & integer'image(fail_count);

        wait;
    end process;

end architecture;
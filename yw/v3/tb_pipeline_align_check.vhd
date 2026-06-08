-- Self-checking alignment / streaming testbench (no external files).
--
-- Strategy:
--   Phase 1 (golden): drive each input vector in isolation and hold it
--     for many cycles. The whole pipeline fills with that constant, so
--     the captured output is the correct result REGARDLESS of internal
--     pipeline alignment.
--   Phase 2 (stream): drive the same vectors back-to-back, one per
--     clock, and record every output cycle. We then search for a single
--     constant latency 'off' that reproduces ALL golden values from the
--     streamed outputs.
--
--   * If exactly one consistent latency reproduces every golden value,
--     the streaming pipeline is correctly aligned (and equals the
--     settled result), and that latency is the core's pipeline depth.
--   * It also checks the DSP and no-DSP cores agree every cycle.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_pipeline_align_check is
end entity;

architecture sim of tb_pipeline_align_check is
    constant N : integer := 16;
    constant M : integer := 8;        -- number of test vectors
    constant TRACE : integer := 60;   -- streamed cycles to record

    type vec_arr is array(0 to M-1) of std_logic_vector(N-1 downto 0);

    constant C_AR : vec_arr := (x"4000", x"3000", x"5000", x"C000", x"4800", x"1234", x"2000", x"7000");
    constant C_AI : vec_arr := (x"0000", x"4000", x"3000", x"4000", x"C000", x"5678", x"6000", x"1000");
    constant C_BR : vec_arr := (x"4000", x"4000", x"5000", x"4000", x"4800", x"4000", x"2000", x"3000");
    constant C_BI : vec_arr := (x"0000", x"3000", x"2000", x"C000", x"4000", x"4000", x"1000", x"5000");

    signal clk   : std_logic := '0';
    signal rst_n : std_logic := '0';

    signal ar, ai, br, bi : std_logic_vector(N-1 downto 0) := (others => '0');
    signal yr_dsp, yi_dsp, yr_nodsp, yi_nodsp : std_logic_vector(N-1 downto 0);

    type res_arr is array(0 to M-1) of std_logic_vector(N-1 downto 0);
    signal gyr, gyi : res_arr;

    type trace_arr is array(0 to TRACE-1) of std_logic_vector(N-1 downto 0);
    signal tyr, tyi : trace_arr;
begin

    clk <= not clk after 5 ns;

    dut_dsp : entity work.posit_complex_gauss_dsp_top
        generic map (N => N)
        port map (clk => clk, rst_n => rst_n, ar => ar, ai => ai, br => br, bi => bi,
                  yr => yr_dsp, yi => yi_dsp);

    dut_nodsp : entity work.posit_complex_gauss_nodsp_top
        generic map (N => N)
        port map (clk => clk, rst_n => rst_n, ar => ar, ai => ai, br => br, bi => bi,
                  yr => yr_nodsp, yi => yi_nodsp);

    stim : process
        variable ok_off    : boolean;
        variable n_consist : integer := 0;
        variable found_off : integer := -1;
        variable dsp_mismatch : integer := 0;
    begin
        rst_n <= '0';
        ar <= (others=>'0'); ai <= (others=>'0'); br <= (others=>'0'); bi <= (others=>'0');
        for i in 1 to 10 loop wait until rising_edge(clk); end loop;
        rst_n <= '1';
        for i in 1 to 5 loop wait until rising_edge(clk); end loop;

        -- Phase 1: golden (settled) outputs.
        for i in 0 to M-1 loop
            ar <= C_AR(i); ai <= C_AI(i); br <= C_BR(i); bi <= C_BI(i);
            for k in 1 to 40 loop wait until rising_edge(clk); end loop;
            wait for 1 ns;
            gyr(i) <= yr_dsp;
            gyi(i) <= yi_dsp;
            if yr_dsp /= yr_nodsp or yi_dsp /= yi_nodsp then
                dsp_mismatch := dsp_mismatch + 1;
            end if;
            wait until rising_edge(clk);
        end loop;

        -- Clear the pipeline between phases.
        ar <= (others=>'0'); ai <= (others=>'0'); br <= (others=>'0'); bi <= (others=>'0');
        rst_n <= '0';
        for i in 1 to 10 loop wait until rising_edge(clk); end loop;
        rst_n <= '1';
        wait until rising_edge(clk);

        -- Phase 2: stream the vectors back-to-back, record every output.
        for t in 0 to TRACE-1 loop
            if t < M then
                ar <= C_AR(t); ai <= C_AI(t); br <= C_BR(t); bi <= C_BI(t);
            else
                ar <= (others=>'0'); ai <= (others=>'0'); br <= (others=>'0'); bi <= (others=>'0');
            end if;
            wait until rising_edge(clk);
            wait for 1 ns;
            tyr(t) <= yr_dsp;
            tyi(t) <= yi_dsp;
            if yr_dsp /= yr_nodsp or yi_dsp /= yi_nodsp then
                dsp_mismatch := dsp_mismatch + 1;
            end if;
        end loop;

        -- Search for a single constant latency reproducing all golden values.
        for off in 10 to TRACE-M-1 loop
            ok_off := true;
            for i in 0 to M-1 loop
                if tyr(i+off) /= gyr(i) or tyi(i+off) /= gyi(i) then
                    ok_off := false;
                end if;
            end loop;
            if ok_off then
                n_consist := n_consist + 1;
                found_off := off;
                report "CONSISTENT streaming latency = " & integer'image(off) & " cycles" severity note;
            end if;
        end loop;

        report "=== alignment summary ===" severity note;
        report "consistent-latency count = " & integer'image(n_consist) severity note;
        report "DSP vs no-DSP mismatches  = " & integer'image(dsp_mismatch) severity note;

        assert dsp_mismatch = 0
            report "DSP and no-DSP cores disagree" severity failure;
        assert n_consist >= 1
            report "NO consistent streaming latency -> pipeline is MISALIGNED" severity failure;

        if n_consist >= 1 then
            report "PASS: streaming aligned at latency " & integer'image(found_off) severity note;
        end if;

        report "Simulation completed." severity note;
        wait;
    end process;

end architecture;

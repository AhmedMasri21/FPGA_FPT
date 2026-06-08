-- Streaming reference-accuracy testbench.
-- Reads complex_vectors.txt (ar ai br bi ref_yr ref_yi, hex), streams all
-- vectors back-to-back, and compares DSP / no-DSP outputs against the
-- reference within 1 LSB (same criterion as tb_complex_dsp_vs_nodsp_fileio),
-- and DSP vs no-DSP exactly. Prints pass/fail counts.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;
library std;
use std.textio.all;

entity tb_ref_check is
end entity;

architecture sim of tb_ref_check is
    constant N      : integer := 16;
    constant FM     : integer := 18;  --FMVALUE
    constant GG     : integer := 4;   --GGVALUE
    constant SW     : integer := 10;  --SWVALUE
    constant LAT    : integer := 22;     -- output offset from input-register edge
    constant MAXV   : integer := 10040;  -- >= vectors + LAT + margin
    constant MAXIN  : integer := 10008;  -- number of input vectors to read

    signal clk   : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal ar, ai, br, bi : std_logic_vector(N-1 downto 0) := (others=>'0');
    signal yr_dsp, yi_dsp, yr_nodsp, yi_nodsp : std_logic_vector(N-1 downto 0);

    type varr is array(0 to MAXV-1) of std_logic_vector(N-1 downto 0);
begin
    clk <= not clk after 5 ns;

    dut_dsp : entity work.posit_complex_gauss_dsp_top
        generic map (N => N, FM => FM, SCALE_W => SW, G => GG)
        port map (clk=>clk, rst_n=>rst_n, ar=>ar, ai=>ai, br=>br, bi=>bi, yr=>yr_dsp, yi=>yi_dsp);
    dut_nodsp : entity work.posit_complex_gauss_nodsp_top
        generic map (N => N, FM => FM, SCALE_W => SW, G => GG)
        port map (clk=>clk, rst_n=>rst_n, ar=>ar, ai=>ai, br=>br, bi=>bi, yr=>yr_nodsp, yi=>yi_nodsp);

    stim : process
        file vf : text open read_mode is "complex_vectors.txt";
        variable L : line;
        variable v_ar,v_ai,v_br,v_bi,v_ryr,v_ryi : std_logic_vector(N-1 downto 0);
        variable a_ar,a_ai,a_br,a_bi,a_ryr,a_ryi : varr;
        variable tyr,tyi,nyr,nyi : varr;
        variable count : integer := 0;
        variable dsp_ref_fail, nodsp_ref_fail, impl_fail : integer := 0;
        variable ridx : integer;
    begin
        -- read all vectors
        while (not endfile(vf)) and (count < MAXIN) loop
            readline(vf, L);
            hread(L, v_ar); hread(L, v_ai); hread(L, v_br); hread(L, v_bi);
            hread(L, v_ryr); hread(L, v_ryi);
            a_ar(count):=v_ar; a_ai(count):=v_ai; a_br(count):=v_br; a_bi(count):=v_bi;
            a_ryr(count):=v_ryr; a_ryi(count):=v_ryi;
            count := count + 1;
        end loop;

        rst_n <= '0';
        for i in 1 to 10 loop wait until rising_edge(clk); end loop;
        rst_n <= '1';
        wait until rising_edge(clk);

        -- stream and record
        for t in 0 to count + LAT + 4 loop
            if t < count then
                ar<=a_ar(t); ai<=a_ai(t); br<=a_br(t); bi<=a_bi(t);
            else
                ar<=(others=>'0'); ai<=(others=>'0'); br<=(others=>'0'); bi<=(others=>'0');
            end if;
            wait until rising_edge(clk);
            wait for 1 ns;
            if t < MAXV then
                tyr(t):=yr_dsp; tyi(t):=yi_dsp; nyr(t):=yr_nodsp; nyi(t):=yi_nodsp;
            end if;
        end loop;

        -- compare: output for input i is at index i+LAT
        for i in 0 to count-1 loop
            ridx := i + LAT;
            if (tyr(ridx) /= nyr(ridx)) or (tyi(ridx) /= nyi(ridx)) then
                impl_fail := impl_fail + 1;
            end if;
            if (abs(signed('0'&tyr(ridx)) - signed('0'&a_ryr(i))) > 1) or
               (abs(signed('0'&tyi(ridx)) - signed('0'&a_ryi(i))) > 1) then
                dsp_ref_fail := dsp_ref_fail + 1;
            end if;
            if (abs(signed('0'&nyr(ridx)) - signed('0'&a_ryr(i))) > 1) or
               (abs(signed('0'&nyi(ridx)) - signed('0'&a_ryi(i))) > 1) then
                nodsp_ref_fail := nodsp_ref_fail + 1;
            end if;
        end loop;

        report "=== ref check ===" severity note;
        report "vectors            = " & integer'image(count) severity note;
        report "DSP vs noDSP fails = " & integer'image(impl_fail) severity note;
        report "DSP vs ref  fails  = " & integer'image(dsp_ref_fail) severity note;
        report "noDSP vs ref fails = " & integer'image(nodsp_ref_fail) severity note;
        report "RESULT_LINE impl=" & integer'image(impl_fail) &
               " dspref=" & integer'image(dsp_ref_fail) &
               " nodspref=" & integer'image(nodsp_ref_fail) severity note;
        wait;
    end process;
end architecture;

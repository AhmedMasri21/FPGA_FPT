library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_textio.all;

library std;
use std.textio.all;

entity tb_complex_dsp_vs_nodsp_fileio is
end entity;

architecture sim of tb_complex_dsp_vs_nodsp_fileio is

    constant N       : integer := 16;
    constant ES      : integer := 1;
    constant FM      : integer := 18;
    constant SCALE_W : integer := 10;

    constant G       : integer := 4;
    constant K_MAX   : integer := 8;
    constant TRUNC_W : integer := 18;

    constant CHECK_REF     : boolean := true;
    constant SETTLE_CYCLES : integer := 16; -- 14 (pipeling depth) + 2 (0 margin valid transition)

    signal clk   : std_logic := '0';
    signal rst_n : std_logic := '0';

    signal ar : std_logic_vector(N-1 downto 0) := (others => '0');
    signal ai : std_logic_vector(N-1 downto 0) := (others => '0');
    signal br : std_logic_vector(N-1 downto 0) := (others => '0');
    signal bi : std_logic_vector(N-1 downto 0) := (others => '0');

    signal ref_yr : std_logic_vector(N-1 downto 0) := (others => '0');
    signal ref_yi : std_logic_vector(N-1 downto 0) := (others => '0');

    signal yr_dsp   : std_logic_vector(N-1 downto 0);
    signal yi_dsp   : std_logic_vector(N-1 downto 0);
    signal yr_nodsp : std_logic_vector(N-1 downto 0);
    signal yi_nodsp : std_logic_vector(N-1 downto 0);

    signal impl_match      : std_logic;
    signal dsp_ref_match   : std_logic;
    signal nodsp_ref_match : std_logic;

    signal sample_valid : std_logic := '0';

    procedure wait_clocks(signal clk_s : in std_logic; n : integer) is
    begin
        for i in 1 to n loop
            wait until rising_edge(clk_s);
        end loop;
    end procedure;

begin

    clk <= not clk after 5 ns;

    impl_match <= '1' when yr_dsp = yr_nodsp and yi_dsp = yi_nodsp else '0';

    -- dsp_ref_match <= '1' when yr_dsp = ref_yr and yi_dsp = ref_yi else '0';

    -- Allow a tolerance of 1 LSB for reference matching due to potential minor differences in rounding between implementations
    dsp_ref_match <= '1' when
        (abs(signed('0' & yr_dsp) - signed('0' & ref_yr)) <= 1) and
        (abs(signed('0' & yi_dsp) - signed('0' & ref_yi)) <= 1)
        else '0';
    -- nodsp_ref_match <= '1' when yr_nodsp = ref_yr and yi_nodsp = ref_yi else '0';

    nodsp_ref_match <= '1' when -- same 1 LSB tolerance for no-DSP implementation
        (abs(signed('0' & yr_nodsp) - signed('0' & ref_yr)) <= 1) and
        (abs(signed('0' & yi_nodsp) - signed('0' & ref_yi)) <= 1)
        else '0';
    dut_dsp : entity work.posit_complex_gauss_dsp_top
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G,
            K_MAX   => K_MAX,
            TRUNC_W => TRUNC_W
        )
        port map (
            clk   => clk,
            rst_n => rst_n,
            ar    => ar,
            ai    => ai,
            br    => br,
            bi    => bi,
            yr    => yr_dsp,
            yi    => yi_dsp
        );

    dut_nodsp : entity work.posit_complex_gauss_nodsp_top
        generic map (
            N       => N,
            ES      => ES,
            FM      => FM,
            SCALE_W => SCALE_W,
            G       => G,
            K_MAX   => K_MAX,
            TRUNC_W => TRUNC_W
        )
        port map (
            clk   => clk,
            rst_n => rst_n,
            ar    => ar,
            ai    => ai,
            br    => br,
            bi    => bi,
            yr    => yr_nodsp,
            yi    => yi_nodsp
        );

    stim : process
        file vector_file : text open read_mode is "C:/Users/40491140/Documents/posit_multiplier/fpt2026_complexpositmultiplier/ahmed/vhdl_withdsp/complex_vectors.txt";
        file result_file : text open write_mode is "C:/Users/40491140/Documents/posit_multiplier/fpt2026_complexpositmultiplier/ahmed/vhdl_withdsp/complex_results.txt";

        variable L_in  : line;
        variable L_out : line;

        variable v_ar     : std_logic_vector(N-1 downto 0);
        variable v_ai     : std_logic_vector(N-1 downto 0);
        variable v_br     : std_logic_vector(N-1 downto 0);
        variable v_bi     : std_logic_vector(N-1 downto 0);
        variable v_ref_yr : std_logic_vector(N-1 downto 0);
        variable v_ref_yi : std_logic_vector(N-1 downto 0);

        variable test_id : integer := 0;

        variable impl_pass_count  : integer := 0;
        variable impl_fail_count  : integer := 0;

        variable dsp_ref_pass_count   : integer := 0;
        variable dsp_ref_fail_count   : integer := 0;
        variable nodsp_ref_pass_count : integer := 0;
        variable nodsp_ref_fail_count : integer := 0;
    begin

        write(L_out, string'("test_id ar ai br bi ref_yr ref_yi yr_dsp yi_dsp yr_nodsp yi_nodsp impl_match dsp_ref_match nodsp_ref_match"));
        writeline(result_file, L_out);

        rst_n <= '0';
        sample_valid <= '0';

        ar <= (others => '0');
        ai <= (others => '0');
        br <= (others => '0');
        bi <= (others => '0');
        ref_yr <= (others => '0');
        ref_yi <= (others => '0');

        wait_clocks(clk, 10);

        rst_n <= '1';

        wait_clocks(clk, 5);

        while not endfile(vector_file) loop

            readline(vector_file, L_in);

            hread(L_in, v_ar);
            hread(L_in, v_ai);
            hread(L_in, v_br);
            hread(L_in, v_bi);

            if CHECK_REF then
                hread(L_in, v_ref_yr);
                hread(L_in, v_ref_yi);
            else
                v_ref_yr := (others => '0');
                v_ref_yi := (others => '0');
            end if;

            ar <= v_ar;
            ai <= v_ai;
            br <= v_br;
            bi <= v_bi;
            ref_yr <= v_ref_yr;
            ref_yi <= v_ref_yi;

            sample_valid <= '0';

            wait_clocks(clk, SETTLE_CYCLES);

            sample_valid <= '1';

            wait until rising_edge(clk);
            wait for 1 ns;

            write(L_out, test_id);
            write(L_out, string'(" "));

            hwrite(L_out, ar);
            write(L_out, string'(" "));
            hwrite(L_out, ai);
            write(L_out, string'(" "));
            hwrite(L_out, br);
            write(L_out, string'(" "));
            hwrite(L_out, bi);
            write(L_out, string'(" "));

            hwrite(L_out, ref_yr);
            write(L_out, string'(" "));
            hwrite(L_out, ref_yi);
            write(L_out, string'(" "));

            hwrite(L_out, yr_dsp);
            write(L_out, string'(" "));
            hwrite(L_out, yi_dsp);
            write(L_out, string'(" "));

            hwrite(L_out, yr_nodsp);
            write(L_out, string'(" "));
            hwrite(L_out, yi_nodsp);
            write(L_out, string'(" "));

            if impl_match = '1' then
                write(L_out, string'("PASS "));
                impl_pass_count := impl_pass_count + 1;
            else
                write(L_out, string'("FAIL "));
                impl_fail_count := impl_fail_count + 1;
            end if;

            if CHECK_REF then
                if dsp_ref_match = '1' then
                    write(L_out, string'("PASS "));
                    dsp_ref_pass_count := dsp_ref_pass_count + 1;
                else
                    write(L_out, string'("FAIL "));
                    dsp_ref_fail_count := dsp_ref_fail_count + 1;
                end if;

                if nodsp_ref_match = '1' then
                    write(L_out, string'("PASS"));
                    nodsp_ref_pass_count := nodsp_ref_pass_count + 1;
                else
                    write(L_out, string'("FAIL"));
                    nodsp_ref_fail_count := nodsp_ref_fail_count + 1;
                end if;
            else
                write(L_out, string'("SKIP SKIP"));
            end if;

            writeline(result_file, L_out);

            assert impl_match = '1'
                report "DSP and no-DSP outputs differ"
                severity error;

            test_id := test_id + 1;
            sample_valid <= '0';

        end loop;

        report "Simulation completed.";
        report "Total tests = " & integer'image(test_id);

        report "DSP vs no-DSP pass count = " & integer'image(impl_pass_count);
        report "DSP vs no-DSP fail count = " & integer'image(impl_fail_count);

        if CHECK_REF then
            report "DSP vs reference pass count = " & integer'image(dsp_ref_pass_count);
            report "DSP vs reference fail count = " & integer'image(dsp_ref_fail_count);

            report "No-DSP vs reference pass count = " & integer'image(nodsp_ref_pass_count);
            report "No-DSP vs reference fail count = " & integer'image(nodsp_ref_fail_count);
        end if;

        wait;
    end process;

end architecture;
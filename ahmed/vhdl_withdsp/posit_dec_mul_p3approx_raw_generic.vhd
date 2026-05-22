library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;

entity posit_dec_mul_p3approx_raw_generic is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10;
        G       : integer := 4;
        K_MAX   : integer := 8
    );
    port (
        clk   : in std_logic;
        rst_n : in std_logic;

        s1_valid  : in std_logic;
        s1_sign   : in std_logic;
        s1_e_base : in signed(SCALE_W-1 downto 0);
        s1_raw_mag: in unsigned(FM+G downto 0);

        s2_valid  : in std_logic;
        s2_sign   : in std_logic;
        s2_e_base : in signed(SCALE_W-1 downto 0);
        s2_raw_mag: in unsigned(FM+G downto 0);

        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic
    );
end entity;

architecture rtl of posit_dec_mul_p3approx_raw_generic is

    constant RAW_W : integer := FM + G + 1;
    constant OUT_W : integer := RAW_W + K_MAX + 2;
    constant REF_W : integer := FM - 1 + G;
    constant K_W_RAW : integer := ceil_log2(RAW_W);
    constant K_W_OUT : integer := ceil_log2(OUT_W);

    signal lod_raw_k_s     : unsigned(K_W_RAW-1 downto 0);
    signal lod_raw_valid_s : std_logic;

    signal lod_out_k_s     : unsigned(K_W_OUT-1 downto 0);
    signal lod_out_valid_s : std_logic;

    signal v_r1 : std_logic;
    signal so_r1 : std_logic;
    signal ebase_r1 : signed(SCALE_W-1 downto 0);
    signal s1mag_r1 : unsigned(RAW_W-1 downto 0);
    signal k1_r1 : integer;

    signal v_r2 : std_logic;
    signal so_r2 : std_logic;
    signal ebase_r2 : signed(SCALE_W-1 downto 0);
    signal t1_r2 : unsigned(OUT_W-1 downto 0);

    signal v_r3 : std_logic;
    signal so_r3 : std_logic;
    signal ebase_r3 : signed(SCALE_W-1 downto 0);
    signal sum_r3 : unsigned(OUT_W-1 downto 0);

begin

    u_lod_raw : entity work.lod_generic
        generic map (
            W   => RAW_W,
            K_W => K_W_RAW
        )
        port map (
            x     => s2_raw_mag,
            k     => lod_raw_k_s,
            valid => lod_raw_valid_s
        );

    u_lod_out : entity work.lod_generic
        generic map (
            W   => OUT_W,
            K_W => K_W_OUT
        )
        port map (
            x     => sum_r3,
            k     => lod_out_k_s,
            valid => lod_out_valid_s
        );

    -- Stage 1: latch raw inputs and compute effective k.
    process(clk, rst_n)
        variable k_tmp_v : integer;
        variable k_eff_v : integer;
    begin
        if rst_n = '0' then
            v_r1     <= '0';
            so_r1    <= '0';
            ebase_r1 <= (others => '0');
            s1mag_r1 <= (others => '0');
            k1_r1    <= 0;

        elsif rising_edge(clk) then
            if s1_valid = '1' and s2_valid = '1' and s1_raw_mag /= 0 and s2_raw_mag /= 0 then
                v_r1 <= '1';
            else
                v_r1 <= '0';
            end if;

            so_r1    <= s1_sign xor s2_sign;
            ebase_r1 <= s1_e_base + s2_e_base;
            s1mag_r1 <= s1_raw_mag;

            if lod_raw_valid_s = '0' then
                k1_r1 <= 0;
            else
                k_tmp_v := to_integer(lod_raw_k_s);
                k_eff_v := k_tmp_v - REF_W;

                if k_eff_v > K_MAX then
                    k1_r1 <= K_MAX;
                elsif k_eff_v < -K_MAX then
                    k1_r1 <= -K_MAX;
                else
                    k1_r1 <= k_eff_v;
                end if;
            end if;
        end if;
    end process;

    -- Stage 2: dominant shift.
    process(clk, rst_n)
        variable s1ext_v : unsigned(OUT_W-1 downto 0);
    begin
        if rst_n = '0' then
            v_r2     <= '0';
            so_r2    <= '0';
            ebase_r2 <= (others => '0');
            t1_r2    <= (others => '0');

        elsif rising_edge(clk) then
            v_r2     <= v_r1;
            so_r2    <= so_r1;
            ebase_r2 <= ebase_r1;

            s1ext_v := resize(s1mag_r1, OUT_W);

            if k1_r1 >= 0 then
                t1_r2 <= shift_left(s1ext_v, k1_r1);
            else
                t1_r2 <= shift_right(s1ext_v, -k1_r1);
            end if;
        end if;
    end process;

    -- Stage 3: add secondary half term.
    process(clk, rst_n)
    begin
        if rst_n = '0' then
            v_r3     <= '0';
            so_r3    <= '0';
            ebase_r3 <= (others => '0');
            sum_r3   <= (others => '0');

        elsif rising_edge(clk) then
            v_r3     <= v_r2;
            so_r3    <= so_r2;
            ebase_r3 <= ebase_r2;
            sum_r3   <= t1_r2 + shift_right(t1_r2, 1);
        end if;
    end process;

    -- Stage 4: normalise to decoded format.
    process(clk, rst_n)
        variable shift_v : integer;
        variable norm_v  : unsigned(OUT_W-1 downto 0);
        variable eo_tmp_v : integer;
    begin
        if rst_n = '0' then
            so <= '0';
            eo <= (others => '0');
            mo <= (others => '0');
            zo <= '1';
            no <= '0';

        elsif rising_edge(clk) then

            if v_r3 = '0' or sum_r3 = 0 then
                so <= '0';
                eo <= (others => '0');
                mo <= (others => '0');
                zo <= '1';
                no <= '0';

            else
                so <= so_r3;
                zo <= '0';
                no <= '0';

                if lod_out_valid_s = '1' then
                    shift_v := to_integer(lod_out_k_s) - (FM - 1);

                    if shift_v > 0 then
                        norm_v := shift_right(sum_r3, shift_v);
                    elsif shift_v < 0 then
                        norm_v := shift_left(sum_r3, -shift_v);
                    else
                        norm_v := sum_r3;
                    end if;

                    mo <= norm_v(FM-1 downto 0);

                    -- This follows the original scaling idea.
                    eo_tmp_v := to_integer(ebase_r3) + shift_v - G;
                    eo <= to_signed(eo_tmp_v, SCALE_W);
                else
                    so <= '0';
                    eo <= (others => '0');
                    mo <= (others => '0');
                    zo <= '1';
                    no <= '0';
                end if;
            end if;
        end if;
    end process;

end architecture;
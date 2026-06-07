-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 2.0  (timing-closing rewrite)
--
-- Description:
-- Generic Exact Decoded POSIT Multiplier.
-- This module can be used in synthesis or simulation depending on the value of the USE_DSP generic.
-- If USE_DSP is true, it will use the DSP-based multiplier, which is intended for synthesis.
-- If USE_DSP is false, it will use the shift-add multiplier, which is intended for simulation and comparison against the DSP version.
--
-- v2.0: now a CLOCKED, fully pipelined module.
--   * The mantissa multiply is pipelined inside the DSP slice
--     (latency = MUL_LAT, default 3).
--   * The sign / scale / zero / NaR side-band is delayed by the same
--     MUL_LAT cycles so it realigns with the registered product.
--   * The post-multiply normalisation (single shift + scale fix-up)
--     gets its own output register stage.
--
--   TOTAL LATENCY = MUL_LAT + 1 cycles (default 4).
--
--   The arithmetic is bit-identical to v1.0; only register placement
--   changed. The previous version was purely combinational (latency 0)
--   and left the DSP unregistered, which was the Fmax-limiting path.
-- ============================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity posit_dec_mul_exact_generic is
    generic (
        FM      : integer := 18;
        SCALE_W : integer := 10;
        USE_DSP : boolean := true;
        MUL_LAT : integer := 3
    );
    port (
        clk : in  std_logic;
        rst_n : in std_logic;

        sa : in  std_logic;
        ea : in  signed(SCALE_W-1 downto 0);
        ma : in  unsigned(FM-1 downto 0);
        za : in  std_logic;
        na : in  std_logic;

        sb : in  std_logic;
        eb : in  signed(SCALE_W-1 downto 0);
        mb : in  unsigned(FM-1 downto 0);
        zb : in  std_logic;
        nb : in  std_logic;

        so : out std_logic;
        eo : out signed(SCALE_W-1 downto 0);
        mo : out unsigned(FM-1 downto 0);
        zo : out std_logic;
        no : out std_logic
    );
end entity;

architecture rtl of posit_dec_mul_exact_generic is

    signal prod_s : unsigned(2*FM-1 downto 0);

    -- Combinational side-band computed from the module inputs.
    signal so_c   : std_logic;
    signal z_c    : std_logic;
    signal n_c    : std_logic;
    signal esum_c : signed(SCALE_W-1 downto 0);

    -- Side-band pipeline, MUL_LAT deep, to realign with prod_s.
    type sl_pipe_t  is array (0 to MUL_LAT-1) of std_logic;
    type esum_pipe_t is array (0 to MUL_LAT-1) of signed(SCALE_W-1 downto 0);

    signal so_p   : sl_pipe_t   := (others => '0');
    signal z_p    : sl_pipe_t   := (others => '0');
    signal n_p    : sl_pipe_t   := (others => '0');
    signal esum_p : esum_pipe_t := (others => (others => '0'));

begin

    -- ------------------------------------------------------------
    -- Pipelined mantissa multiplier (DSP or no-DSP).
    -- ------------------------------------------------------------
    gen_dsp : if USE_DSP generate
        u_mul : entity work.unsigned_mul_dsp_generic
            generic map (W => FM, MUL_LAT => MUL_LAT)
            port map (clk => clk, rst_n => rst_n, a => ma, b => mb, p => prod_s);
    end generate;

    gen_nodsp : if not USE_DSP generate
        u_mul : entity work.unsigned_mul_nodsp_generic
            generic map (W => FM, MUL_LAT => MUL_LAT)
            port map (clk => clk, rst_n => rst_n, a => ma, b => mb, p => prod_s);
    end generate;

    -- ------------------------------------------------------------
    -- Side-band: sign, exponent sum, zero / NaR flags.
    -- ------------------------------------------------------------
    so_c   <= sa xor sb;
    z_c    <= za or zb;
    n_c    <= na or nb;
    esum_c <= ea + eb;

    process(clk, rst_n)
    begin
        if rst_n = '0' then
            so_p   <= (others => '0');
            z_p    <= (others => '0');
            n_p    <= (others => '0');
            esum_p <= (others => (others => '0'));

        elsif rising_edge(clk) then
            so_p(0)   <= so_c;
            z_p(0)    <= z_c;
            n_p(0)    <= n_c;
            esum_p(0) <= esum_c;

            for i in 1 to MUL_LAT-1 loop
                so_p(i)   <= so_p(i-1);
                z_p(i)    <= z_p(i-1);
                n_p(i)    <= n_p(i-1);
                esum_p(i) <= esum_p(i-1);
            end loop;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Output stage: normalisation + register (latency MUL_LAT+1).
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable tmp_v : unsigned(FM downto 0);
    begin
        if rst_n = '0' then
            so <= '0';
            eo <= (others => '0');
            mo <= (others => '0');
            zo <= '0';
            no <= '0';

        elsif rising_edge(clk) then
            so <= so_p(MUL_LAT-1);
            eo <= (others => '0');
            mo <= (others => '0');
            zo <= '0';
            no <= '0';

            if n_p(MUL_LAT-1) = '1' then
                no <= '1';

            elsif z_p(MUL_LAT-1) = '1' then
                zo <= '1';

            else
                -- Restore mantissa fixed-point scale.
                tmp_v := resize(shift_right(prod_s, FM-1), FM+1);

                -- Exact multiplication only needs one normalisation check.
                if tmp_v(FM) = '1' then
                    mo <= tmp_v(FM downto 1);
                    eo <= esum_p(MUL_LAT-1) + 1;
                else
                    mo <= tmp_v(FM-1 downto 0);
                    eo <= esum_p(MUL_LAT-1);
                end if;
            end if;
        end if;
    end process;

end architecture;

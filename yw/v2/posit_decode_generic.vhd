-- Queen's University Belfast
-- Authort: Yun Wu
-- Date: 07/06/2026
-- Version: 2.0  (timing-closing rewrite)
-- Description:
-- Generic POSIT Decoder. It can be used for any posit configuration by setting the generics.
-- Default values are set for POSIT16,1.
--
-- v2.0: now a CLOCKED, 2-stage pipeline (latency 2).
--   Stage 1 : sign, zero/NaR detect, magnitude (two's-complement),
--             regime run-length + terminator position + k.
--   Stage 2 : exponent extraction, scale, mantissa assembly.
--
--   The original single combinational cone (negate -> regime priority
--   loop -> variable mantissa shift) was a top Fmax limiter. Splitting
--   it into two registered stages breaks that path. The arithmetic is
--   bit-identical; only register placement changed. LATENCY rises from
--   the old "combinational + external register" (1) to 2, and the
--   top-level removes its own external decode register to compensate.
-- ============================================================


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.posit_utils_pkg.all;

entity posit_decode_generic is
    generic (
        N       : integer := 16;
        ES      : integer := 1;
        FM      : integer := 18;
        SCALE_W : integer := 10
    );
    port (
        clk      : in  std_logic;
        rst_n    : in  std_logic;
        p        : in  std_logic_vector(N-1 downto 0);
        sign     : out std_logic;
        scale    : out signed(SCALE_W-1 downto 0);
        mant_mag : out unsigned(FM-1 downto 0);
        is_zero  : out std_logic;
        is_nar   : out std_logic
    );
end entity;

architecture rtl of posit_decode_generic is

    -- Stage 1 -> Stage 2 pipeline registers.
    signal sign_r1    : std_logic := '0';
    signal zero_r1    : std_logic := '0';
    signal nar_r1     : std_logic := '0';
    signal mag_r1     : unsigned(N-1 downto 0) := (others => '0');
    signal termpos_r1 : integer range -1 to N := -1;
    signal k_r1       : integer range -N to N := 0;

begin

    -- ------------------------------------------------------------
    -- Stage 1: sign / zero / NaR, magnitude, regime decode.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable mag_v        : unsigned(N-1 downto 0);
        variable nar_v        : std_logic_vector(N-1 downto 0);
        variable regime_bit_v : std_logic;
        variable run_len_v    : integer;
        variable term_pos_v   : integer;
        variable k_v          : integer;
    begin
        if rst_n = '0' then
            sign_r1    <= '0';
            zero_r1    <= '0';
            nar_r1     <= '0';
            mag_r1     <= (others => '0');
            termpos_r1 <= -1;
            k_r1       <= 0;

        elsif rising_edge(clk) then
            sign_r1    <= p(N-1);
            zero_r1    <= '0';
            nar_r1     <= '0';
            mag_r1     <= (others => '0');
            termpos_r1 <= -1;
            k_r1       <= 0;

            nar_v := (others => '0');
            nar_v(N-1) := '1';

            if unsigned(p) = 0 then
                zero_r1 <= '1';

            elsif p = nar_v then
                nar_r1 <= '1';

            else
                -- Negative posit values are converted to positive magnitude.
                if p(N-1) = '1' then
                    mag_v := unsigned(not p) + 1;
                else
                    mag_v := unsigned(p);
                end if;

                -- Regime decoding.
                regime_bit_v := mag_v(N-2);
                run_len_v    := 1;
                term_pos_v   := -1;

                for i in N-3 downto 0 loop
                    if term_pos_v = -1 then
                        if mag_v(i) = regime_bit_v then
                            run_len_v := run_len_v + 1;
                        else
                            term_pos_v := i;
                        end if;
                    end if;
                end loop;

                if regime_bit_v = '1' then
                    k_v := run_len_v - 1;
                else
                    k_v := -run_len_v;
                end if;

                mag_r1     <= mag_v;
                termpos_r1 <= term_pos_v;
                k_r1       <= k_v;
            end if;
        end if;
    end process;

    -- ------------------------------------------------------------
    -- Stage 2: exponent, scale, mantissa assembly + output register.
    -- ------------------------------------------------------------
    process(clk, rst_n)
        variable exp_v       : integer;
        variable scale_int_v : integer;
        variable bit_idx_v   : integer;
        variable mant_v      : unsigned(FM-1 downto 0);
    begin
        if rst_n = '0' then
            sign     <= '0';
            scale    <= (others => '0');
            mant_mag <= (others => '0');
            is_zero  <= '0';
            is_nar   <= '0';

        elsif rising_edge(clk) then
            sign     <= sign_r1;
            scale    <= (others => '0');
            mant_mag <= (others => '0');
            is_zero  <= zero_r1;
            is_nar   <= nar_r1;

            if zero_r1 = '0' and nar_r1 = '0' then
                -- Exponent extraction.
                exp_v     := 0;
                bit_idx_v := termpos_r1 - 1;

                for e in 0 to ES-1 loop
                    exp_v := exp_v * 2;

                    if bit_idx_v >= 0 then
                        if mag_r1(bit_idx_v) = '1' then
                            exp_v := exp_v + 1;
                        end if;
                        bit_idx_v := bit_idx_v - 1;
                    end if;
                end loop;

                -- Generic posit scale.
                scale_int_v := k_r1 * pow2(ES) + exp_v;
                scale <= to_signed(scale_int_v, SCALE_W);

                -- Mantissa with hidden leading one.
                mant_v := (others => '0');
                mant_v(FM-1) := '1';

                for j in FM-2 downto 0 loop
                    if bit_idx_v >= 0 then
                        mant_v(j) := mag_r1(bit_idx_v);
                        bit_idx_v := bit_idx_v - 1;
                    else
                        mant_v(j) := '0';
                    end if;
                end loop;

                mant_mag <= mant_v;
            end if;
        end if;
    end process;

end architecture;

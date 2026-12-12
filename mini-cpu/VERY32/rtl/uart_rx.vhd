library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- 8-N-1 UART receiver. The two-flop synchronizer reduces metastability risk.
entity uart_rx is
    generic (
        CLK_FREQ_HZ : positive := 100_000_000;
        BAUD_RATE   : positive := 115_200
    );
    port (
        clk         : in  std_logic;
        rst         : in  std_logic;
        rx          : in  std_logic;
        data_out    : out std_logic_vector(7 downto 0);
        data_valid  : out std_logic
    );
end entity;

architecture rtl of uart_rx is
    constant CLKS_PER_BIT : positive := CLK_FREQ_HZ / BAUD_RATE;
    type state_t is (IDLE, START_BIT, DATA_BITS, STOP_BIT);
    signal state      : state_t := IDLE;
    signal rx_meta    : std_logic := '1';
    signal rx_sync    : std_logic := '1';
    signal sample_cnt : natural range 0 to CLKS_PER_BIT := 0;
    signal bit_index  : natural range 0 to 7 := 0;
    signal shift_reg  : std_logic_vector(7 downto 0) := (others => '0');
    signal data_reg   : std_logic_vector(7 downto 0) := (others => '0');
    signal valid_reg  : std_logic := '0';
begin
    assert CLK_FREQ_HZ >= BAUD_RATE * 16
        report "uart_rx requires at least sixteen clock cycles per UART bit"
        severity failure;

    data_out <= data_reg;
    data_valid <= valid_reg;

    process (clk)
    begin
        if rising_edge(clk) then
            rx_meta <= rx;
            rx_sync <= rx_meta;

            if rst = '1' then
                state <= IDLE;
                rx_meta <= '1';
                rx_sync <= '1';
                sample_cnt <= 0;
                bit_index <= 0;
                shift_reg <= (others => '0');
                data_reg <= (others => '0');
                valid_reg <= '0';
            else
                valid_reg <= '0';
                case state is
                    when IDLE =>
                        if rx_sync = '0' then
                            sample_cnt <= CLKS_PER_BIT / 2;
                            state <= START_BIT;
                        end if;

                    when START_BIT =>
                        if sample_cnt = 0 then
                            if rx_sync = '0' then
                                sample_cnt <= CLKS_PER_BIT - 1;
                                bit_index <= 0;
                                state <= DATA_BITS;
                            else
                                state <= IDLE; -- false start
                            end if;
                        else
                            sample_cnt <= sample_cnt - 1;
                        end if;

                    when DATA_BITS =>
                        if sample_cnt = 0 then
                            shift_reg(bit_index) <= rx_sync; -- UART transmits LSB first
                            sample_cnt <= CLKS_PER_BIT - 1;
                            if bit_index = 7 then
                                state <= STOP_BIT;
                            else
                                bit_index <= bit_index + 1;
                            end if;
                        else
                            sample_cnt <= sample_cnt - 1;
                        end if;

                    when STOP_BIT =>
                        if sample_cnt = 0 then
                            if rx_sync = '1' then
                                data_reg <= shift_reg;
                                valid_reg <= '1';
                            end if;
                            state <= IDLE;
                        else
                            sample_cnt <= sample_cnt - 1;
                        end if;
                end case;
            end if;
        end if;
    end process;
end architecture;

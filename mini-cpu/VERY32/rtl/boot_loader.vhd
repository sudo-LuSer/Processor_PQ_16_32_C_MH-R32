library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Generic UART image loader.
-- Wire format: 4-byte big-endian word count, followed by that many DATA_WIDTH-bit
-- words, each transmitted most-significant byte first. UART bytes are 8-N-1.
entity boot_loader is
    generic (
        DATA_WIDTH  : positive := 32;
        ADDR_WIDTH  : positive := 8;
        RAM_SIZE    : positive := 256;
        CLK_FREQ_HZ : positive := 100_000_000;
        BAUD_RATE   : positive := 115_200
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        rx        : in  std_logic;
        wr_en     : out std_logic;
        wr_addr   : out std_logic_vector(ADDR_WIDTH - 1 downto 0);
        wr_data   : out std_logic_vector(DATA_WIDTH - 1 downto 0);
        boot_done : out std_logic;
        boot_error: out std_logic
    );
end entity;

architecture rtl of boot_loader is
    constant BYTES_PER_WORD : positive := DATA_WIDTH / 8;
    type state_t is (HEADER, PAYLOAD, DONE, ERROR_STATE);
    signal state : state_t := HEADER;

    signal rx_byte        : std_logic_vector(7 downto 0);
    signal rx_valid       : std_logic;
    signal header_shift   : std_logic_vector(31 downto 0) := (others => '0');
    signal header_index   : natural range 0 to 3 := 0;
    signal expected_words : unsigned(31 downto 0) := (others => '0');
    signal words_written  : unsigned(31 downto 0) := (others => '0');
    signal word_shift     : std_logic_vector(DATA_WIDTH - 1 downto 0) := (others => '0');
    signal byte_index     : natural range 0 to BYTES_PER_WORD - 1 := 0;
    signal wr_en_reg      : std_logic := '0';
    signal wr_addr_reg    : std_logic_vector(ADDR_WIDTH - 1 downto 0) := (others => '0');
    signal wr_data_reg    : std_logic_vector(DATA_WIDTH - 1 downto 0) := (others => '0');
begin
    assert DATA_WIDTH >= 16 and (DATA_WIDTH mod 8) = 0
        report "boot_loader DATA_WIDTH must be a multiple of eight and at least 16"
        severity failure;
    assert ADDR_WIDTH <= 32
        report "boot_loader ADDR_WIDTH must not exceed 32"
        severity failure;
    check_small_address_width: if ADDR_WIDTH < 31 generate
        assert RAM_SIZE <= (2 ** ADDR_WIDTH)
            report "RAM_SIZE does not fit in ADDR_WIDTH"
            severity failure;
    end generate;

    wr_en <= wr_en_reg;
    wr_addr <= wr_addr_reg;
    wr_data <= wr_data_reg;
    boot_done <= '1' when state = DONE else '0';
    boot_error <= '1' when state = ERROR_STATE else '0';

    receiver : entity work.uart_rx
        generic map (
            CLK_FREQ_HZ => CLK_FREQ_HZ,
            BAUD_RATE   => BAUD_RATE
        )
        port map (
            clk        => clk,
            rst        => rst,
            rx         => rx,
            data_out   => rx_byte,
            data_valid => rx_valid
        );

    process (clk)
        variable assembled_word : std_logic_vector(DATA_WIDTH - 1 downto 0);
        variable received_count : unsigned(31 downto 0);
        variable next_word_count : unsigned(31 downto 0);
    begin
        if rising_edge(clk) then
            wr_en_reg <= '0';
            if rst = '1' then
                state <= HEADER;
                header_shift <= (others => '0');
                header_index <= 0;
                expected_words <= (others => '0');
                words_written <= (others => '0');
                word_shift <= (others => '0');
                byte_index <= 0;
                wr_addr_reg <= (others => '0');
                wr_data_reg <= (others => '0');
            elsif rx_valid = '1' then
                case state is
                    when HEADER =>
                        header_shift <= header_shift(23 downto 0) & rx_byte;
                        if header_index = 3 then
                            received_count := unsigned(header_shift(23 downto 0) & rx_byte);
                            if received_count = to_unsigned(0, 32) or received_count > to_unsigned(RAM_SIZE, 32) then
                                state <= ERROR_STATE;
                            else
                                expected_words <= received_count;
                                state <= PAYLOAD;
                            end if;
                            header_index <= 0;
                        else
                            header_index <= header_index + 1;
                        end if;

                    when PAYLOAD =>
                        assembled_word := word_shift(DATA_WIDTH - 9 downto 0) & rx_byte;
                        word_shift <= assembled_word;
                        if byte_index = BYTES_PER_WORD - 1 then
                            wr_data_reg <= assembled_word;
                            wr_addr_reg <= std_logic_vector(resize(words_written, ADDR_WIDTH));
                            wr_en_reg <= '1';
                            next_word_count := words_written + to_unsigned(1, 32);
                            words_written <= next_word_count;
                            byte_index <= 0;
                            word_shift <= (others => '0');
                            if next_word_count = expected_words then
                                state <= DONE;
                            end if;
                        else
                            byte_index <= byte_index + 1;
                        end if;

                    when DONE =>
                        null;

                    when ERROR_STATE =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture;

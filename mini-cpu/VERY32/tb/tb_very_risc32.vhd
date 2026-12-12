library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use work.very_risc32_pkg.all;

entity tb_very_risc32 is
end entity;

architecture sim of tb_very_risc32 is
    constant CLK_PERIOD : time := 1 us;
    constant CLK_HZ     : positive := 1_000_000;
    constant BAUD       : positive := 10_000;
    constant BIT_TIME   : time := CLK_PERIOD * (CLK_HZ / BAUD);

    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal rx        : std_logic := '1';
    signal tx        : std_logic;
    signal boot_done : std_logic;
    signal halted    : std_logic;
    signal fault     : std_logic;
    signal result    : std_logic_vector(31 downto 0);

    function encode_r(op : opcode_t; rd, rs1, rs2 : natural) return word_t is
    begin
        return op & std_logic_vector(to_unsigned(rd, 4)) &
                   std_logic_vector(to_unsigned(rs1, 4)) &
                   std_logic_vector(to_unsigned(rs2, 4)) &
                   "00000000000000";
    end function;

    function encode_i(op : opcode_t; rd, rs1 : natural; imm : natural) return word_t is
    begin
        return op & std_logic_vector(to_unsigned(rd, 4)) &
                   std_logic_vector(to_unsigned(rs1, 4)) &
                   std_logic_vector(to_unsigned(imm, 18));
    end function;
begin
    clk <= not clk after CLK_PERIOD / 2;

    dut : entity work.VERY_RISC32
        generic map (
            PROGRAM_WORDS      => 64,
            PROGRAM_ADDR_WIDTH => 6,
            DATA_WORDS         => 64,
            CLK_FREQ_HZ        => CLK_HZ,
            UART_BAUD_RATE     => BAUD
        )
        port map (
            clk       => clk,
            rst       => rst,
            rx        => rx,
            tx        => tx,
            boot_done => boot_done,
            halted    => halted,
            fault     => fault,
            result    => result
        );

    stimulus : process
        procedure send_uart_byte(signal uart_line : out std_logic;
                                 constant value : in std_logic_vector(7 downto 0)) is
        begin
            uart_line <= '0'; -- start bit
            wait for BIT_TIME;
            for i in 0 to 7 loop
                uart_line <= value(i);
                wait for BIT_TIME;
            end loop;
            uart_line <= '1'; -- stop bit
            wait for BIT_TIME;
        end procedure;

        procedure send_word(signal uart_line : out std_logic; constant value : in word_t) is
        begin
            send_uart_byte(uart_line, value(31 downto 24));
            send_uart_byte(uart_line, value(23 downto 16));
            send_uart_byte(uart_line, value(15 downto 8));
            send_uart_byte(uart_line, value(7 downto 0));
        end procedure;
    begin
        wait for 20 * CLK_PERIOD;
        rst <= '0';
        wait for 10 * CLK_PERIOD;

        -- Image header: nine 32-bit instructions, big endian.
        send_word(rx, x"00000009");
        -- Exercise positive and negative division, MUL, ADD, SUB and MOV.
        send_word(rx, encode_i(OP_ORI, 1, 0, 7));
        send_word(rx, encode_i(OP_ORI, 2, 0, 5));
        send_word(rx, encode_r(OP_MUL, 3, 1, 2));
        send_word(rx, encode_r(OP_DIV, 4, 3, 2));
        send_word(rx, encode_r(OP_ADD, 5, 4, 2));
        send_word(rx, encode_r(OP_SUB, 6, 0, 3)); -- r6 = -35
        send_word(rx, encode_r(OP_DIV, 7, 6, 2)); -- r7 = -7 (signed, truncates toward zero)
        send_word(rx, encode_r(OP_MOV, 15, 7, 0));
        send_word(rx, OP_HALT & "00000000000000000000000000");

        wait until boot_done = '1' for 1000 * BIT_TIME;
        assert boot_done = '1' report "boot loader did not complete" severity failure;
        wait until halted = '1' for 1000 * CLK_PERIOD;
        assert halted = '1' report "CPU did not halt" severity failure;
        assert fault = '0' report "CPU reported a fault" severity failure;
        assert result = x"FFFFFFF9"
            report "unexpected result: expected -7, got " & to_hstring(result)
            severity failure;

        report "VERY-RISC-32 smoke test passed (MUL, signed DIV, ADD, SUB, MOV, UART boot)" severity note;
        stop;
        wait;
    end process;
end architecture;

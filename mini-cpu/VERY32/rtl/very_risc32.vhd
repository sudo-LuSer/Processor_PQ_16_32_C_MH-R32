library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.very_risc32_pkg.all;

-- Standalone 32-bit execution core with a UART program loader.
-- Instruction addresses and data-memory addresses are word addressed.
entity VERY_RISC32 is
    generic (
        PROGRAM_WORDS      : positive := 256;
        PROGRAM_ADDR_WIDTH : positive := 8;
        DATA_WORDS         : positive := 256;
        CLK_FREQ_HZ        : positive := 100_000_000;
        UART_BAUD_RATE     : positive := 115_200
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        rx        : in  std_logic;
        tx        : out std_logic;
        boot_done : out std_logic;
        halted    : out std_logic;
        fault     : out std_logic;
        result    : out std_logic_vector(31 downto 0)
    );
end entity;

architecture rtl of VERY_RISC32 is
    type program_mem_t is array (0 to PROGRAM_WORDS - 1) of word_t;
    type data_mem_t is array (0 to DATA_WORDS - 1) of word_t;
    type register_file_t is array (0 to 15) of word_t;
    type state_t is (WAIT_BOOT, FETCH, EXECUTE, DIVIDE, HALTED_STATE, FAULT_STATE);

    signal program_memory : program_mem_t := (others => (others => '0'));
    signal data_memory    : data_mem_t := (others => (others => '0'));
    signal registers      : register_file_t := (others => (others => '0'));
    signal pc             : unsigned(31 downto 0) := (others => '0');
    signal instruction    : word_t := (others => '0');
    signal state          : state_t := WAIT_BOOT;

    signal loader_wr_en   : std_logic;
    signal loader_wr_addr : std_logic_vector(PROGRAM_ADDR_WIDTH - 1 downto 0);
    signal loader_wr_data : std_logic_vector(31 downto 0);
    signal loader_done    : std_logic;
    signal loader_error   : std_logic;

    -- Iterative signed restoring divider: 32 cycles per DIV instruction.
    signal div_dividend    : unsigned(31 downto 0) := (others => '0');
    signal div_divisor     : unsigned(31 downto 0) := (others => '0');
    signal div_quotient    : unsigned(31 downto 0) := (others => '0');
    signal div_remainder   : unsigned(32 downto 0) := (others => '0');
    signal div_count       : natural range 0 to 31 := 0;
    signal div_destination : natural range 0 to 15 := 0;
    signal div_negative    : std_logic := '0';
begin
    assert PROGRAM_ADDR_WIDTH <= 32
        report "PROGRAM_ADDR_WIDTH must not exceed 32"
        severity failure;
    check_small_program_address_width: if PROGRAM_ADDR_WIDTH < 31 generate
        assert PROGRAM_WORDS <= (2 ** PROGRAM_ADDR_WIDTH)
            report "PROGRAM_WORDS does not fit in PROGRAM_ADDR_WIDTH"
            severity failure;
    end generate;

    tx <= '1'; -- TX remains idle; the loader protocol is host-to-FPGA.
    boot_done <= loader_done;
    halted <= '1' when state = HALTED_STATE or state = FAULT_STATE else '0';
    fault <= '1' when state = FAULT_STATE or loader_error = '1' else '0';
    result <= registers(15);

    loader : entity work.boot_loader
        generic map (
            DATA_WIDTH  => 32,
            ADDR_WIDTH  => PROGRAM_ADDR_WIDTH,
            RAM_SIZE    => PROGRAM_WORDS,
            CLK_FREQ_HZ => CLK_FREQ_HZ,
            BAUD_RATE   => UART_BAUD_RATE
        )
        port map (
            clk        => clk,
            rst        => rst,
            rx         => rx,
            wr_en      => loader_wr_en,
            wr_addr    => loader_wr_addr,
            wr_data    => loader_wr_data,
            boot_done  => loader_done,
            boot_error => loader_error
        );

    -- Program RAM has a single writer (the boot loader). It is not cleared on
    -- reset because the CPU is held in WAIT_BOOT until a complete new image arrives.
    process (clk)
        variable address_index : natural;
    begin
        if rising_edge(clk) then
            if loader_wr_en = '1' then
                address_index := to_integer(unsigned(loader_wr_addr));
                if address_index < PROGRAM_WORDS then
                    program_memory(address_index) <= loader_wr_data;
                end if;
            end if;
        end if;
    end process;

    process (clk)
        variable opcode         : opcode_t;
        variable rd_idx         : natural range 0 to 15;
        variable rs1_idx        : natural range 0 to 15;
        variable rs2_idx        : natural range 0 to 15;
        variable imm_ext        : signed(31 downto 0);
        variable result_v       : word_t;
        variable product_v      : unsigned(63 downto 0);
        variable effective_addr : signed(31 downto 0);
        variable rem_next       : unsigned(32 downto 0);
        variable dividend_next  : unsigned(31 downto 0);
        variable quotient_next  : unsigned(31 downto 0);
        variable final_quotient : unsigned(31 downto 0);
        variable abs_a          : unsigned(31 downto 0);
        variable abs_b          : unsigned(31 downto 0);
        variable pc_index       : natural;
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state <= WAIT_BOOT;
                pc <= (others => '0');
                instruction <= (others => '0');
                registers <= (others => (others => '0'));
                div_dividend <= (others => '0');
                div_divisor <= (others => '0');
                div_quotient <= (others => '0');
                div_remainder <= (others => '0');
                div_count <= 0;
                div_destination <= 0;
                div_negative <= '0';
            else
                case state is
                    when WAIT_BOOT =>
                        if loader_error = '1' then
                            state <= FAULT_STATE;
                        elsif loader_done = '1' then
                            pc <= (others => '0');
                            state <= FETCH;
                        end if;

                    when FETCH =>
                        if pc >= to_unsigned(PROGRAM_WORDS, 32) then
                            state <= FAULT_STATE;
                        else
                            pc_index := to_integer(pc);
                            instruction <= program_memory(pc_index);
                            pc <= pc + to_unsigned(1, 32);
                            state <= EXECUTE;
                        end if;

                    when EXECUTE =>
                        opcode := instruction(31 downto 26);
                        rd_idx := to_integer(unsigned(instruction(25 downto 22)));
                        rs1_idx := to_integer(unsigned(instruction(21 downto 18)));
                        rs2_idx := to_integer(unsigned(instruction(17 downto 14)));
                        imm_ext := resize(signed(instruction(17 downto 0)), 32);
                        result_v := (others => '0');

                        case opcode is
                            when OP_NOP =>
                                state <= FETCH;

                            when OP_ADD =>
                                result_v := std_logic_vector(unsigned(registers(rs1_idx)) + unsigned(registers(rs2_idx)));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_SUB =>
                                result_v := std_logic_vector(unsigned(registers(rs1_idx)) - unsigned(registers(rs2_idx)));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_MUL =>
                                product_v := unsigned(registers(rs1_idx)) * unsigned(registers(rs2_idx));
                                result_v := std_logic_vector(product_v(31 downto 0));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_DIV =>
                                if registers(rs2_idx) = x"00000000" then
                                    state <= FAULT_STATE; -- deterministic divide-by-zero trap
                                else
                                    if registers(rs1_idx)(31) = '1' then
                                        abs_a := unsigned(not registers(rs1_idx)) + to_unsigned(1, 32);
                                    else
                                        abs_a := unsigned(registers(rs1_idx));
                                    end if;
                                    if registers(rs2_idx)(31) = '1' then
                                        abs_b := unsigned(not registers(rs2_idx)) + to_unsigned(1, 32);
                                    else
                                        abs_b := unsigned(registers(rs2_idx));
                                    end if;
                                    div_dividend <= abs_a;
                                    div_divisor <= abs_b;
                                    div_quotient <= (others => '0');
                                    div_remainder <= (others => '0');
                                    div_count <= 0;
                                    div_destination <= rd_idx;
                                    div_negative <= registers(rs1_idx)(31) xor registers(rs2_idx)(31);
                                    state <= DIVIDE;
                                end if;

                            when OP_AND =>
                                result_v := registers(rs1_idx) and registers(rs2_idx);
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_OR =>
                                result_v := registers(rs1_idx) or registers(rs2_idx);
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_XOR =>
                                result_v := registers(rs1_idx) xor registers(rs2_idx);
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_NOR =>
                                result_v := not (registers(rs1_idx) or registers(rs2_idx));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_NOT =>
                                result_v := not registers(rs1_idx);
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_MOV =>
                                if rd_idx /= 0 then registers(rd_idx) <= registers(rs1_idx); end if;
                                state <= FETCH;

                            when OP_ADDI =>
                                result_v := std_logic_vector(unsigned(registers(rs1_idx)) + unsigned(imm_ext));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_LUI =>
                                result_v := instruction(13 downto 0) & "000000000000000000";
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_ORI =>
                                result_v := registers(rs1_idx) or std_logic_vector(resize(unsigned(instruction(17 downto 0)), 32));
                                if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                state <= FETCH;

                            when OP_LD =>
                                effective_addr := signed(registers(rs1_idx)) + imm_ext;
                                if effective_addr(31) = '1' or effective_addr >= to_signed(DATA_WORDS, 32) then
                                    state <= FAULT_STATE;
                                else
                                    result_v := data_memory(to_integer(effective_addr));
                                    if rd_idx /= 0 then registers(rd_idx) <= result_v; end if;
                                    state <= FETCH;
                                end if;

                            when OP_ST =>
                                effective_addr := signed(registers(rs1_idx)) + imm_ext;
                                if effective_addr(31) = '1' or effective_addr >= to_signed(DATA_WORDS, 32) then
                                    state <= FAULT_STATE;
                                else
                                    data_memory(to_integer(effective_addr)) <= registers(rd_idx);
                                    state <= FETCH;
                                end if;

                            when OP_BEQ =>
                                if registers(rd_idx) = registers(rs1_idx) then
                                    pc <= unsigned(signed(pc) + imm_ext);
                                end if;
                                state <= FETCH;

                            when OP_BNE =>
                                if registers(rd_idx) /= registers(rs1_idx) then
                                    pc <= unsigned(signed(pc) + imm_ext);
                                end if;
                                state <= FETCH;

                            when OP_BLT =>
                                if signed(registers(rd_idx)) < signed(registers(rs1_idx)) then
                                    pc <= unsigned(signed(pc) + imm_ext);
                                end if;
                                state <= FETCH;

                            when OP_BGE =>
                                if signed(registers(rd_idx)) >= signed(registers(rs1_idx)) then
                                    pc <= unsigned(signed(pc) + imm_ext);
                                end if;
                                state <= FETCH;

                            when OP_JMP =>
                                pc <= resize(unsigned(instruction(25 downto 0)), 32);
                                state <= FETCH;

                            when OP_HALT =>
                                state <= HALTED_STATE;

                            when others =>
                                state <= FAULT_STATE;
                        end case;

                    when DIVIDE =>
                        rem_next := div_remainder(31 downto 0) & div_dividend(31);
                        dividend_next := div_dividend(30 downto 0) & '0';
                        quotient_next := div_quotient(30 downto 0) & '0';
                        if rem_next >= ('0' & div_divisor) then
                            rem_next := rem_next - ('0' & div_divisor);
                            quotient_next(0) := '1';
                        end if;
                        div_remainder <= rem_next;
                        div_dividend <= dividend_next;
                        div_quotient <= quotient_next;
                        if div_count = 31 then
                            final_quotient := quotient_next;
                            if div_negative = '1' then
                                final_quotient := unsigned(not final_quotient) + to_unsigned(1, 32);
                            end if;
                            if div_destination /= 0 then
                                registers(div_destination) <= std_logic_vector(final_quotient);
                            end if;
                            state <= FETCH;
                        else
                            div_count <= div_count + 1;
                        end if;

                    when HALTED_STATE =>
                        null;

                    when FAULT_STATE =>
                        null;
                end case;
            end if;
        end if;
    end process;
end architecture;

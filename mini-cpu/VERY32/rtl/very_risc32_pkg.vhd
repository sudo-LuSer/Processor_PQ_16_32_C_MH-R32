library ieee;
use ieee.std_logic_1164.all;

package very_risc32_pkg is
    subtype word_t is std_logic_vector(31 downto 0);
    subtype opcode_t is std_logic_vector(5 downto 0);

    constant OP_NOP  : opcode_t := "000000";
    constant OP_ADD  : opcode_t := "000001";
    constant OP_SUB  : opcode_t := "000010";
    constant OP_MUL  : opcode_t := "000011";
    constant OP_DIV  : opcode_t := "000100";
    constant OP_AND  : opcode_t := "000101";
    constant OP_OR   : opcode_t := "000110";
    constant OP_XOR  : opcode_t := "000111";
    constant OP_NOR  : opcode_t := "001000";
    constant OP_NOT  : opcode_t := "001001";
    constant OP_MOV  : opcode_t := "001010";
    constant OP_ADDI : opcode_t := "001011";
    constant OP_LUI  : opcode_t := "001100";
    constant OP_ORI  : opcode_t := "001101";
    constant OP_LD   : opcode_t := "010000";
    constant OP_ST   : opcode_t := "010001";
    constant OP_BEQ  : opcode_t := "010010";
    constant OP_BNE  : opcode_t := "010011";
    constant OP_BLT  : opcode_t := "010100";
    constant OP_BGE  : opcode_t := "010101";
    constant OP_JMP  : opcode_t := "010110";
    constant OP_HALT : opcode_t := "111111";
end package;

package body very_risc32_pkg is
end package body;

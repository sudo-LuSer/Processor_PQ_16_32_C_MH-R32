# VERY-RISC-32

This directory contains a clean 32-bit successor to the original 16-bit teaching CPU. The legacy 16-bit sources are kept intact under \`mini-cpu/VHDL\` and \`mini-cpu/VIVADO\`; the new implementation does not silently mix 16-bit and 32-bit source files in the old Vivado project.

## Architecture

- 32-bit fixed-width instructions and datapath.
- 16 general-purpose 32-bit registers. \`r0\` is hardwired to zero; \`r15\` is the C \`return\` value.
- Separate program and data memories, both word addressed.
- Fetch/execute state machine, with an iterative 32-cycle signed divider.
- Signed \`DIV\` truncates toward zero. Divide by zero enters the fault state. \`MUL\` returns the low 32 bits of the product.
- The CPU starts only after the boot loader has received a complete, valid image.

### Instruction encoding

All instructions are 32 bits. \`opcode = instruction[31:26]\`.

| Format | Fields |
|---|---|
| R | \`opcode[31:26] rd[25:22] rs1[21:18] rs2[17:14] reserved[13:0]\` |
| I | \`opcode[31:26] rd[25:22] rs1[21:18] immediate[17:0]\` |
| Branch | \`opcode[31:26] lhs[25:22] rhs[21:18] signed_PC_relative_offset[17:0]\` |
| Jump | \`opcode[31:26] absolute_word_address[25:0]\` |

The 18-bit I-format immediate is sign-extended by \`ADDI\`, \`LD\`, \`ST\` and branches. \`LUI\` loads \`instruction[13:0]\` into bits 31:18; \`ORI\` supplies the low 18 bits. This pair constructs any 32-bit literal.

| Opcode | Mnemonic | Operation |
|---:|---|---|
| \`00\` | NOP | no operation |
| \`01\` | ADD | \`rd = rs1 + rs2\` |
| \`02\` | SUB | \`rd = rs1 - rs2\` |
| \`03\` | MUL | \`rd = (rs1 * rs2) mod 2^32\` |
| \`04\` | DIV | signed \`rd = rs1 / rs2\` |
| \`05\`–\`08\` | AND/OR/XOR/NOR | bitwise operations |
| \`09\` | NOT | \`rd = ~rs1\` |
| \`0A\` | MOV | \`rd = rs1\` |
| \`0B\` | ADDI | \`rd = rs1 + sign_extend(imm18)\` |
| \`0C\` | LUI | load upper 14 bits |
| \`0D\` | ORI | \`rd = rs1 OR zero_extend(imm18)\` |
| \`10\` | LD | load \`rd\` from \`data[rs1 + imm18]\` |
| \`11\` | ST | store \`rd\` to \`data[rs1 + imm18]\` |
| \`12\`–\`15\` | BEQ/BNE/BLT/BGE | signed comparisons, PC-relative branch |
| \`16\` | JMP | absolute word-address jump |
| \`3F\` | HALT | halt the processor |

\`LD\`/\`ST\` and branch displacements use **word** addresses, not byte addresses. The compiler currently keeps scalar source variables in registers; load/store are available to hand-written assembly and future compiler extensions.

## UART boot image

The boot loader is generic in \`DATA_WIDTH\`, \`ADDR_WIDTH\` and \`RAM_SIZE\` (the CPU top instantiates it for 32-bit words). The wire protocol is:

1. Four bytes containing the instruction count, most-significant byte first.
2. Exactly that many words, each transmitted most-significant byte first.
3. Each UART byte is 8-N-1, least-significant bit first on the wire.

The loader rejects a zero-length image or a count larger than the program RAM. It asserts \`boot_done\` only after the last word has been accepted. The \`tx\` output is held idle high; this first protocol is host-to-FPGA and does not implement acknowledgements or readback.

## mini-C compiler

\`compiler/veryc.cpp\` is a C++17 lexer, recursive-descent parser and code generator. It supports:

- \`int main()\` / \`int main(void)\` / \`void main()\`;
- up to eight scalar \`int\` variables (no shadowing), decimal and hexadecimal constants;
- assignments and arithmetic expressions with unary \`+\`/\`-\`, \`+\`, \`-\`, \`*\`, \`/\`;
- \`if\` / \`else\`, \`while\`, comparisons \`==\`, \`!=\`, \`<\`, \`<=\`, \`>\` and \`>=\`;
- \`return expression;\`, line and block comments.

It deliberately does not claim to implement ISO C: arrays, pointers, functions/recursion, structs, floating point, \`for\`, \`break\`, logical \`&&\`/\`||\`, and the standard library are not supported. \`int\` is a signed 32-bit two's-complement value; arithmetic wraps modulo 2^32 in the hardware. Signed division truncates toward zero. Division by zero traps the CPU. The compiler emits diagnostics with source line and column.

Build and compile:

\`\`\`sh
cd mini-cpu/VERY32
make compiler
./build/veryc tests/smoke.c -o smoke.bin --hex smoke.hex
\`\`\`

The \`.bin\` file is directly accepted by the UART loader: 4-byte big-endian word count followed by 32-bit big-endian instructions. The optional \`.hex\` file contains one 8-digit hexadecimal instruction per line for inspection or memory initialization.

Send an image with:

\`\`\`sh
python3 -m pip install pyserial
python3 tools/send_program.py smoke.bin /dev/ttyUSB0 --baud 115200
\`\`\`

## Verification

\`\`\`sh
make test-compiler
make test-rtl   # requires GHDL with VHDL-2008 support
\`\`\`

The compiler tests compile sample mini-C programs, check the image framing and execute the generated instructions in a small software ISA model. The RTL test bench sends a real UART image to the CPU and checks the \`MUL\`, iterative \`DIV\`, \`ADD\`, \`MOV\` and halt/result path.

For Vivado, run \`vivado -mode batch -source create_project.tcl\`, then add the board-specific XDC pin assignments for the clock, UART and debug outputs.

# VERY-RISC Processor (16-bit legacy + 32-bit evolution)

The repository started as a 16-bit Von Neumann teaching processor in VHDL. A separate, coherent **VERY-RISC-32** implementation is now provided under [`mini-cpu/VERY32`](mini-cpu/VERY32/README.md), while the original 16-bit RTL and Vivado project are preserved under `mini-cpu/VHDL` and `mini-cpu/VIVADO`.

## VERY-RISC-32

The new target has a 32-bit datapath and fixed-width instruction set, 16 general-purpose registers, a multi-cycle signed divider, `MUL`, `DIV`, `MOV`, arithmetic and bitwise operations, conditional branches, load/store, and a generic-width UART boot loader instantiated for 32-bit program words.

A C++17 mini-C compiler (`veryc`) supports integer variables, arithmetic expressions, `if/else`, `while`, comparisons and `return`. Its output is a UART-ready binary image containing a 32-bit word count followed by 32-bit big-endian instructions.

See [`mini-cpu/VERY32/README.md`](mini-cpu/VERY32/README.md) for the ISA, boot protocol, supported mini-C subset, build instructions and tests.

## Original 16-bit implementation

The historical 16-bit CPU, its original compiler experiments, FPGA constraints and Vivado project remain available. The new 32-bit RTL is deliberately isolated from those source files because the instruction encoding, datapath and boot protocol are not binary-compatible.

## Author

Nasr-allah HITAR  
Encadrant : Camille LEROUX (madellimac)

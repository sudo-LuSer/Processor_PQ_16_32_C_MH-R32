CXX ?= g++
GHDL ?= ghdl
CXXFLAGS ?= -std=c++17 -Wall -Wextra -Wpedantic -Werror -O2

RTL = rtl/very_risc32_pkg.vhd rtl/uart_rx.vhd rtl/boot_loader.vhd rtl/very_risc32.vhd

.PHONY: all compiler test-compiler test-rtl clean
all: compiler

compiler: build/veryc

build/veryc: compiler/veryc.cpp
	@mkdir -p build
	$(CXX) $(CXXFLAGS) $< -o $@

test-compiler:
	./tests/run_compiler_tests.sh

test-rtl:
	$(GHDL) -a --std=08 $(RTL) tb/tb_very_risc32.vhd
	$(GHDL) -e --std=08 tb_very_risc32
	$(GHDL) -r --std=08 tb_very_risc32 --assert-level=error

clean:
	rm -rf build work-obj08.cf tb_very_risc32

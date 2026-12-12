# `veryc`

`veryc.cpp` is the C++17 mini-C frontend/backend for VERY-RISC-32. The historical regex-based 16-bit translator is no longer the compiler entry point; `mini-cpu/PROG/COMPILER/Tiny_Compilo.cpp` now forwards to this implementation for compatibility with the old build path.

```sh
g++ -std=c++17 -Wall -Wextra -Wpedantic -O2 veryc.cpp -o veryc
./veryc ../tests/smoke.c -o smoke.bin --hex smoke.hex
```

The compiler is intentionally a small, documented C subset rather than a claim of full C conformance. See the parent README for the supported grammar and machine-image format.

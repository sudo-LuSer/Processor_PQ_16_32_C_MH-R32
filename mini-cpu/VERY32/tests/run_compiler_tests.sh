#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${TMPDIR:-/tmp}/very-risc32-compiler-tests"
mkdir -p "$BUILD"

g++ -std=c++17 -Wall -Wextra -Wpedantic -Werror -O2 \
  "$ROOT/compiler/veryc.cpp" -o "$BUILD/veryc"

for source in "$ROOT"/tests/*.c; do
  base="$(basename "$source" .c)"
  "$BUILD/veryc" "$source" -o "$BUILD/$base.bin" --hex "$BUILD/$base.hex"
  python3 - "$BUILD/$base.bin" "$BUILD/$base.hex" "$base" <<'PY'
import pathlib, sys
binary = pathlib.Path(sys.argv[1]).read_bytes()
hex_path = pathlib.Path(sys.argv[2])
name = sys.argv[3]
assert len(binary) >= 8 and len(binary) % 4 == 0
count = int.from_bytes(binary[:4], "big")
assert len(binary) == 4 + 4 * count, (len(binary), count)
words = [int.from_bytes(binary[i:i+4], "big") for i in range(4, len(binary), 4)]
assert words[-1] >> 26 == 0x3F, "compiler must append an implicit HALT"
hex_words = hex_path.read_text().splitlines()
assert len(hex_words) == count
assert all(len(word) == 8 for word in hex_words)

MASK = 0xFFFFFFFF
regs = [0] * 16
pc = 0
for _ in range(10000):
    assert 0 <= pc < len(words), f"PC escaped program in {name}: {pc}"
    ins = words[pc]
    pc += 1
    op = ins >> 26
    rd, rs1, rs2 = (ins >> 22) & 15, (ins >> 18) & 15, (ins >> 14) & 15
    imm = ins & 0x3FFFF
    simm = imm - (1 << 18) if imm & (1 << 17) else imm
    a, b = regs[rs1], regs[rs2]
    sa = a - (1 << 32) if a & (1 << 31) else a
    sb = b - (1 << 32) if b & (1 << 31) else b
    if op == 0x00: pass
    elif op == 0x01: regs[rd] = (a + b) & MASK
    elif op == 0x02: regs[rd] = (a - b) & MASK
    elif op == 0x03: regs[rd] = (a * b) & MASK
    elif op == 0x04:
        assert sb != 0
        q = abs(sa) // abs(sb)
        if (sa < 0) != (sb < 0): q = -q
        regs[rd] = q & MASK
    elif op == 0x05: regs[rd] = a & b
    elif op == 0x06: regs[rd] = a | b
    elif op == 0x07: regs[rd] = a ^ b
    elif op == 0x08: regs[rd] = ~(a | b) & MASK
    elif op == 0x09: regs[rd] = ~a & MASK
    elif op == 0x0A: regs[rd] = a
    elif op == 0x0B: regs[rd] = (a + simm) & MASK
    elif op == 0x0C: regs[rd] = (ins & 0x3FFF) << 18
    elif op == 0x0D: regs[rd] = a | imm
    elif op == 0x12:
        if regs[rd] == regs[rs1]: pc += simm
    elif op == 0x13:
        if regs[rd] != regs[rs1]: pc += simm
    elif op == 0x14:
        x = regs[rd] - (1 << 32) if regs[rd] & (1 << 31) else regs[rd]
        y = regs[rs1] - (1 << 32) if regs[rs1] & (1 << 31) else regs[rs1]
        if x < y: pc += simm
    elif op == 0x15:
        x = regs[rd] - (1 << 32) if regs[rd] & (1 << 31) else regs[rd]
        y = regs[rs1] - (1 << 32) if regs[rs1] & (1 << 31) else regs[rs1]
        if x >= y: pc += simm
    elif op == 0x16: pc = ins & 0x3FFFFFF
    elif op == 0x3F:
        expected = {
            "smoke": 7,
            "early_return": 9,
            "negative_div": 0xFFFFFFF9,
            "conditions": 5,
            "high_constant": 0xA5B6C7D8,
        }[name]
        assert regs[15] == expected, (name, regs[15], expected)
        break
    else: raise AssertionError(f"unsupported opcode in test: {op:#x}")
    regs[0] = 0
else:
    raise AssertionError(f"program did not halt: {name}")
PY
done

echo "Compiler tests passed (encoding, branches, arithmetic and return values)."

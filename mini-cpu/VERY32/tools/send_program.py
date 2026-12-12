#!/usr/bin/env python3
"""Send a VERY-RISC-32 binary image to the UART boot loader."""
import argparse
from pathlib import Path
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, help="binary image produced by veryc")
    parser.add_argument("port", help="serial port, e.g. /dev/ttyUSB0 or COM5")
    parser.add_argument("--baud", type=int, default=115200)
    args = parser.parse_args()

    image = args.image.read_bytes()
    if len(image) < 8 or len(image) % 4:
        parser.error("image must contain a 4-byte word count and 32-bit instructions")
    word_count = int.from_bytes(image[:4], "big")
    if word_count == 0 or len(image) != 4 + 4 * word_count:
        parser.error("invalid image length/header")

    try:
        import serial  # type: ignore
    except ImportError:
        print("pyserial is required: python3 -m pip install pyserial", file=sys.stderr)
        return 2

    with serial.Serial(args.port, args.baud, timeout=1) as uart:
        uart.reset_input_buffer()
        uart.write(image)
        uart.flush()
    print(f"Sent {word_count} instructions ({len(image)} bytes) to {args.port}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

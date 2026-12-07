#!/usr/bin/env python3
"""mkflashimg.py <program.bin> <out.hex> [--bad-checksum] [--claim-length=<n>]

Makes a flash image for the open SoC's boot ROM from a program linked to run
at 0x2000_0000: a 16-byte header (magic "OSOC", length, checksum = sum of the
program's 32-bit words modulo 2^32, reserved 0) and the program, padded to a
multiple of 4 bytes. The output is one byte per line in hex (the format of
the flash model of the simulations); write the same bytes to the board's
flash from address 0. --bad-checksum spoils the checksum, --claim-length=<n>
writes n as the length in the header (both for the tests of the ROM's checks).
"""
import sys


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 2:
        sys.exit(__doc__)
    prog = open(args[0], "rb").read()
    prog += b"\0" * (-len(prog) % 4)
    if not 4 <= len(prog) <= 8192:
        sys.exit("mkflashimg.py: program is %d bytes (4 .. 8192)" % len(prog))
    s = sum(int.from_bytes(prog[i:i + 4], "little") for i in range(0, len(prog), 4)) & 0xFFFFFFFF
    if "--bad-checksum" in sys.argv:
        s ^= 1
    length = len(prog)
    for a in sys.argv:
        if a.startswith("--claim-length="):
            length = int(a.split("=", 1)[1], 0)
    hdr = (0x434F534F).to_bytes(4, "little") + length.to_bytes(4, "little") + s.to_bytes(4, "little") + bytes(4)
    with open(args[1], "w") as f:
        for b in hdr + prog:
            f.write("%02x\n" % b)
    print("mkflashimg.py: %d-byte program, checksum %08x" % (len(prog), s))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""mkflashimg.py -- wrap a program for the OpenFrame boot ROM's flash loader.

The boot ROM (bootrom/of_boot.c) copies a program from the development board's
SPI flash into the instruction memory when the flash starts with this header
(32-bit words, little-endian):
    +0   0x434F534E ("NSOC")
    +4   n      length of the program in bytes (padded here to a multiple of 4)
    +8   sum    the CRC-32 of the program's bytes (zlib.crc32; the one of gzip,
                PNG and Ethernet), which the ROM checks as it reads the flash
                and again over what the instruction memory then holds
    +12  ~n
    +16  the program, as it is to stand at 0x20000000

A second program can stand beside it, to be run straight from the flash
(execute in place; the chip's flash read block, rtl/of_xip_flash.v): --xip.
It is linked with openframe_xip.ld for bus address 0x70002010, which is
flash address 0x2010, and has the same header in front of it, at 0x2000, with
another first word:
    +0x2000  0x5049584E ("NXIP")
    +0x2004  n, +0x2008 the CRC-32, +0x200C ~n
    +0x2010  the program: its first two words are its stack pointer and entry
The boot ROM starts it where it would otherwise stop (no ordinary image that
it can start from the instruction memory); a debug probe can start it too.

Usage: mkflashimg.py [PROGRAM] [--xip XIPPROGRAM] [--bin OUT.bin] [--hex OUT.hex] [--max BYTES]
  PROGRAM   the program: a raw binary (objcopy -O binary), or a hex file with
            one or more bytes per line and optional @address lines (objcopy -O
            verilog, or the testbench's image.hex), chosen by the name ending
            in .hex. May be left out with --xip: the flash's first 8 kbyte are
            then erased bytes (0xFF) in the output
  --xip     the program to run from the flash, in the same forms (a hex file's
            addresses are taken relative to 0x70002010)
  --xip-max refuse such a program longer than this (default 57328: up to
            64 kbyte of flash, the size of openframe_xip.ld's region)
  --bin     the flash contents as a binary file, to write to the flash from
            address 0 (for example with flashrom, FLASH_PROG high)
  --hex     the same, one byte per line, for the simulation's flash model
  --max     refuse a program longer than this (default 4096, the instruction
            memory of the OpenFrame build)
"""
import argparse
import struct
import sys
import zlib


XIP_OFFSET = 0x2000          # where the header of a program run from the flash stands in the flash
XIP_BUS = 0x70000000         # the flash read block's window: bus address of flash address 0
XIP_MAGIC = 0x5049584E       # "NXIP"
XIP_MAX = 0x10000 - XIP_OFFSET - 16


def read_program(path, base=0):
    """The program's bytes. base: the address of its first byte, taken off a hex file's @addresses."""
    if not path.endswith(".hex"):
        with open(path, "rb") as f:
            return bytearray(f.read())
    data = bytearray()
    addr = 0
    with open(path) as f:
        for line in f:
            for tok in line.split():
                if tok.startswith("@"):
                    addr = int(tok[1:], 16) - base
                    if not 0 <= addr < (1 << 24):
                        sys.exit(f"mkflashimg: {path}: address {tok} is not in a program that starts at 0x{base:08x}")
                    continue
                if addr >= len(data):
                    data.extend(b"\x00" * (addr + 1 - len(data)))
                data[addr] = int(tok, 16)
                addr += 1
    return data


def image_from_program(prog, max_bytes=4096):
    """The flash image of a program (a bytearray, padded here to a multiple of 4): (image, note). The note is
    None, or says why the boot ROM would start this program from the flash but not from the memory. Exits with
    a message if the program is too short or too long (flashprog.py uses this as well)."""
    while len(prog) % 4:
        prog.append(0)
    n = len(prog)
    if n < 8:
        sys.exit("mkflashimg: the program is shorter than a vector table's first two words")
    if n > max_bytes:
        sys.exit(f"mkflashimg: the program is {n} bytes; the limit is {max_bytes}")
    words = struct.unpack(f"<{n // 4}I", bytes(prog))
    total = zlib.crc32(bytes(prog)) & 0xFFFFFFFF
    img = struct.pack("<4I", 0x434F534E, n, total, ~n & 0xFFFFFFFF) + bytes(prog)
    # The ROM starts a program it copied from the flash whatever its first two
    # words are, but a program it finds in the memory (loaded by a debugger or a
    # host) only when they look like a vector table: say so here if they do not.
    note = None
    sp, pc = words[0], words[1] & ~0x20000000
    if (sp & 0xF0000003) != 0x30000000 or not pc & 1 or pc >= max_bytes:
        note = (f"stack pointer 0x{words[0]:08x}, entry 0x{words[1]:08x}: the boot ROM starts "
                "this program from the flash, but not when a debugger or a host has loaded it")
    return img, note


def xip_image_from_program(prog, max_bytes=XIP_MAX):
    """The image of a program run from the flash (a bytearray, padded here to a multiple of 4): the bytes to write
    from flash address XIP_OFFSET. Exits with a message if the program is not one linked for that place."""
    while len(prog) % 4:
        prog.append(0)
    n = len(prog)
    if n < 8:
        sys.exit("mkflashimg: the program to run from the flash is shorter than a vector table's first two words")
    if n > max_bytes:
        sys.exit(f"mkflashimg: the program to run from the flash is {n} bytes; the limit is {max_bytes}")
    sp, pc = struct.unpack_from("<2I", bytes(prog))
    lo = XIP_BUS + XIP_OFFSET + 16
    if not pc & 1 or not lo <= (pc & ~1) < lo + n or sp & 3 or sp < 0x30000000 or sp > 0xA0000000:
        sys.exit(f"mkflashimg: stack pointer 0x{sp:08x}, entry 0x{pc:08x}: not a program linked to run from the "
                 f"flash at 0x{lo:08x} (openframe_xip.ld)")
    total = zlib.crc32(bytes(prog)) & 0xFFFFFFFF
    return struct.pack("<4I", XIP_MAGIC, n, total, ~n & 0xFFFFFFFF) + bytes(prog)


def xip_check(flash, max_bytes=XIP_MAX):
    """The boot ROM's acceptance of what stands at XIP_OFFSET (flash: those bytes): None if it would start it."""
    if len(flash) < 16:
        return "shorter than the header"
    magic, n, total, ninv = struct.unpack_from("<4I", flash, 0)
    if magic != XIP_MAGIC:
        return "no header (magic 0x%08x)" % magic
    if ninv != (~n & 0xFFFFFFFF) or n < 8 or n % 4 or n > max_bytes:
        return "length %d / 0x%08x not a valid pair" % (n, ninv)
    if len(flash) < 16 + n:
        return "the flash holds fewer bytes than the header says"
    if zlib.crc32(bytes(flash[16:16 + n])) & 0xFFFFFFFF != total:
        return "the program's CRC-32 does not match the header"
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("program", nargs="?")
    ap.add_argument("--xip")
    ap.add_argument("--bin")
    ap.add_argument("--hex")
    ap.add_argument("--max", type=int, default=4096)
    ap.add_argument("--xip-max", type=int, default=XIP_MAX)
    a = ap.parse_args()
    if not a.program and not a.xip:
        ap.error("a program, or --xip with a program to run from the flash, is needed")

    img, note, n, total = b"", None, 0, 0
    if a.program:
        prog = read_program(a.program)
        img, note = image_from_program(prog, a.max)
        n = len(prog)
        total = struct.unpack_from("<I", img, 8)[0]
    if a.xip:
        if len(img) > XIP_OFFSET:
            sys.exit(f"mkflashimg: the ordinary image is {len(img)} bytes and reaches the other program's place, 0x{XIP_OFFSET:x}")
        ximg = xip_image_from_program(read_program(a.xip, XIP_BUS + XIP_OFFSET + 16), a.xip_max)
        img = img + b"\xff" * (XIP_OFFSET - len(img)) + ximg
        print(f"mkflashimg: program to run from the flash {len(ximg) - 16} bytes at flash 0x{XIP_OFFSET + 16:x}, "
              f"sum 0x{struct.unpack_from('<I', ximg, 8)[0]:08x}")
    if note:
        print(f"mkflashimg: note: {note}", file=sys.stderr)
    if a.bin:
        with open(a.bin, "wb") as f:
            f.write(img)
    if a.hex:
        with open(a.hex, "w") as f:
            f.write("".join(f"{b:02x}\n" for b in img))
    if a.program:
        print(f"mkflashimg: program {n} bytes, sum 0x{total:08x}, flash image {len(img)} bytes")
    else:
        print(f"mkflashimg: no ordinary program (0xFF up to 0x{XIP_OFFSET:x}), flash image {len(img)} bytes")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""flashprog.py -- write a program into the development board's SPI flash, through the chip.

With FLASH_PROG high the chip holds itself in reset and passes the board's USB chip's SPI lines straight
to the flash (pads 2, 3, 4 to the flash's IO0, CSB, CLK on pads 41, 39, 40, and the flash's IO1 on pad 42 back to
pad 1). This tool drives that USB chip (an FT232H, through pyftdi) as an SPI master and writes the flash image the
boot ROM loads (mkflashimg.py's format). BOARD.md, "Bringing the chip up", step 5, has the wiring.
FLASH_PROG is pad 35, header J10.6, on the chip that was made (17m, whose second sensing peripheral has its own
reference on pad 14). Below, "FLASH_PROG's pin" is that pin. ADBUS5 drives 3.3 V on whatever J12.2 is wired to, and
J10.27 is pad 14, the reference of converters 4 and 5, which 3.3 V breaks (BOARD.md, A1). So with --prog-pin ad5 it
raises FLASH_PROG only when told the pin, --strap-pin J10.6 (there is no default), and refuses otherwise, before it
opens the USB chip. --strap-pin J10.27 (FLASH_PROG on build 10 and earlier, which were never made) is refused with
the reason, whatever --prog-pin says: no pin of pads 10-17, 22 or 23 (the converters' inputs and references) is ever
named as a strap.

What it does, in order (the W25Q32JV's datasheet):
  1. the USB chip's ACBUS0 high (the board's UART buffers off: one of them drives the same data line), ACBUS1 left
     an input (it is the chip's reset), and, with --prog-pin ad5, ADBUS5 high: FLASH_PROG, wired J12.2 -> FLASH_PROG's
     pin (J10.6, above);
  2. release from deep power-down (0xAB), then the JEDEC identity (0x9F) must be EF 40 16: anything else means
     FLASH_PROG, ACBUS0 or the wiring is wrong, and the tool stops before it writes anything;
  3. status registers 1-3; block-protect bits (and CMP) and WPS (SR3 bit 2: with it set every block powers up
     locked) cleared if set; a status-register lock stops the tool;
  4. 4 kbyte sector erases (0x20) over the image, each after a write enable whose latch is checked, waiting on
     the busy bit (up to 1 s each; the datasheet's maximum is 400 ms);
  5. 256-byte page programs (0x02), the page holding the header LAST: a session that stops half way leaves no
     valid header, and the boot ROM reads "flash: no image" rather than half a program;
  6. read back (0x03) and compare, then the same header and CRC check the boot ROM makes;
  7. FLASH_PROG low (with --prog-pin ad5): the chip leaves reset and boots from the flash; ACBUS0 back to an input
     (the UART buffers on again); the USB chip released. Then open the serial port (38,400 8N1) and press RESET:
     "flash: loaded".

A program to be run straight from the flash (--xip; linked with openframe_xip.ld) is written the same way to its
own place, flash address 0x2000 (mkflashimg.py has the format), before the ordinary one; with --xip alone the
ordinary image and everything else below 0x2000 is left as it is. Writing the ordinary image alone leaves a program
at 0x2000 in place, and it stays the boot ROM's fallback: the tool says so when one is there; --erase-xip erases the
sector of its header, so that the ROM finds none. After writing a flash that holds no ordinary image, power the board
off and on: through FLASH_PROG the instruction memory keeps its old program, which the ROM would otherwise start.

Usage:
  flashprog.py [PROGRAM] [--xip XIPPROGRAM | --erase-xip] --strap-pin J10.6 [--url ftdi://ftdi:232h/1]
              [--freq 1e6] [--verify]
  flashprog.py [PROGRAM] ... --prog-pin none  FLASH_PROG set by hand; the tool drives no strap (no --strap-pin needed)
  flashprog.py PROGRAM --trace TRACE.txt     no hardware: against the flash model below; writes the SPI
                                             transactions for the gate-level bench (sim/run_gl_sim.sh FLASH=prog
                                             FLASH_TOOL=1 replays them through the chip into its flash model)
  flashprog.py --selftest                    no hardware: the tool against the flash model, normal and faulty cases
PROGRAM: a raw binary or a .hex file (as mkflashimg.py reads them), wrapped here with mkflashimg's header; or a flash
image that already starts with the header ("NSOC").

The FTDI path needs pyftdi (pip install pyftdi) and access to the USB device; close any serial terminal on the
board's port first (the FT232H has one channel: serial port or SPI, not both). Untested on hardware.
"""
import argparse
import os
import struct
import sys
import time
import zlib

sys.dont_write_bytecode = True                              # no __pycache__ left in the tree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mkflashimg  # noqa: E402  (the image format, shared with the simulation)

MAGIC = 0x434F534E
IMEM_BYTES = 4096
JEDEC_W25Q32JV = bytes([0xEF, 0x40, 0x16])
PAGE = 256
SECTOR = 4096
# timeouts with margin over the datasheet's maxima: tSE 400 ms, tPP 3 ms, tW 15 ms
T_ERASE, T_PAGE, T_WSR = 1.0, 0.05, 0.1


class FlashError(Exception):
    pass


# --------------------------------------------------------------------------------------------- the image

def flash_image(data, max_bytes=IMEM_BYTES):
    """The bytes to write from flash address 0: data as it is if it is already an image, else wrapped."""
    if len(data) >= 16 and struct.unpack_from("<I", data, 0)[0] == MAGIC:
        img = bytes(data)
        problem = rom_check(img)
        if problem:
            raise FlashError("the image's header is not valid: " + problem)
        return img
    img, _note = mkflashimg.image_from_program(bytearray(data), max_bytes)
    return img


def rom_check(flash, max_bytes=IMEM_BYTES):
    """The boot ROM's acceptance of a flash's first bytes (bootrom/of_boot.c): None if it would load them."""
    if len(flash) < 16:
        return "shorter than the header"
    magic, n, total, ninv = struct.unpack_from("<4I", flash, 0)
    if magic != MAGIC:
        return "no header (magic 0x%08x)" % magic
    if ninv != (~n & 0xFFFFFFFF) or n == 0 or n % 4 or n > max_bytes:
        return "length %d / 0x%08x not a valid pair" % (n, ninv)
    if len(flash) < 16 + n:
        return "the flash holds fewer bytes than the header says"
    if zlib.crc32(bytes(flash[16:16 + n])) & 0xFFFFFFFF != total:
        return "the program's CRC-32 does not match the header"
    return None


# --------------------------------------------------------------------------------------------- the protocol

class Flash:
    """A W25Q32JV-class SPI flash behind a port: port.xfer(out_bytes, n_in) -> bytes (chip select held for the
    whole transfer), port.sleep(seconds), port.now() -> seconds."""

    def __init__(self, port, log=None):
        self.port = port
        self.log = log or (lambda msg: None)

    def cmd(self, out, n_in=0, kind="cmd"):
        return self.port.xfer(bytes(out), n_in, kind)

    def wake(self):
        self.cmd([0xAB])
        self.port.sleep(5e-6)                               # tRES1 3 us

    def jedec(self):
        return self.cmd([0x9F], 3, "id")

    def status(self, n):
        return self.cmd([{1: 0x05, 2: 0x35, 3: 0x15}[n]], 1, "status")[0]

    def wait_ready(self, timeout, what):
        t0 = self.port.now()
        while self.status(1) & 0x01:
            if self.port.now() - t0 > timeout:
                raise FlashError("%s: the flash is still busy after %.0f ms" % (what, 1e3 * timeout))
            self.port.sleep(2e-4)

    def write_enable(self):
        self.cmd([0x06])
        if not self.status(1) & 0x02:
            raise FlashError("write enable did not set the latch (is the flash write-protected?)")

    def unprotect(self):
        sr1, sr2 = self.status(1), self.status(2)
        if sr2 & 0x01:
            raise FlashError("the status registers are locked (SR2 SRL = 1) until the flash is power-cycled")
        if sr1 & 0x7C or sr2 & 0x40:                         # BP0-2, TB, SEC; CMP
            self.log("clearing the block protection (SR1 0x%02x, SR2 0x%02x)" % (sr1, sr2))
            self.write_enable()
            self.cmd([0x01, sr1 & ~0x7C & 0xFF])
            self.wait_ready(T_WSR, "write status 1")
            self.write_enable()
            self.cmd([0x31, sr2 & ~0x40 & 0xFF])
            self.wait_ready(T_WSR, "write status 2")
            if self.status(1) & 0x7C or self.status(2) & 0x40:
                raise FlashError("the block protection did not clear")
        sr3 = self.status(3)
        if sr3 & 0x04:                                       # WPS: the individual block locks, all set at power-up
            self.log("clearing WPS (SR3 0x%02x): the individual block locks no longer apply" % sr3)
            self.write_enable()
            self.cmd([0x11, sr3 & ~0x04 & 0xFF])             # Write Status Register-3, the other bits (DRV) kept
            self.wait_ready(T_WSR, "write status 3")
            sr3 = self.status(3)
            if sr3 & 0x04:
                raise FlashError("WPS did not clear (SR3 0x%02x)" % sr3)

    def erase_sector(self, addr):
        self.write_enable()
        self.cmd([0x20, addr >> 16 & 0xFF, addr >> 8 & 0xFF, addr & 0xFF], 0, "erase")
        self.wait_ready(T_ERASE, "sector erase at 0x%06x" % addr)

    def program_page(self, addr, data):
        self.write_enable()
        self.cmd(bytes([0x02, addr >> 16 & 0xFF, addr >> 8 & 0xFF, addr & 0xFF]) + bytes(data), 0, "program")
        self.wait_ready(T_PAGE, "page program at 0x%06x" % addr)

    def read(self, addr, n):
        out = bytearray()
        while n:
            k = min(n, 1024)
            out += self.cmd([0x03, addr >> 16 & 0xFF, addr >> 8 & 0xFF, addr & 0xFF], k, "read")
            addr, n = addr + k, n - k
        return bytes(out)

    def identify(self, force=False):
        self.wake()
        ident = self.jedec()
        self.log("JEDEC identity %s" % ident.hex())
        if ident != JEDEC_W25Q32JV and not force:
            raise FlashError("JEDEC identity %s, expected ef4016: FLASH_PROG not high, the UART buffer still on "
                             "(ACBUS0), or the wiring; nothing was written" % ident.hex())
        return ident

    def write_image(self, img, base=0, check=rom_check):
        """img to flash address base (a multiple of the sector size), checked as the boot ROM checks it."""
        for a in range(0, len(img), SECTOR):
            self.erase_sector(base + a)
        pages = list(range(0, len(img), PAGE))
        for a in pages[1:] + pages[:1]:                      # the header's page last
            self.program_page(base + a, img[a:a + PAGE])
        self.verify(img, base, check)

    def verify(self, img, base=0, check=rom_check):
        back = self.read(base, len(img))
        bad = [i for i in range(len(img)) if back[i] != img[i]]
        if bad:
            raise FlashError("read back: %d of %d bytes differ, the first at 0x%06x"
                             % (len(bad), len(img), base + bad[0]))
        problem = check(back)
        if problem:
            raise FlashError("read back: the boot ROM would refuse it: " + problem)
        self.log("read back at 0x%06x: %d bytes as written; the boot ROM's check passes" % (base, len(img)))


# --------------------------------------------------------------------------------------------- the strap's pin
# FLASH_PROG's header pin, as the user states it (--strap-pin): the tool raises the strap (ADBUS5 -> J12.2) only then.
STRAP_PINS = {
    "J10.6": "the chip that was made (17m): FLASH_PROG is pad 35; J10.27 is the reference of converters 4 and 5 "
             "(pad 14), never to be wired to J12.2",
}
# Pins that must never carry the strap: refused by name, whatever --prog-pin says, so that an old wiring note or
# command line cannot drive 3.3 V into an analog pad (17m's pads 10-17, 22 and 23).
REFUSED_STRAP_PINS = {
    "J10.27": "J10.27 is pad 14 on 17m, the reference of converters 4 and 5: 3.3 V from ADBUS5 there breaks it "
              "(BOARD.md, A1). It was FLASH_PROG's pin only on build 10 and earlier, which were never made. "
              "Wire J12.2 to J10.6 (pad 35) and give --strap-pin J10.6",
}


def strap_refusal(prog_pin, strap_pin):
    """None if the tool may go on; else why it must not raise FLASH_PROG"""
    if strap_pin in REFUSED_STRAP_PINS:
        return "refusing --strap-pin %s: %s" % (strap_pin, REFUSED_STRAP_PINS[strap_pin])
    if prog_pin != "ad5" or strap_pin in STRAP_PINS:
        return None
    return ("refusing to raise FLASH_PROG: name its pin. ADBUS5 (J12.2) drives 3.3 V on whatever J12.2 is wired to: "
            "--strap-pin J10.6 for %s. 3.3 V on J10.27 breaks the reference of converters 4 and 5 "
            "(BOARD.md, A1). Wire J12.2 to the pin you name; or --prog-pin none and FLASH_PROG high by hand"
            % STRAP_PINS["J10.6"])


# --------------------------------------------------------------------------------------------- ports

class FtdiPort:
    """The board's FT232H through pyftdi: SPI on ADBUS0-3 (SCK, MOSI, MISO, CS), mode 0."""
    ACBUS0, ACBUS1, ADBUS5 = 1 << 8, 1 << 9, 1 << 5

    def __init__(self, url, freq, prog_pin):
        from pyftdi.spi import SpiController                 # pip install pyftdi (checked against 0.57)
        self.out = self.ACBUS0 | (self.ADBUS5 if prog_pin else 0)
        self.prog = prog_pin
        self.ctrl = SpiController(cs_count=1)
        # ACBUS0 high (the UART buffers off) and FLASH_PROG high from the moment the MPSSE drives its SPI pins
        self.ctrl.configure(url, frequency=freq, direction=self.out, initial=self.out)
        self.gpio = self.ctrl.get_gpio()
        self.gpio.set_direction(self.out | self.ACBUS1, self.out)   # ACBUS1 (the chip's reset) stays an input
        self.gpio.write(self.out)
        time.sleep(0.01)                                            # the chip in reset, the pass-through set
        self.spi = self.ctrl.get_port(cs=0, freq=freq, mode=0)

    def xfer(self, out, n_in, kind=""):
        return bytes(self.spi.exchange(out, n_in))

    def sleep(self, s):
        time.sleep(s)

    def now(self):
        return time.monotonic()

    def close(self):
        if self.prog:
            self.gpio.write(self.ACBUS0)                     # FLASH_PROG low: the chip boots from the flash
            time.sleep(0.01)
        self.gpio.set_direction(self.out | self.ACBUS1, 0)  # all back to inputs: the UART buffers on again
        self.ctrl.terminate()


class FlashModel:
    """A W25Q32JV as the tool sees it, for the tests: identity, status registers 1-3, write-enable latch, block
    protection (any BP bit set protects the whole array: simpler than the part, stricter for a test), WPS (SR3 bit
    2: the individual block locks, all set at power-up, so the whole array ignores erase and program; the block
    unlock commands are not modelled), deep power-down, busy times, 4 kbyte erase, page program with the page wrap,
    read."""

    def __init__(self, ident=JEDEC_W25Q32JV, powered_down=False, sr1=0, sr2=0x02, sr3=0x60, t_erase=0.045,
                 t_page=0.0007, t_wsr=0.010, size=4 << 20):
        self.mem = bytearray(b"\xff" * size)
        self.ident, self.dpd, self.sr1, self.sr2, self.sr3 = bytes(ident), powered_down, sr1, sr2, sr3
        self.t_erase, self.t_page, self.t_wsr = t_erase, t_page, t_wsr
        self.wel, self.busy_until, self.t = False, 0.0, 0.0
        self.log = []                                        # ("erase"|"program", address)

    def xfer(self, out, n_in):
        busy = self.t < self.busy_until
        op = out[0] if out else None
        if self.dpd:                                         # only 0xAB is heard; DO floats (pulled up)
            if op == 0xAB:
                self.dpd = False
            return b"\xff" * n_in
        if op in (0x05, 0x35, 0x15):
            v = {0x05: self.sr1 & 0xFC | (2 if self.wel else 0) | (1 if busy else 0), 0x35: self.sr2,
                 0x15: self.sr3}[op]
            return bytes([v]) * n_in
        if busy:
            return b"\xff" * n_in
        if op == 0x9F:
            return (self.ident + b"\xff" * n_in)[:n_in]
        if op == 0xAB:
            return b"\xff" * n_in
        if op == 0xB9:
            self.dpd = True
        elif op == 0x06:
            self.wel = True
        elif op == 0x04:
            self.wel = False
        elif op in (0x01, 0x31, 0x11) and self.wel:
            if self.sr2 & 0x01:
                pass                                         # locked: the write is ignored
            elif op == 0x01:
                self.sr1 = out[1] & 0xFC
                if len(out) > 2:
                    self.sr2 = out[2]
            elif op == 0x31:
                self.sr2 = out[1]
            else:
                self.sr3 = out[1]
            self.wel, self.busy_until = False, self.t + self.t_wsr
        elif op == 0x20 and self.wel:
            a = (out[1] << 16 | out[2] << 8 | out[3]) & ~(SECTOR - 1)
            if not self.protected():
                self.mem[a:a + SECTOR] = b"\xff" * SECTOR
                self.log.append(("erase", a))
            self.wel, self.busy_until = False, self.t + self.t_erase
        elif op == 0x02 and self.wel:
            a = out[1] << 16 | out[2] << 8 | out[3]
            if not self.protected():
                for i, b in enumerate(out[4:4 + PAGE]):
                    p = (a & ~0xFF) | ((a + i) & 0xFF)       # the address wraps inside the page
                    self.mem[p] &= b
                self.log.append(("program", a))
            self.wel, self.busy_until = False, self.t + self.t_page
        elif op == 0x03:
            a = out[1] << 16 | out[2] << 8 | out[3]
            return bytes(self.mem[(a + i) % len(self.mem)] for i in range(n_in))
        return b"\xff" * n_in

    def protected(self):
        return bool(self.sr1 & 0x1C or self.sr3 & 0x04)


class ModelPort:
    """The tool's port onto a FlashModel, with a virtual clock; records every transfer for the gate-level bench."""

    def __init__(self, model, fail_after=None):
        self.model, self.trace, self.fail_after = model, [], fail_after

    def xfer(self, out, n_in, kind=""):
        if self.fail_after is not None and len(self.trace) >= self.fail_after:
            raise FlashError("the session stopped (test)")
        self.model.t += (len(out) + n_in) * 8e-6             # 1 MHz SPI
        back = self.model.xfer(out, n_in)
        self.trace.append((bytes(out), n_in, back, kind))
        return back

    def sleep(self, s):
        self.model.t += s

    def now(self):
        return self.model.t

    def close(self):
        pass

    def write_trace(self, path):
        """One transfer a line: '<n_out> <n_in> <check>' and the bytes out, then (check = 1) the bytes the bench
        must read back. Identity and data reads are checked; status reads are not (the bench's flash model does
        its erases and programs at once)."""
        with open(path, "w") as f:
            for out, n_in, back, kind in self.trace:
                chk = 1 if kind in ("id", "read") else 0
                f.write("%d %d %d %s%s\n" % (len(out), n_in, chk, " ".join("%02x" % b for b in out),
                                             (" " + " ".join("%02x" % b for b in back)) if chk else ""))


# --------------------------------------------------------------------------------------------- the session

def xip_header(fl):
    """The length of the program to run from the flash that the flash's header at 0x2000 describes, or None."""
    magic, n, _crc, ninv = struct.unpack("<4I", fl.read(mkflashimg.XIP_OFFSET, 16))
    return n if magic == mkflashimg.XIP_MAGIC and ninv == (~n & 0xFFFFFFFF) else None


def program(port, img, force_id=False, verify_only=False, log=print, xip=None, erase_xip=False):
    """img: the ordinary image, from flash address 0 (None: leave it alone); xip: the image of a program to run
    straight from the flash, from mkflashimg.XIP_OFFSET (None: leave it alone). xip is written first. erase_xip
    (without xip): erase the sector of that program's header, so that the boot ROM finds none."""
    fl = Flash(port, log)
    fl.identify(force_id)
    if verify_only:
        if xip is not None:
            fl.verify(xip, mkflashimg.XIP_OFFSET, mkflashimg.xip_check)
        if img is not None:
            fl.verify(img)
        return
    fl.unprotect()
    if erase_xip:
        fl.erase_sector(mkflashimg.XIP_OFFSET)
        if fl.read(mkflashimg.XIP_OFFSET, 16) != b"\xff" * 16:
            raise FlashError("the sector at 0x%06x did not read erased" % mkflashimg.XIP_OFFSET)
        log("erased the sector at 0x%06x: no program to run from the flash" % mkflashimg.XIP_OFFSET)
    if xip is not None:
        fl.write_image(xip, mkflashimg.XIP_OFFSET, mkflashimg.xip_check)
    if img is not None:
        fl.write_image(img)
    if xip is None and not erase_xip:
        n = xip_header(fl)
        if n is not None:
            log("note: a program to run from the flash stands at 0x%x (%d bytes) and stays the boot ROM's fallback: "
                "--xip PROGRAM writes a new one, --erase-xip removes it" % (mkflashimg.XIP_OFFSET, n))


def selftest():
    prog = bytes(struct.pack("<2I", 0x30000400, 0x000000C1)) + bytes(range(256)) * 9   # 2,312 bytes
    img = flash_image(prog)
    results = []

    def case(name, ok, detail=""):
        results.append(ok)
        print("%s %s%s" % ("PASS" if ok else "FAIL", name, (": " + detail) if detail else ""))

    m = FlashModel()
    program(ModelPort(m), img, log=lambda s: None)
    order = [a for k, a in m.log if k == "program"]
    case("blank flash: written, read back, the boot ROM's check passes", m.mem[:len(img)] == img and
         rom_check(bytes(m.mem[:len(img)])) is None)
    case("the header's page is programmed last", order[-1] == 0 and sorted(order) == list(range(0, len(img), PAGE)),
         "pages %s" % [hex(a) for a in order])
    case("one 4 kbyte erase per sector the image covers", [a for k, a in m.log if k == "erase"] ==
         list(range(0, len(img), SECTOR)))
    m = FlashModel(powered_down=True)
    program(ModelPort(m), img, log=lambda s: None)
    case("flash left in deep power-down: woken, written", m.mem[:len(img)] == img)
    m = FlashModel(sr1=0x1C, sr2=0x42)
    program(ModelPort(m), img, log=lambda s: None)
    case("block protection set: cleared, written", m.mem[:len(img)] == img and m.sr1 & 0x7C == 0 and not m.sr2 & 0x40)
    m = FlashModel(sr3=0x64)
    try:
        program(ModelPort(m), img, log=lambda s: None)
        case("WPS set (the individual block locks): cleared, DRV bits kept, written", m.mem[:len(img)] == img and
             m.sr3 == 0x60, "SR3 0x%02x" % m.sr3)
    except FlashError as e:
        case("WPS set (the individual block locks): cleared, DRV bits kept, written", False, str(e)[:60])
    for ident, why in ((b"\xff\xff\xff", "FLASH_PROG low or the buffer on"), (b"\x00\x00\x00", "a short")):
        m = FlashModel(ident=ident)
        try:
            program(ModelPort(m), img, log=lambda s: None)
            case("identity %s (%s): stops" % (ident.hex(), why), False, "it wrote")
        except FlashError as e:
            case("identity %s (%s): stops before writing" % (ident.hex(), why), not m.log, str(e)[:60])
    m = FlashModel(sr1=0x1C, sr2=0x03)
    try:
        program(ModelPort(m), img, log=lambda s: None)
        case("protected and locked: stops", False, "it wrote")
    except FlashError as e:
        case("protected and locked: stops, nothing written", not m.log, str(e)[:60])
    m = FlashModel(t_erase=0.380)
    program(ModelPort(m), img, log=lambda s: None)
    case("a slow erase (380 ms): waited for", m.mem[:len(img)] == img)
    m = FlashModel(t_erase=5.0)
    try:
        program(ModelPort(m), img, log=lambda s: None)
        case("an erase that never ends: stops", False, "it went on")
    except FlashError as e:
        case("an erase that never ends: stops with a time-out", "busy" in str(e), str(e)[:60])
    p = ModelPort(FlashModel())
    program(p, img, log=lambda s: None)
    n_full = len(p.trace)
    stopped_at = 0
    for cut in range(5, n_full, max(1, n_full // 40)):
        m = FlashModel()
        try:
            program(ModelPort(m, fail_after=cut), img, log=lambda s: None)
        except FlashError:
            pass
        # the ROM would refuse a partial program anyway (its CRC), but with a header present it stops ("flash: BAD
        # SUM, stopped") where with none it starts what the memory holds ("flash: no image")
        if struct.unpack_from("<I", m.mem, 0)[0] == MAGIC and m.mem[:len(img)] != img:
            stopped_at = cut
            break
    case("a session stopped at any of 40 points never leaves a header over a partial program", stopped_at == 0,
         "cut at transfer %d" % stopped_at if stopped_at else "%d transfers in a full session" % n_full)
    try:
        flash_image(bytes(8) + bytes(4096))
        case("a program over 4,096 bytes: refused", False)
    except (FlashError, SystemExit) as e:
        case("a program over 4,096 bytes: refused", True, str(e)[:60])
    m = FlashModel()
    m.mem[:len(img)] = img
    program(ModelPort(m), img, verify_only=True, log=lambda s: None)
    case("--verify on a written flash: passes, nothing erased", not m.log)
    # a program to run straight from the flash, beside the ordinary one
    X0 = mkflashimg.XIP_OFFSET
    xprog = bytes(struct.pack("<2I", 0x90000200, mkflashimg.XIP_BUS + X0 + 16 + 0xC1)) + bytes(range(256)) * 20
    ximg = mkflashimg.xip_image_from_program(bytearray(xprog))
    m = FlashModel()
    program(ModelPort(m), img, log=lambda s: None, xip=ximg)
    order = [a for k, a in m.log if k == "program"]
    case("--xip with a program: both written, each passes the boot ROM's check",
         m.mem[:len(img)] == img and m.mem[X0:X0 + len(ximg)] == ximg and rom_check(bytes(m.mem[:len(img)])) is None
         and mkflashimg.xip_check(bytes(m.mem[X0:X0 + len(ximg)])) is None
         and all(b == 0xFF for b in m.mem[len(img):X0]))
    case("--xip: its header's page is the last of its pages, and it is written before the ordinary image",
         order.index(X0) == len(range(0, len(ximg), PAGE)) - 1 and order[-1] == 0)
    m = FlashModel()
    m.mem[:len(img)] = img
    program(ModelPort(m), None, log=lambda s: None, xip=ximg)
    case("--xip alone: the ordinary image is left as it is",
         m.mem[:len(img)] == img and m.mem[X0:X0 + len(ximg)] == ximg and all(a >= X0 for k, a in m.log))
    try:
        mkflashimg.xip_image_from_program(bytearray(prog))
        case("--xip with a program linked for the instruction memory: refused", False)
    except SystemExit as e:
        case("--xip with a program linked for the instruction memory: refused", True, str(e)[:60])
    bad = bytearray(m.mem[X0:X0 + len(ximg)])
    bad[100] ^= 1
    case("the check for such an image fails on one wrong bit", mkflashimg.xip_check(bytes(bad)) is not None and
         mkflashimg.xip_check(bytes(m.mem[X0:X0 + len(ximg)])) is None)
    # the ordinary image alone over a flash that holds a program to run from it: left in place, and said so
    m = FlashModel()
    program(ModelPort(m), img, log=lambda s: None, xip=ximg)
    said = []
    program(ModelPort(m), img, log=said.append)
    case("the ordinary image alone, a flash program at 0x2000: left in place, and a note names it",
         m.mem[X0:X0 + len(ximg)] == ximg and any("stays the boot ROM's fallback" in t for t in said))
    said = []
    program(ModelPort(FlashModel()), img, log=said.append)
    case("the ordinary image alone on a blank flash: no such note", not any("fallback" in t for t in said))
    # --erase-xip: the header's sector erased, the ordinary image left; the ROM's check then finds no program
    m = FlashModel()
    program(ModelPort(m), img, log=lambda s: None, xip=ximg)
    program(ModelPort(m), None, log=lambda s: None, erase_xip=True)
    case("--erase-xip: the program's header is gone (its sector erased), the ordinary image left as it is",
         [a for k, a in m.log if k == "erase"][-1:] == [X0] and all(b == 0xFF for b in m.mem[X0:X0 + SECTOR])
         and mkflashimg.xip_check(bytes(m.mem[X0:X0 + len(ximg)])) is not None and m.mem[:len(img)] == img)
    # the strap's pin: no FLASH_PROG from ADBUS5 unless the user names the chip's strap pin
    case("--prog-pin ad5 without --strap-pin: refused, and the message says why (J10.27 the reference on a chip "
         "with its own second reference)", strap_refusal("ad5", None) is not None and "J10.27" in strap_refusal("ad5", None)
         and "reference" in strap_refusal("ad5", None))
    case("--strap-pin J10.6 with ad5, or --prog-pin none alone: allowed",
         strap_refusal("ad5", "J10.6") is None and strap_refusal("none", None) is None)
    case("--strap-pin J10.27 (the reference of converters 4 and 5 on 17m): refused with ad5 and with --prog-pin none, "
         "and the message names the reference", all(strap_refusal(p, "J10.27") is not None
         and "reference" in strap_refusal(p, "J10.27") for p in ("ad5", "none")))
    opened = []
    real_port, real_argv = globals()["FtdiPort"], sys.argv
    globals()["FtdiPort"] = lambda *x, **k: opened.append(x)
    try:
        for argv, want in ((["flashprog.py", "/nonexistent/PROGRAM.bin"], "refusing to raise FLASH_PROG"),
                           (["flashprog.py", "/nonexistent/PROGRAM.bin", "--strap-pin", "J10.27"], "refusing --strap-pin J10.27"),
                           (["flashprog.py", "/nonexistent/PROGRAM.bin", "--strap-pin", "J10.27", "--prog-pin", "none"],
                            "refusing --strap-pin J10.27"),
                           (["flashprog.py", "/nonexistent/PROGRAM.bin", "--strap-pin", "J10.6"], "No such file")):
            sys.argv = argv
            try:
                main()
                got = "no exit"
            except SystemExit as e:
                got = str(e.code)
            except Exception as e:                      # (past the check: the program file is missing)
                got = "%s: %s" % (type(e).__name__, e)
            case("the command line %s: %s, the USB chip not opened" % (" ".join(argv[1:]), "refused" if "refusing" in want
                 else "past the strap check"), want in got and not opened, got[:70])
    finally:
        globals()["FtdiPort"], sys.argv = real_port, real_argv
    print("selftest: %d of %d cases pass" % (sum(results), len(results)))
    return all(results)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("program", nargs="?")
    ap.add_argument("--xip", help="a program to run straight from the flash (openframe_xip.ld), written at 0x2000")
    ap.add_argument("--erase-xip", action="store_true",
                    help="erase the program to run from the flash (the sector of its header at 0x2000)")
    ap.add_argument("--url", default="ftdi://ftdi:232h/1")
    ap.add_argument("--freq", type=float, default=1e6, help="SPI clock in Hz (default 1 MHz)")
    ap.add_argument("--prog-pin", choices=("ad5", "none"), default="ad5",
                    help="ad5: drive FLASH_PROG from ADBUS5 (J12.2 wired to FLASH_PROG's pin, which --strap-pin names); "
                         "none: set it by hand")
    ap.add_argument("--strap-pin", choices=sorted(STRAP_PINS) + sorted(REFUSED_STRAP_PINS),
                    help="FLASH_PROG's header pin, which J12.2 is wired to (required with --prog-pin ad5; no "
                         "default): J10.6 (pad 35) on 17m. J10.27 is refused: on 17m it is the reference of "
                         "converters 4 and 5")
    ap.add_argument("--verify", action="store_true", help="only read back and check")
    ap.add_argument("--force-id", action="store_true", help="go on whatever the JEDEC identity")
    ap.add_argument("--trace", help="no hardware: run against the flash model and write the transfers here")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        sys.exit(0 if selftest() else 1)
    if not a.program and not a.xip and not a.erase_xip:
        ap.error("a program or a flash image is needed (or --xip with a program to run from the flash)")
    if a.erase_xip and (a.xip or a.verify):
        ap.error("--erase-xip goes with neither --xip nor --verify")
    # a pin that must never carry the strap is refused even with --trace or --prog-pin none (it is a wiring error)
    if a.strap_pin in REFUSED_STRAP_PINS:
        sys.exit("flashprog: " + strap_refusal(a.prog_pin, a.strap_pin))
    # (the board: before anything is read or opened; --trace drives no hardware)
    if not a.trace:
        why = strap_refusal(a.prog_pin, a.strap_pin)
        if why:
            sys.exit("flashprog: " + why)
        if a.prog_pin == "ad5":
            print("flashprog: FLASH_PROG from ADBUS5 (J12.2), wired to %s: %s" % (a.strap_pin, STRAP_PINS[a.strap_pin]))
    try:
        img = ximg = None
        if a.program:
            img = flash_image(mkflashimg.read_program(a.program))
            print("flashprog: image %d bytes (program %d)" % (len(img), len(img) - 16))
        if a.xip:
            ximg = mkflashimg.xip_image_from_program(
                mkflashimg.read_program(a.xip, mkflashimg.XIP_BUS + mkflashimg.XIP_OFFSET + 16))
            print("flashprog: image to run from the flash %d bytes (program %d), at 0x%x"
                  % (len(ximg), len(ximg) - 16, mkflashimg.XIP_OFFSET))
        if a.trace:
            port = ModelPort(FlashModel())
            program(port, img, a.force_id, a.verify, xip=ximg, erase_xip=a.erase_xip)
            port.write_trace(a.trace)
            print("flashprog: %d transfers written to %s" % (len(port.trace), a.trace))
            return
        port = FtdiPort(a.url, a.freq, a.prog_pin == "ad5")
        try:
            program(port, img, a.force_id, a.verify, xip=ximg, erase_xip=a.erase_xip)
        finally:
            port.close()
        if img is not None or a.verify:
            print("flashprog: done. Open the serial port (38,400 8N1) and press RESET: \"flash: loaded\"")
        elif ximg is None:
            print("flashprog: done. The flash holds no program to run from it.")
        else:
            print("flashprog: done. No ordinary image was written: POWER THE BOARD OFF AND ON (not only RESET), then "
                  "open the serial port (38,400 8N1). The instruction memory kept its old program through FLASH_PROG, "
                  "and after RESET alone the ROM would start that one; after a power cycle, with a flash program "
                  "there: \"flash: in place\"")
    except FlashError as e:
        sys.exit("flashprog: " + str(e))


if __name__ == "__main__":
    main()

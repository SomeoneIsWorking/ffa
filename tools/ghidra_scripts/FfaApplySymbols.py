#@runtime Jython
# -*- coding: utf-8 -*-
# Apply the disassembly's bank-0 symbols to the program, and define WRAM/IO as memory so that
# references to $c000+ resolve to names instead of showing as bare addresses.
#
# Without this the decompiled C is a wall of hex and reading it is no better than reading the asm —
# which is the whole reason for using Ghidra here.
#
# Env:
#   FFA_SYM   path to rom.sym (rgbds format: "BB:AAAA name")
#   FFA_BANK  which bank's symbols to apply (default 00). Only that bank's ROM symbols are applied;
#             WRAM/HRAM symbols (bank 00, addr >= $c000) are always applied.
import os

from ghidra.program.model.address import AddressSet
from ghidra.program.model.symbol import SourceType

sym_path = os.environ.get("FFA_SYM")
bank = int(os.environ.get("FFA_BANK", "0"), 16)

if not sym_path or not os.path.exists(sym_path):
    print("FfaApplySymbols: FFA_SYM not set or missing -- APPLIED NOTHING")
else:
    space = currentProgram.getAddressFactory().getDefaultAddressSpace()
    mem = currentProgram.getMemory()
    symtab = currentProgram.getSymbolTable()

    # RAM regions the ROM image does not cover. Created uninitialised so Ghidra resolves the
    # references but never pretends to know their contents.
    for name, start, size in (
        ("VRAM", 0x8000, 0x2000),
        ("SRAM", 0xA000, 0x2000),
        ("WRAM", 0xC000, 0x2000),
        ("ECHO", 0xE000, 0x1E00),
        ("OAM", 0xFE00, 0x00A0),
        ("IO", 0xFF00, 0x0100),
    ):
        addr = space.getAddress(start)
        if mem.getBlock(addr) is None:
            try:
                mem.createUninitializedBlock(name, addr, size, False)
                print("created block %s at %04x" % (name, start))
            except Exception as e:
                print("could not create %s: %s" % (name, e))

    applied = skipped_bank = skipped_range = 0
    for line in open(sym_path):
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        try:
            loc, name = line.split(None, 1)
            sym_bank_s, addr_s = loc.split(":")
            sym_bank = int(sym_bank_s, 16)
            addr_v = int(addr_s, 16)
        except ValueError:
            continue

        # ROM symbols only from the bank being analysed; RAM symbols are bank-independent.
        is_ram = addr_v >= 0x8000
        if not is_ram:
            if sym_bank != bank:
                skipped_bank += 1
                continue
            # A bank-0 program only contains $0000-$3fff.
            if addr_v >= 0x4000:
                skipped_range += 1
                continue

        addr = space.getAddress(addr_v)
        if mem.getBlock(addr) is None:
            skipped_range += 1
            continue
        try:
            symtab.createLabel(addr, name.strip(), SourceType.USER_DEFINED)
            applied += 1
        except Exception:
            skipped_range += 1

    # Report the denominator, always: "applied N" with no context cannot be distinguished from a
    # run that silently matched almost nothing.
    print("FfaApplySymbols: applied %d, skipped %d (other bank), skipped %d (outside mapped memory)"
          % (applied, skipped_bank, skipped_range))

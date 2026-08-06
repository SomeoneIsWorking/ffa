#@runtime Jython
# -*- coding: utf-8 -*-
# Print instructions in [start, end). For when the decompiled C has abstracted away the thing you
# need to see -- register plumbing, which pointer a base actually is, an addressing mode.
#
# Env:
#   FFA_DIS_START, FFA_DIS_END   hex addresses
import os

start_s = os.environ.get("FFA_DIS_START")
end_s = os.environ.get("FFA_DIS_END")

if not start_s or not end_s:
    print("FfaDisasm: FFA_DIS_START/FFA_DIS_END not set -- PRINTED NOTHING")
else:
    space = currentProgram.getAddressFactory().getDefaultAddressSpace()
    start = space.getAddress(int(start_s, 16))
    end = space.getAddress(int(end_s, 16))

    if getInstructionAt(start) is None:
        disassemble(start)

    listing = currentProgram.getListing()
    count = 0
    ins = listing.getInstructionAt(start)
    while ins is not None and ins.getAddress().compareTo(end) < 0:
        addr = ins.getAddress()
        labels = currentProgram.getSymbolTable().getSymbols(addr)
        for s in labels:
            print("%s:" % s.getName())
        print("  %s  %s" % (addr, ins))
        count += 1
        ins = listing.getInstructionAfter(addr)
    print("FfaDisasm: %d instruction(s) in [%s, %s)" % (count, start_s, end_s))

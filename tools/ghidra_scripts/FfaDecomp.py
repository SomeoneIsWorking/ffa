#@runtime Jython
# -*- coding: utf-8 -*-
# Disassemble at the given addresses, create functions there, and dump the decompiled C.
#
# Env:
#   FFA_DECOMP   comma-separated hex addresses, e.g. 255d,221d
#   FFA_OUT      output directory (default build/decomp)
#   FFA_PREFIX   filename prefix, e.g. "dx-12-" — two banks have code at the same $4095, and
#                without this the second decompile silently overwrites the first
#
# Prints one line per target saying whether it produced a body, so a run that decompiled nothing is
# visible rather than looking like a clean run with empty files.
import os

from ghidra.app.decompiler import DecompInterface
from ghidra.util.task import ConsoleTaskMonitor

targets = os.environ.get("FFA_DECOMP", "")
outdir = os.environ.get("FFA_OUT", "build/decomp")
prefix = os.environ.get("FFA_PREFIX", "")

if not targets.strip():
    print("FfaDecomp: FFA_DECOMP not set -- DECOMPILED NOTHING")
else:
    if not os.path.exists(outdir):
        os.makedirs(outdir)

    space = currentProgram.getAddressFactory().getDefaultAddressSpace()
    fm = currentProgram.getFunctionManager()
    monitor = ConsoleTaskMonitor()

    iface = DecompInterface()
    iface.openProgram(currentProgram)

    ok = 0
    total = 0
    for tok in targets.split(","):
        tok = tok.strip()
        if not tok:
            continue
        total += 1
        addr = space.getAddress(int(tok, 16))

        # The binary was imported raw, so nothing is disassembled until asked.
        if getInstructionAt(addr) is None:
            disassemble(addr)
        fn = fm.getFunctionContaining(addr)
        if fn is None:
            fn = createFunction(addr, None)
        if fn is None:
            print("FfaDecomp: %s -- could not create a function here" % tok)
            continue

        res = iface.decompileFunction(fn, 120, monitor)
        if not res.decompileCompleted():
            print("FfaDecomp: %s (%s) -- decompile FAILED: %s"
                  % (tok, fn.getName(), res.getErrorMessage()))
            continue
        src = res.getDecompiledFunction().getC()
        path = os.path.join(outdir, "%s%s_%s.c" % (prefix, tok, fn.getName()))
        f = open(path, "w")
        f.write(src)
        f.close()
        print("FfaDecomp: %s -> %s (%s, %d lines)"
              % (tok, path, fn.getName(), len(src.splitlines())))
        ok += 1

    print("FfaDecomp: %d/%d target(s) decompiled" % (ok, total))

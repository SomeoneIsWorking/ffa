---
id: 18
title: Ghidra has no SM83 processor; Z80 is not a substitute
status: resolved
symptom: Ghidra 12.0.4 lists Z80 but no SM83/Game Boy processor
tags: ghidra,tooling,re
created: 2026-08-06
updated: 2026-08-06
---

**Do not use Z80.** SM83 (LR35902) is a different CPU: it has no IX/IY, and reuses those opcode slots for LDH, LD (HL+), LD (HL-), ADD SP,r8 and friends. Disassembling SM83 as Z80 yields plausible, wrong code — the worst failure mode available.

**Fix:** `./scripts/ghidra-setup-sm83.sh` installs GhidraBoy's SLEIGH language. No Gradle needed — only the language is required, not GhidraBoy's loader/analyzer, because this project imports bank 0 as a raw binary at $0000 where the addresses are already correct (bank 0 is not banked).

**Usage:** `./scripts/ghidra-decomp.sh 255d 2546` -> `scratch/decomp/<addr>_<name>.c`. FfaApplySymbols.py applies the 1514 bank-0 symbols from rom.sym and creates uninitialised VRAM/WRAM/OAM/IO blocks, so the C reads with real names instead of bare hex.

**Jython gotcha:** scripts need `# -*- coding: utf-8 -*-` or any non-ASCII character in a comment is a SyntaxError.

**Limitation:** only bank 0 is imported. Banked code ($4000-$7fff) would need one program per bank or GhidraBoy's loader.

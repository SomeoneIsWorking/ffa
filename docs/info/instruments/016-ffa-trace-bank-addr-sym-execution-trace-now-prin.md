---
id: I016
kind: instrument
status: trusted
created: 2026-08-12
---

## Instrument

ffa --trace <bank:addr|sym> — execution trace, now printing the mapped ROM bank

## Validated by

EXTENDED 2026-08-12 for the same reason as I015, and it is the tool this session leaned on hardest. It printed the PC's bank (bank_of) but not the MAPPED bank, and those are different things: bank-00 code reads banked data constantly, so a DE or HL holding a $4000-$7fff pointer named a different byte in every bank and the line could not say which. That omission cost issue #47 six wrong hypotheses and a hand search of all sixteen base-ROM banks; the answer was bank $18, which the base ROM does not have at all. VALIDATED BOTH WAYS: tracing 00:$2458 on a --dx explore run prints 'romb $05' while loading map $00 rooms and 'romb $18' during the map $07 minimap load, so the field varies with what is actually mapped rather than printing a constant, and it distinguishes a bank that exists in the base image from one that does not. LIMIT: it reports the bank at the moment the hook fires. A routine that switches banks mid-body (pushBankNrAndSwitch / popBankNrAndSwitch are used constantly) may have read its data under a different one, so this is the bank AT THIS INSTRUCTION, not a claim about the whole routine.

## Known failure modes

(none recorded yet)

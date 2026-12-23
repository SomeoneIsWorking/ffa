# Dungeons

One file is one dungeon: the rooms of maps `$02`-`$06` (castles, towers, houses) and `$08`-`$0D` (caves) that doors and stairs join. The room kit
(`love/render/kit*.lua`) builds what FFA's live tiles show; a file says how the place looks and what is invented for it. Blank lines and `#` comments are free.

```
dungeon NAME
look    wall=WALL floor=FLOOR hour=HOUR [mire=THING] [burn=THING]
colour  ROLE=PALETTE ...
room    MAP X,Z [wall=…] [floor=…] [hour=…]
KIND    COLUMN                 hung on the far wall, one cell wide
KIND    COLUMN 0 WIDTH         hung on the far wall, WIDTH cells wide
KIND    COLUMN ROW [WIDTH]     laid flat on the floor
```

- `WALL`: `ashlar` castle blocks, `brick`, `panel` a papered wall over a wainscot, `marble`, `rock`, `ice`, `crystal`, `bark`.
- `FLOOR`: `cobble` and `earth` (FFA's own pictures), `flags`, `tiles`, `chequer`, `boards`.
- `HOUR`: `day`, `dusk`, `dark`: how light the room is away from its flames, windows and lava.
- `mire`: what stands in FFA's sumps ($0B of the caves) in this dungeon: `mud` if nothing is said, `lava`, `ooze` (in the `glow` palette) or `water`.
  `burn`: what its floor that hurts is ($22, $23): `lava` if nothing is said, or `ooze`.
- `ROLE`: `wall trim wood iron gold fire cloth bone glass leaf earth glow`, `floor` for FFA's floor picture, `water`; each takes a palette of `data/palettes/colour.txt`.
  `trim` is mouldings, plinths and pillars; `earth` laid floors; `leaf` moss and grass; `glow` magic circles, orbs and runes.
- Hung: `torch window banner tapestry painting mirror clock books shelf arms candles niche skull chains pipe web crack roots moss trickle gems ore icicles`.
  For caves: `props` a miner's timber frame, `tools`, `stalactites`, `column`, `vines`, `fall` a sheet of water, `fissure` a rent with fire in it, `fossil`, `barnacles`, `claws`,
  `tomb` shelves of the dead, `runes` that glow, `victim` one of Medusa's.
- Laid: `puddle stain crack moss tuft scatter mushrooms`, and for caves `embers shells bones leaves root drift shards planks coins`. What lies on the floor is flat and in nobody's way.
  A `drift` is one patch as long as it is wide; the others are repeated cell by cell.
- Columns run 0-9 and rows 0-7; the room's own floor is columns 1-8, rows 1-6. A door in the far wall takes columns 4 and 5. Nothing hangs over a door or over stairs that go up
  at the far wall, and nothing lies on a cell FFA has something on. `love/app/dungeon_selftest.lua` checks this.

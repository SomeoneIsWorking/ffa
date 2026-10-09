-- attackTile 01:51E1: what a player attack object does to the tile its probe passes over. The class is
-- the tile attribute's low three bits (checkProjectileTileCollisions 00:18DD), B is the launched
-- attack's animation type & $0F (wPlayerAttackAnimationFrame), D/E the probe's unclamped 8px tile.
local AttackTile = {}

local ROOM_WIDTH, ROOM_TILE_COUNT = 10, 80

-- .attackTileJumptable 01:51F2: the animation type each class answers to and the metatile it writes.
local WRITES = {
    [2] = { animation = 6, metatile = 0 }, -- attackTileMattok 01:526D
    [3] = { animation = 6, metatile = 2 }, -- attackTileMattokWithStairs 01:527B
    [4] = { animation = 2, metatile = 1 }, -- attackTileAxeWithStump 01:5289
    [5] = { animation = 2, metatile = 0 }, -- attackTileAxe 01:5297
    [6] = { animation = 4, metatile = 0 }, -- attackTileSickle 01:52A5
}
local CHAIN_CLASS, CHAIN_ANIMATION, SCRIPT_CLASS = 1, 3, 7

local function failure(message)
    return { ok = false, error = message }
end

-- `{ ok, write = { tile, x, y } }` for a setRoomTile, `{ ok }` for a class that leaves the tile alone.
function AttackTile.resolve(class, animation_type, d, e)
    local b = animation_type % 0x10
    if class == CHAIN_CLASS and b == CHAIN_ANIMATION then
        return failure("attackTileChain 01:5214 (the chain's pull) is not ported")
    end
    if class == SCRIPT_CLASS then
        return failure("attackTileRunScript 01:5203 (script $0b with A = $08, C = $48) is not ported")
    end
    local rule = WRITES[class]
    if not rule or rule.animation ~= b then return { ok = true } end
    -- setRoomTile 00:2400 indexes wRoomTiles with (D/2 * 10 + E/2) & $FF and no bounds check.
    local index = (math.floor(d / 2) * ROOM_WIDTH + math.floor(e / 2)) % 0x100
    if index >= ROOM_TILE_COUNT then
        return failure(string.format("setRoomTile at 8px tile (%d,%d) writes past wRoomTiles", e, d))
    end
    return { ok = true, write = { tile = rule.metatile, x = index % ROOM_WIDTH, y = math.floor(index / ROOM_WIDTH) } }
end

return AttackTile

-- The player's hurt state, wPlayerDamagedTimer and the $C1 collision class: a hit throws the player away
-- from what hit it for eight ticks at four pixels a tick, turns it back, and leaves it blinking and
-- untouchable until the timer runs out (playerCollisionHandling .playerHit 01:4F9D, playerDamagedEffect
-- 01:4B38). A spike metatile starts the timer past the throw (tileScriptOrSpikeDamage 00:1778).
local CollisionDirection = require("love.game.collision_direction")

local PlayerHurt = {}
PlayerHurt.__index = PlayerHurt

PlayerHurt.HIT_TIMER, PlayerHurt.STOP_TIMER, PlayerHurt.SPIKE_TIMER = 0x3C, 0x34, 0x33
PlayerHurt.KNOCKBACK_PIXELS = 4
PlayerHurt.HIT_SFX = 0x0D
-- setObjectCollisionFlags C=$04 at 01:4F9E: enemyCollisionHandling 03:4641 only matches $C9.
PlayerHurt.COLLISION_CLASS = 0xC1

-- The four-way tests of 01:4A38 read east, west, north, south; a diagonal contact takes the first.
local FACINGS = { { CollisionDirection.EAST, "east" }, { CollisionDirection.WEST, "west" },
    { CollisionDirection.NORTH, "north" }, { CollisionDirection.SOUTH, "south" } }

function PlayerHurt.new()
    return setmetatable({ timer = 0, thrown = nil }, PlayerHurt)
end

local function facing_of(mask)
    for _, entry in ipairs(FACINGS) do
        if math.floor(mask / entry[1]) % 2 == 1 then return entry[2] end
    end
    return nil
end

PlayerHurt.facing_of = facing_of

-- The way a hit throws the player: checkObjectsCollisionDirection from the player to the attacker, reversed.
function PlayerHurt.throw_facing(player_position, attacker_position, fallback_direction)
    local toward = CollisionDirection.between(player_position, attacker_position, fallback_direction or 0)
    return facing_of(CollisionDirection.reverse(toward))
end

function PlayerHurt:hit(facing)
    self.timer, self.thrown = PlayerHurt.HIT_TIMER, facing
end

function PlayerHurt:spike()
    self.timer, self.thrown = PlayerHurt.SPIKE_TIMER, nil
end

function PlayerHurt:is_active() return self.timer > 0 end

-- Thrown: no control, and no walking out of the room (01:4A7C).
function PlayerHurt:is_thrown() return self.timer >= PlayerHurt.STOP_TIMER end

-- runScriptAndStopKnockback 01:51C7: a door script ends the throw, not the blinking.
function PlayerHurt:stop_throw()
    if self.timer >= PlayerHurt.STOP_TIMER then self.timer = PlayerHurt.STOP_TIMER end
end

-- clearPlayerDamaged 00:0262.
function PlayerHurt:clear() self.timer, self.thrown = 0, nil end

-- playerDamagedEffect, once per gameplay tick before the move. `phase` is what this tick does: "thrown"
-- moves the player KNOCKBACK_PIXELS toward `facing`, "stopped" turns it back and snaps it to the tile
-- grid, "blinking" leaves control alone and hides the sprite while timer bit 3 is set (sprite base $30,
-- whose tiles are blank), and "over" is the blinking tick that snaps and restores the $C9 class.
function PlayerHurt:tick()
    local timer = self.timer
    if timer == 0 then return { phase = "none", hidden = false } end
    self.timer = timer - 1
    if timer > PlayerHurt.STOP_TIMER then
        return { phase = "thrown", facing = self.thrown, pose = "hurt", hidden = false }
    end
    if timer == PlayerHurt.STOP_TIMER then
        local facing = self.thrown and facing_of(CollisionDirection.reverse(CollisionDirection[self.thrown:upper()]))
        self.thrown = nil
        return { phase = "stopped", facing = facing, hidden = false }
    end
    return { phase = self.timer == 0 and "over" or "blinking", hidden = math.floor(timer / 8) % 2 == 1 }
end

return PlayerHurt

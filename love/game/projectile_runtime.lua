local Difficulty = require("love.game.difficulty")
local ProjectileAssets = require("love.assets.projectile")
local NpcProjectile = require("love.game.npc_projectile")
local ProjectileDamage = require("love.game.projectile_damage")
local Combat = require("love.game.combat")
local TargetHit = require("love.game.target_hit")
local ShieldBlock = require("love.game.player_shield_block")
local Walkability = require("love.world.walkability")

local ProjectileRuntime = {}
ProjectileRuntime.__index = ProjectileRuntime
ProjectileRuntime.RUNTIME_SLOT_COUNT = 3

local function failure(message)
    return { ok = false, error = message }
end

local DIRECTION_INDEX = { [1] = 0, [2] = 1, [4] = 2, [8] = 3 }

-- One in a set direction keeps frame 0 of its facing; a free one turns through its eight pictures, one a
-- step (09:4168).
local function projectile_pose(projectile)
    local poses = projectile.definition.poses
    if projectile.definition.collision_flags == NpcProjectile.FREE_DIRECTION then
        local step = projectile.pattern_step % 8
        return poses[step % 2][math.floor(step / 2)] or nil
    end
    return poses[0][DIRECTION_INDEX[projectile.direction]] or nil
end

function ProjectileRuntime.new()
    return setmetatable({ definitions = nil, world = nil, random_state = nil,
        player_combat = nil, projectiles = {}, last_player_damage = -1,
        last_hit = nil }, ProjectileRuntime)
end

function ProjectileRuntime:configure(definitions, world, random_state, player_combat, obstruction, sound)
    self.sound = sound
    self.definitions = definitions
    self.world = world
    self.random_state = random_state
    self.player_combat = player_combat
    self.obstruction = obstruction
end

-- The authored map the projectiles fly over; a room load to another map rebinds it.
function ProjectileRuntime:bind_world(world, obstruction)
    self.world, self.obstruction = world, obstruction
end

function ProjectileRuntime:spawn(request, target_position)
    if type(request) ~= "table" or not self.definitions or not self.world then
        return failure("projectile runtime requires decoded definitions and authored world")
    end
    if type(request.projectile_type) ~= "number" or request.projectile_type ~= math.floor(request.projectile_type)
        or request.projectile_type < 0 or request.projectile_type >= ProjectileAssets.RECORD_COUNT then
        return failure("projectile type is outside the decoded FFA table")
    end
    if #self.projectiles >= ProjectileRuntime.RUNTIME_SLOT_COUNT then
        return { ok = true, spawned = false, phase = "full" }
    end
    local definition = self.definitions[request.projectile_type]
    if not definition then
        return failure(string.format("projectile type $%02x is not present in the decoded table",
            request.projectile_type or -1))
    end
    local projectile, projectile_error = NpcProjectile.create(definition, request.position,
        request.direction, request.owner_object_id, target_position,
        function(position) return self.world:source_pixel_position(position) end)
    if not projectile then
        return failure(projectile_error)
    end
    if request.owner then projectile.place, projectile.of_boss = Difficulty.place(request.owner), request.owner.boss ~= nil end
    projectile.pose = projectile_pose(projectile)
    self.projectiles[#self.projectiles + 1] = projectile
    return { ok = true, spawned = true, projectile = projectile }
end

function ProjectileRuntime:_owner_state(targets, owner_object_id)
    for _, target in ipairs(targets or {}) do
        if target.object_id == owner_object_id then
            return { ok = true, active = target.active ~= false,
                position = target.position, direction = target.direction }
        end
    end
    return { ok = true, active = false }
end

function ProjectileRuntime:_damage_result(hit, player_position, player_facing, projectile)
    if not self.player_combat or not self.random_state then
        return nil, "projectile hit requires player combat and random state"
    end
    local shield = ShieldBlock.projectile(player_position, player_facing, hit.position, hit.direction,
        self.player_combat.shield_elements or 0, hit.element, self.player_combat.main_game_state or 0)
    if not shield.ok then
        return nil, shield.error
    end
    if shield.shielded then
        for key, value in pairs(shield) do
            hit[key] = value
        end
        hit.damage = 0
        self.last_player_damage = 0
        self.last_hit = hit
        return shield
    end
    local power = Difficulty.power(self.player_combat, projectile.place, hit.power, projectile.of_boss)
    local damage = ProjectileDamage.resolve(power, hit.element, hit.status_effect,
        Difficulty.defense(self.player_combat), self.player_combat.elemental_resistances,
        self.random_state:next_byte())
    if not damage.ok then
        return nil, damage.error
    end
    damage.damage = Difficulty.taken(self.player_combat, projectile.place, damage.damage)
    hit.damage = damage.damage
    hit.damage_timer = damage.damage_timer
    hit.element_resisted = damage.element_resisted
    self.last_player_damage = damage.damage
    self.last_hit = hit
    return damage
end

-- npcTestFollowerHit 03:4919 inside the 16-pixel body pass. The blow does not spend the projectile: its
-- target is recovering (class $1x) from then on, so it strikes each enemy once and flies on.
function ProjectileRuntime:_strike_enemy(projectile, targets)
    local hit = Combat.first_player_attack_hit({ object_id = -1, collision_flags = projectile.definition.collision_flags,
        range_pixels = projectile.definition.size_pixels, position = projectile.position }, targets)
    if not hit.hit then return end
    for _, target in ipairs(targets) do
        if target.object_id == hit.target_id then
            self.last_follower_damage = TargetHit.from_follower(projectile, target, hit, self.random_state,
                self.player_combat and self.player_combat.main_game_state or 0, self.sound, self.player_combat)
            return
        end
    end
end

-- `untouchable`: the player's collision class is not $C9, so a projectile passes through it (09:4399).
-- `attackable` are the objects a blow lands on, when that is not all of `targets` (a boss's flicker).
function ProjectileRuntime:tick(player_position, player_facing, targets, untouchable, attackable)
    local results = {}
    local hits = {}
    self.last_player_damage = -1
    self.last_hit = nil
    local index = 1
    while index <= #self.projectiles do
        local projectile = self.projectiles[index]
        local owner_state
        local follower_attack = NpcProjectile.is_follower_attack(projectile.definition)
        if NpcProjectile.path(projectile.definition) == "melee" then
            owner_state = self:_owner_state(targets, projectile.owner_object_id)
        end
        local result, tick_error = projectile:tick(Walkability.step_query(self.world, self.obstruction),
            not untouchable and not follower_attack and player_position or nil, owner_state)
        if not result then
            return failure(string.format("projectile slot %d failed: %s", index - 1, tick_error))
        end
        results[#results + 1] = result
        if result.phase == "hit_player" then
            local _, damage_error = self:_damage_result(result, player_position, player_facing, projectile)
            if damage_error then
                return failure(damage_error)
            end
            hits[#hits + 1] = result
        end
        if follower_attack and (result.phase == "moved" or result.phase == "melee_moved") then
            self:_strike_enemy(projectile, attackable or targets or {})
        end
        projectile.pose = projectile_pose(projectile)
        if not projectile.active then
            table.remove(self.projectiles, index)
        else
            index = index + 1
        end
    end
    return { ok = true, results = results, hits = hits }
end

-- A player's weapon or spell at `position` destroys the first projectile it reaches, inside the 16-pixel
-- body pass and its own range (09:443C).
function ProjectileRuntime:strike(position, range_pixels)
    for index, projectile in ipairs(self.projectiles) do
        local dx = math.abs(projectile.position.x - position.x) * 16
        local dz = math.abs(projectile.position.z - position.z) * 16
        if not NpcProjectile.is_follower_attack(projectile.definition) and dx < 16 and dz < 16 and dx <= range_pixels and dz <= range_pixels then
            table.remove(self.projectiles, index)
            return true
        end
    end
    return false
end

function ProjectileRuntime:clear()
    self.projectiles = {}
    self.last_player_damage = -1
    self.last_hit = nil
end

return ProjectileRuntime

local ProjectileAssets = require("love.assets.projectile")
local NpcProjectile = require("love.game.npc_projectile")
local ProjectileDamage = require("love.game.projectile_damage")
local ShieldBlock = require("love.game.player_shield_block")
local Walkability = require("love.world.walkability")

local ProjectileRuntime = {}
ProjectileRuntime.__index = ProjectileRuntime
ProjectileRuntime.RUNTIME_SLOT_COUNT = 3

local function failure(message)
    return { ok = false, error = message }
end

local function projectile_pose(definition)
    if definition.pose then
        return definition.pose
    end
    local tiles = {}
    local tile_count = definition.graphics.tile_count
    if tile_count <= 0 or tile_count > 8 or tile_count % 2 ~= 0 then
        return nil, "projectile graphics tile count is outside the bounded billboard shape"
    end
    for destination = 0, tile_count - 1 do
        local source_tile = definition.tile_order.entries:byte(destination + 1)
        local tile, tile_error = ProjectileAssets.decode_tile(definition, source_tile)
        if not tile then
            return nil, tile_error
        end
        tiles[#tiles + 1] = tile.pixels
    end
    definition.pose = { tiles = tiles }
    return definition.pose
end

function ProjectileRuntime.new()
    return setmetatable({ definitions = nil, world = nil, random_state = nil,
        player_combat = nil, projectiles = {}, last_player_damage = -1,
        last_hit = nil }, ProjectileRuntime)
end

function ProjectileRuntime:configure(definitions, world, random_state, player_combat, obstruction)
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
    local pose, pose_error = projectile_pose(definition)
    if not pose then
        return failure(pose_error)
    end
    projectile.pose = pose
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

function ProjectileRuntime:_damage_result(hit, player_position, player_facing)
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
    local damage = ProjectileDamage.resolve(hit.power, hit.element, hit.status_effect,
        self.player_combat.total_dp, self.player_combat.elemental_resistances,
        self.random_state:next_byte())
    if not damage.ok then
        return nil, damage.error
    end
    hit.damage = damage.damage
    hit.damage_timer = damage.damage_timer
    hit.element_resisted = damage.element_resisted
    self.last_player_damage = damage.damage
    self.last_hit = hit
    return damage
end

-- `untouchable`: the player's collision class is not $C9, so a projectile passes through it (09:4399).
function ProjectileRuntime:tick(player_position, player_facing, targets, untouchable)
    local results = {}
    local hits = {}
    self.last_player_damage = -1
    self.last_hit = nil
    local index = 1
    while index <= #self.projectiles do
        local projectile = self.projectiles[index]
        local owner_state
        if projectile.definition.collision_flags == NpcProjectile.MELEE then
            owner_state = self:_owner_state(targets, projectile.owner_object_id)
        end
        local result = projectile:tick(Walkability.step_query(self.world, self.obstruction),
            not untouchable and player_position or nil, owner_state)
        if not result.ok then
            return failure(string.format("projectile slot %d failed: %s", index - 1, result.error))
        end
        results[#results + 1] = result
        if result.phase == "hit_player" then
            local _, damage_error = self:_damage_result(result, player_position, player_facing)
            if damage_error then
                return failure(damage_error)
            end
            hits[#hits + 1] = result
        end
        if not projectile.active then
            table.remove(self.projectiles, index)
        else
            index = index + 1
        end
    end
    return { ok = true, results = results, hits = hits }
end

function ProjectileRuntime:clear()
    self.projectiles = {}
    self.last_player_damage = -1
    self.last_hit = nil
end

return ProjectileRuntime

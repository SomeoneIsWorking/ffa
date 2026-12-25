-- What touches the player in the live session: an enemy's body or projectile, a boss, a spike metatile.
-- The hurt state lives in love/game/player_hurt.lua; this composes it with the player's vitals, status,
-- position and sprite, and starts FFA's death script when nothing is left (checkForPlayerDeath 00:3E46).
local Difficulty = require("love.game.difficulty")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local PlayerAttack = require("love.app.player_attack")
local PlayerForm = require("love.game.player_form")
local PlayerHitDamage = require("love.game.player_hit_damage")
local PlayerHurt = require("love.game.player_hurt")
local PlayerStatusFlow = require("love.app.player_status_flow")
local RoomFlow = require("love.app.room_flow")
local Scripts = require("love.assets.room_scripts")
local Touch = require("love.game.room_touch_trigger")

local PlayerContact = {}

-- checkForPlayerDeath 00:3E5F: SFX $20, then script $0007.
PlayerContact.DEATH_SFX, PlayerContact.DEATH_SCRIPT = 0x20, 0x0007

-- Only a $C9 player is hurt; a mounted one ($E1, $F1, $F5), a blinking one ($C1) and one that flies with its
-- sword ($40) are not.
function PlayerContact.vulnerable(app)
    return not app.player_hurt:is_active() and app.simulation.form == PlayerForm.NORMAL
        and not PlayerAttack.untouchable(app)
end

-- The damage half of a hit that is already resolved: HP, the hurt sound, the throw and the snap to the
-- grid playerCollisionHandling makes. `attacker` is the attacker's authored position.
function PlayerContact.wound(app, hit, attacker, attacker_direction)
    assert(app.player_vitals:subtract_damage(hit.damage).ok)
    assert(app.audio_session:sound_effect(PlayerHurt.HIT_SFX))
    PlayerStatusFlow.queue_after_hit(app, hit)
    app.player_hurt:hit(PlayerHurt.throw_facing(app.simulation.position, attacker, attacker_direction))
    -- The guest snaps wherever it is; the authored world may have no floor there, and then the player stays.
    app.simulation:snap_to_grid()
end

-- playerHit 01:50AC with an enemy's touch power and status byte (03:46D4).
function PlayerContact.touch(app, enemy, attacker_direction)
    local combat, place, attacker, status_effect = app.player_combat, Difficulty.place(enemy), enemy.position, enemy.stats.touch_status_effect
    local power = Difficulty.power(combat, place, enemy.stats.touch_damage, enemy.boss)
    local rolled = PlayerHitDamage.resolve(power, Difficulty.defense(combat), app.random_state:next_byte())
    assert(rolled.ok, rolled.error)
    rolled.damage = Difficulty.taken(combat, place, rolled.damage)
    PlayerContact.wound(app, { damage = rolled.damage, status_effect = status_effect }, attacker, attacker_direction)
    return rolled
end

-- The body pass of moveObject: an enemy the shield does not turn away hurts.
function PlayerContact.resolve_bodies(app)
    if not PlayerContact.vulnerable(app) then
        app.last_shield_contact = nil
        return
    end
    local contact = app.shield_contact:resolve(app.targets,
        app.player_combat.shield_elements or 0, app.player_combat.main_game_state or 0)
    assert(contact.ok, contact.error)
    app.last_shield_contact = contact.blocked and contact.object_id or nil
    if contact.blocked or not contact.target then return end
    local target = contact.target
    PlayerContact.touch(app, target, target.direction)
end

-- tileScriptOrSpikeDamage 00:1746 for the move just made: level * player level, no throw.
function PlayerContact.spikes(app, previous)
    if not PlayerContact.vulnerable(app) then return { ok = true } end
    local world, position = app.world, app.simulation.position
    local room, previous_room = world:room_position(position), world:room_position(previous)
    if not room or not previous_room or room.x ~= previous_room.x or room.z ~= previous_room.z then
        return { ok = true }
    end
    local probes, probe_error = Touch.probes(Touch.beside_wall(world:source_pixel_position(previous),
        world:source_pixel_position(position)))
    if not probes then return { ok = false, error = probe_error } end
    if #probes == 0 then return { ok = true } end
    local art, words = app.room_art_runtime:current(), app.map_collision.metatile_attributes
    local level, level_error = Touch.spike_level(probes, function(tile_x, tile_y)
        return MetatileAttributes.word(art, words, room, tile_x, tile_y)
    end)
    if level_error then return { ok = false, error = level_error } end
    if not level then return { ok = true } end
    assert(app.player_vitals:subtract_damage(level * app.progression.level).ok)
    assert(app.audio_session:sound_effect(PlayerHurt.HIT_SFX))
    app.player_hurt:spike()
    return { ok = true, level = level }
end

-- playerDamagedEffect before the move. Answers whether the throw moved the player this tick, in which
-- case the pad does not, and publishes what the sprite shows.
function PlayerContact.advance_hurt(app)
    local simulation, effect = app.simulation, app.player_hurt:tick()
    simulation.hurt_pose, simulation.hurt_hidden = effect.pose, effect.hidden
    if effect.phase == "thrown" then
        simulation:push(effect.facing, PlayerHurt.KNOCKBACK_PIXELS)
        return true
    end
    if effect.phase == "stopped" then
        if effect.facing then simulation:face(effect.facing) end
        simulation:snap_to_grid()
    elseif effect.phase == "over" then
        simulation:snap_to_grid()
    end
    return false
end

-- checkForPlayerDeath, once per tick. The guest skips it while a script runs, so the last blow of a
-- script's own scene does not end the game. Answers whether the death script started.
function PlayerContact.check_death(app)
    if app.player_vitals.current_hp > 0 or app.room_session:offstage() or RoomFlow.script_running(app)
        or not app.room_session.current then
        return false
    end
    PlayerAttack.stop(app)
    assert(app.audio_session:sound_effect(PlayerContact.DEATH_SFX))
    local story, story_error = Scripts.story_for_index(app.rom_bytes, PlayerContact.DEATH_SCRIPT)
    assert(story, story_error)
    local started = RoomFlow.start_story(app, app.room_session.current, story)
    assert(started.ok, started.error)
    return true
end

return PlayerContact

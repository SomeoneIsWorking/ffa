local Npc = require("love.assets.npc")
local ChestAssets = require("love.assets.death_chest_assets")
local ChestScripts = require("love.assets.npc_chest_scripts")
local Runner = require("love.game.npc_chest_script_runner")
local ScriptEvents = require("love.game.script_events")

local Bootstrap = {}

-- `audio` is the playback owner (love/game/audio_session.lua), injected into the chest script's
-- effect owner so a chest script's sound_effect instruction reaches playback as it executes.
function Bootstrap.decode(rom, progression, inventory, random, audio)
    local assets, asset_error = ChestAssets.decode(rom)
    if not assets then return nil, asset_error end
    local indices, index_error = Npc.decode_chest_script_indices(rom)
    if not indices then return nil, index_error end
    local scripts = ChestScripts.decode(rom, indices.script_indices)
    if not scripts.ok then return nil, scripts.error end
    local runner = Runner.new(scripts, ScriptEvents.with_audio(progression, inventory, nil, audio), random)
    if runner.error ~= "" then return nil, runner.error end
    return { assets = assets, runner = runner }
end

return Bootstrap

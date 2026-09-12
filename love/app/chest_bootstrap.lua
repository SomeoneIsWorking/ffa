local Npc = require("love.assets.npc")
local ChestAssets = require("love.assets.death_chest_assets")
local ChestScripts = require("love.assets.npc_chest_scripts")
local Lifecycle = require("love.game.room_npc_lifecycle")
local Runner = require("love.game.npc_chest_script_runner")
local ScriptEvents = require("love.game.script_events")

local Bootstrap = {}

function Bootstrap.prepare(rom, actors, world, progression, inventory, random)
    local assets, asset_error = ChestAssets.decode(rom)
    if not assets then return nil, asset_error end
    local lifecycle, lifecycle_error = Lifecycle.new(actors, assets, random, world)
    if not lifecycle then return nil, lifecycle_error end
    local indices, index_error = Npc.decode_chest_script_indices(rom)
    if not indices then return nil, index_error end
    local scripts = ChestScripts.decode(rom, indices.script_indices)
    if not scripts.ok then return nil, scripts.error end
    local runner = Runner.new(scripts, ScriptEvents.new(progression, inventory), random)
    if runner.error ~= "" then return nil, runner.error end
    return { lifecycle = lifecycle, runner = runner }
end

return Bootstrap

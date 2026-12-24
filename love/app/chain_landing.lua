-- Where the hero stands once the chain is in. A swing from between the 8 px grid's lines may let go of its post halfway: a hero left
-- where nobody can stand is drawn on over it, or back to where they swung (issue 0228).
local ChainLanding = { TILES = 3 }

-- `app.chain_pull` is what love/app/attack_effects.lua noted at the first pull: { from, step }.
function ChainLanding.settle(app)
    local pull, simulation = app.chain_pull, app.simulation
    app.chain_pull = nil
    if not pull then return end
    local at = simulation.position
    for tiles = 0, ChainLanding.TILES do
        local position = { x = at.x + pull.step[1] * tiles, z = at.z + pull.step[2] * tiles }
        position.y = app.world:ground_at(position)
        if position.y then
            if tiles > 0 then simulation.position = position end
            return
        end
    end
    simulation.position = pull.from
end

return ChainLanding

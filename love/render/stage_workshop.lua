-- Has the chunks of hand-designed stages built on other threads, so that the game never stops for it. The orders carry names and keys
-- only; each thread reads the places from the same files itself.
local StageWorkshop = {}

-- How many threads build, how many orders one may have before it, and how many answers a frame takes in.
local HANDS, BEFORE_IT, TAKEN = 3, 2, 3
local hands, results, waiting, last = {}, nil, {}, 0

-- With `patient` whoever needs a chunk waits for it: for pictures and films, where every frame must be whole.
StageWorkshop.patient = false

-- `maps` are the maps to read before they are needed, the first ones first.
function StageWorkshop.open(rom, maps)
    StageWorkshop.close()
    results = love.thread.newChannel()
    for index = 1, math.max(1, math.min(HANDS, math.floor(love.system.getProcessorCount() / 2))) do
        local orders = love.thread.newChannel()
        local thread = love.thread.newThread("love/render/stage_worker.lua")
        thread:start(orders, results, rom, maps)
        hands[index] = { thread = thread, orders = orders, busy = 0 }
    end
end

function StageWorkshop.close()
    for _, hand in ipairs(hands) do
        hand.orders:clear()
        hand.orders:push({ stop = true })
        hand.thread:wait()
    end
    hands, results, waiting = {}, nil, {}
end

-- Orders a chunk; `done(answer)` is called once it is built. False when all hands are full: at `BEFORE_IT` orders, or at one if it is
-- `early`, for what nobody sees yet.
function StageWorkshop.ask(order, done, early)
    assert(hands[1], "the workshop is closed")
    local free
    for _, hand in ipairs(hands) do
        if hand.busy < (early and 1 or BEFORE_IT) and (not free or hand.busy < free.busy) then free = hand end
    end
    if not free then return false end
    last = last + 1
    order.id, free.busy = last, free.busy + 1
    waiting[last] = { done = done, hand = free }
    free.orders:push(order)
    return true
end

local function take(answer)
    local asked = waiting[answer.id]
    waiting[answer.id] = nil
    asked.hand.busy = asked.hand.busy - 1
    asked.done(answer)
end

local function check()
    for _, hand in ipairs(hands) do
        local problem = hand.thread:getError()
        if problem then error(problem, 0) end
    end
end

-- Takes in what is done; `wait` waits for one more.
function StageWorkshop.collect(wait)
    if not results then return end
    if wait then
        local answer
        repeat
            check()
            answer = results:demand(0.25)
        until answer
        return take(answer)
    end
    check()
    for _ = 1, TAKEN do
        local answer = results:pop()
        if not answer then return end
        take(answer)
    end
end

return StageWorkshop

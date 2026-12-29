local gfx <const> = playdate.graphics

-- Light snowfall drawn over the play area in rooms whose LDtk level field "Snow" is ticked.
-- Flakes live in screen space but shift with the camera (nearer flakes more), so they
-- feel like part of the world. Leaving a snowy room lets the flakes fall off-screen
-- instead of popping out; entering one lets them drift in from the top.

Snow = {}

Snow.MAX_FLAKES = 26        -- flakes on screen at full density
Snow.SPAWN_CHANCE = 0.35    -- chance per frame to add a flake while below MAX_FLAKES
Snow.COLOR = gfx.kColorWhite -- try gfx.kColorXOR to keep flakes visible over white tiles

-- Heavy mode (see Snow.setHeavy): a blizzard for scripted moments like the avalanche
Snow.HEAVY_MAX_FLAKES = 110
Snow.HEAVY_SPAWN_PER_FRAME = 1
Snow.HEAVY_SPEED = 2.4      -- fall speed multiplier
Snow.HEAVY_WIND = 0.9       -- sideways push, px/frame

local SCREEN_W <const> = 400
local SCREEN_H <const> = 240
local MARGIN <const> = 4
local CUT_DISTANCE <const> = 60 -- a bigger camera jump in one frame is a cut (door, respawn)

local flakes = {}
local alive = 0
local heavy = false
local maxFlakes = Snow.MAX_FLAKES   -- current cap: MAX_FLAKES, or HEAVY_MAX_FLAKES in heavy mode
local lastOx, lastOy

local function spawn(f, anywhere)
    f.alive = true
    f.near = math.random() < 0.3                 -- near flakes: bigger, faster, more parallax
    f.depth = f.near and 0.9 or 0.5
    f.x = math.random(0, SCREEN_W)
    f.y = anywhere and math.random(-MARGIN, SCREEN_H) or -math.random(1, MARGIN)
    f.vy = (f.near and 0.6 or 0.3) + math.random() * 0.3
    f.drift = (math.random() - 0.5) * 0.15       -- slight steady sideways wind
    if heavy then
        f.vy *= Snow.HEAVY_SPEED
        f.drift = f.drift + Snow.HEAVY_WIND * (0.5 + math.random() * 0.5)
    end
    f.phase = math.random() * 6.283
    f.swaySpeed = 0.03 + math.random() * 0.04
    f.sway = f.near and 0.35 or 0.2
    alive += 1
end

for i = 1, Snow.HEAVY_MAX_FLAKES do
    flakes[i] = { alive = false }
end

--- Switches between normal snowfall and a heavy blizzard (more flakes, faster, blown sideways).
--- Turning it off lets the extra flakes fall out of view.
function Snow.setHeavy(on)
    heavy = on and true or false
    maxFlakes = heavy and Snow.HEAVY_MAX_FLAKES or Snow.MAX_FLAKES
end

function Snow.isHeavy()
    return heavy
end

--- Whether the given level has snow ticked in LDtk.
function Snow.isSnowy(level_name)
    return level_name ~= nil and LDtk.get_custom_data(level_name, "Snow") == true
end

--- Moves the flakes one frame. Call after the camera has set the draw offset.
--- @param enabled boolean whether the current room is snowing
function Snow.update(enabled)
    local ox, oy = gfx.getDrawOffset()
    local dx, dy = 0, 0
    if lastOx and math.abs(ox - lastOx) < CUT_DISTANCE and math.abs(oy - lastOy) < CUT_DISTANCE then
        dx, dy = ox - lastOx, oy - lastOy
    end
    lastOx, lastOy = ox, oy

    for _, f in ipairs(flakes) do
        if f.alive then
            f.phase += f.swaySpeed
            f.x += f.drift + math.sin(f.phase) * f.sway + dx * f.depth
            f.y += f.vy + dy * f.depth

            local out = f.y > SCREEN_H + MARGIN or f.y < -MARGIN * 4
                or f.x < -MARGIN or f.x > SCREEN_W + MARGIN
            if out then
                if not enabled or alive > maxFlakes then
                    f.alive = false -- snow is stopping (or thinning out): let it leave
                    alive -= 1
                elseif f.y > SCREEN_H + MARGIN then
                    f.y = -MARGIN
                    f.x = math.random(0, SCREEN_W)
                elseif f.y < -MARGIN * 4 then
                    f.y = SCREEN_H                  -- camera moved down fast
                elseif f.x < -MARGIN then
                    f.x = SCREEN_W + MARGIN
                else
                    f.x = -MARGIN
                end
            end
        end
    end

    if enabled and alive < maxFlakes then
        -- first flakes of a fresh snowfall scatter over the screen so it doesn't start empty.
        -- A blizzard is meant to be seen starting, so it always comes in from the top.
        local anywhere = alive == 0 and not heavy
        local budget = heavy and Snow.HEAVY_SPAWN_PER_FRAME or 1
        for _, f in ipairs(flakes) do
            if alive >= maxFlakes then break end
            if not f.alive and (anywhere or heavy or math.random() < Snow.SPAWN_CHANCE) then
                spawn(f, anywhere)
                if not anywhere then
                    budget -= 1
                    if budget <= 0 then break end
                end
                if alive >= maxFlakes // 2 and anywhere then break end -- seed half, the rest falls in
            end
        end
    end
end

--- Draws the flakes in screen space. Call with the draw offset reset to 0, 0.
function Snow.draw()
    if alive == 0 then return end
    gfx.setColor(Snow.COLOR)
    for _, f in ipairs(flakes) do
        if f.alive then
            local x, y = math.floor(f.x), math.floor(f.y)
            if f.near then
                gfx.fillRect(x, y, 2, 2)
            else
                gfx.drawPixel(x, y)
            end
        end
    end
end

--- Whether no flakes are left on screen.
function Snow.isEmpty()
    return alive == 0
end

--- Removes every flake at once (e.g. a hard scene change).
function Snow.clear()
    for _, f in ipairs(flakes) do f.alive = false end
    alive = 0
    Snow.setHeavy(false)
end

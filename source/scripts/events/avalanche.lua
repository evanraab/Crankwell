local gfx <const> = playdate.graphics

-- The avalanche set piece: the player touches a start zone, freezes while the room rumbles,
-- then heavy snow starts piling up from the TOP of the room, a line that creeps down towards
-- the floor. If it reaches the player they are buried (death + respawn). Reaching the stop
-- zone (bottom right of the room) ends it and the snow melts away.
--
-- Set it up in LDtk with two `EventTrigger` entities (see eventTrigger.lua):
--   start zone: eventId = "avalanche". `duration` = seconds for the snow to fill the room
--               from top to bottom. Default 60. Lower = harder.
--   stop zone:  eventId = "avalancheStop", once = false (so reaching it early or dying
--               doesn't use it up). Does nothing unless the snow is filling the room.
--
-- Both scripts are in eventScripts.lua. This file owns what happens between them: the
-- growing pile, the death check, the reset after death.
-- Dying (or leaving the room) resets everything, so touching the start zone again re-runs it.

local EVENT_ID <const> = "avalanche"

local DEFAULT_FILL_SECONDS <const> = 60
local FRAMES_PER_SECOND <const> = 30
local MELT_SPEED <const> = 3          -- px/frame the pile retreats upwards once it is stopped
local BURY_MARGIN <const> = 4         -- the pile kills once it reaches this far above the player's centre
local RUMBLE_INTERVAL <const> = 75    -- frames between small tremors while the snow is filling
local COLUMN_WIDTH <const> = 3
local FRINGE <const> = 10             -- dithered fuzz under the pile's edge
local Z_PILE <const> = 200            -- over the player (100): you see yourself get buried

--- @class Avalanche
Avalanche = {
    phase = nil,     -- nil (idle) | "intro" | "filling" | "melting"
    level = nil,     -- level the avalanche is happening in
    rect = nil,      -- that level's world rect
    depth = 0,       -- px of snow stacked from the room's top edge
    speed = 0,       -- px per frame the pile grows while filling
    tremor = 0,
    sprite = nil,
}

-- Rugged, lumpy surface: several sines of different lengths, drifting as the pile grows so
-- the drifts look like they are building up rather than sliding down as one sheet
local function bumpFor(column, depth)
    return 12
        + 5 * math.sin(column * 0.23 + depth * 0.045)
        + 4 * math.sin(column * 0.61 - depth * 0.07)
        + 2.5 * math.sin(column * 1.7 + depth * 0.11)
        + 1.5 * math.sin(column * 4.3)
end

local function createSprite(rect)
    local sprite = gfx.sprite.new()
    sprite:setSize(rect.width, rect.height)
    sprite:setCenter(0, 0)
    sprite:moveTo(rect.x, rect.y)
    sprite:setZIndex(Z_PILE)
    sprite:setUpdatesEnabled(false)
    sprite.draw = function()
        local depth = Avalanche.depth
        if depth <= 0 then return end
        -- every column, every time: the engine clips to the screen, and not trusting the
        -- dirty-rect arguments keeps the pile from vanishing if their space isn't what I think
        for column = 0, (rect.width - 1) // COLUMN_WIDTH do
            local bottom = math.floor(depth - 12 + bumpFor(column, depth))
            if bottom > 0 then
                gfx.setColor(gfx.kColorWhite)
                gfx.fillRect(column * COLUMN_WIDTH, 0, COLUMN_WIDTH, bottom)
                -- loose, crumbly snow under the edge, thinning out downwards
                gfx.setDitherPattern(0.75, gfx.image.kDitherTypeBayer8x8)
                gfx.fillRect(column * COLUMN_WIDTH, bottom, COLUMN_WIDTH, FRINGE // 2)
                gfx.setDitherPattern(0.4, gfx.image.kDitherTypeBayer8x8)
                gfx.fillRect(column * COLUMN_WIDTH, bottom + FRINGE // 2, COLUMN_WIDTH, FRINGE // 2)
            end
        end
        gfx.setColor(gfx.kColorWhite) -- back to a solid colour
    end
    sprite:add()
    return sprite
end

--------------------------------------------------------------------------------
-- State changes (called by the event script and the stop zone)
--------------------------------------------------------------------------------

-- Snow starts falling heavily, but the pile hasn't started to grow yet
function Avalanche.begin(level, rect)
    Avalanche.phase = "intro"
    Avalanche.level = level
    Avalanche.rect = rect
    Avalanche.depth = 0
    Avalanche.tremor = 0
    Avalanche.sprite = createSprite(rect)
    Snow.setHeavy(true)
    -- the blizzard is drawn straight onto the screen, so every frame has to be redrawn
    -- completely or the flakes smear
    gfx.sprite.setAlwaysRedraw(true)
end

-- The pile starts creeping down; it reaches the room's floor after `seconds`
function Avalanche.startFilling(seconds)
    if Avalanche.phase ~= "intro" then return end
    seconds = (seconds and seconds > 0) and seconds or DEFAULT_FILL_SECONDS
    Avalanche.speed = Avalanche.rect.height / (seconds * FRAMES_PER_SECOND)
    Avalanche.phase = "filling"
end

-- The player made it: the snow stops falling and the pile melts back up out of the room
function Avalanche.stop()
    if Avalanche.phase ~= "filling" then return end
    Avalanche.phase = "melting"
    Snow.setHeavy(false)
end

-- Throws the avalanche away entirely. If the player hadn't beaten it yet, it can be triggered
-- again; once beaten (melting, or long over) it stays gone for the session.
function Avalanche.reset()
    if Avalanche.wantsSnow() then Events.fired[EVENT_ID] = nil end
    if Avalanche.sprite then
        Avalanche.sprite:remove()
        Avalanche.sprite = nil
    end
    if Avalanche.phase then
        Snow.clear()
        gfx.sprite.setAlwaysRedraw(false)
    end
    Avalanche.phase = nil
    Avalanche.level = nil
    Avalanche.rect = nil
    Avalanche.depth = 0
end

-- Whether the room should have snowfall right now (read by main.lua for Snow.update)
function Avalanche.wantsSnow()
    return Avalanche.phase == "intro" or Avalanche.phase == "filling"
end

function Avalanche.isActive()
    return Avalanche.phase ~= nil
end

--------------------------------------------------------------------------------
-- Per frame
--------------------------------------------------------------------------------

function Avalanche.update()
    local phase = Avalanche.phase
    if not phase then return end

    local scene = Events.scene
    local player = scene and scene.player
    if not player then return end

    -- left the room: the snow is gone (reset decides whether it can start over)
    if scene.level_name ~= Avalanche.level then
        Avalanche.reset()
        return
    end

    if phase == "melting" then
        Avalanche.depth -= MELT_SPEED
        if Avalanche.depth <= 0 then
            Avalanche.reset()
        else
            Avalanche.sprite:markDirty()
        end
        return
    end

    if phase ~= "filling" or player.dead then return end

    Avalanche.depth = math.min(Avalanche.depth + Avalanche.speed, Avalanche.rect.height)
    Avalanche.sprite:markDirty()

    Avalanche.tremor += 1
    if Avalanche.tremor >= RUMBLE_INTERVAL then
        Avalanche.tremor = 0
        scene.camera:shake(2, 20)
    end

    -- buried? depth is measured from the top of the room, player.y is a world position
    local pileBottom = Avalanche.rect.y + Avalanche.depth
    if pileBottom >= player.y - BURY_MARGIN then
        player:die()
    end
end

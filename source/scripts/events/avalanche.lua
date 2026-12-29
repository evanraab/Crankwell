local gfx <const> = playdate.graphics

-- The avalanche set piece: the player touches a start zone, freezes while the room rumbles,
-- then heavy snow starts piling up from the TOP of the room, a line that creeps down towards
-- the floor. If it reaches the player they are buried (death + respawn). Reaching the stop
-- zone ends it: the snow pours in behind them and seals the way back (see snowSeal.lua).
--
-- Set it up in LDtk with two `EventTrigger` entities (see eventTrigger.lua):
--   start zone: eventId = "avalanche". `duration` = seconds for the snow to fill the room
--               from top to bottom. Default 60. Lower = harder.
--   stop zone:  eventId = "avalancheStop", once = false (so reaching it early or dying
--               doesn't use it up). Does nothing unless the snow is filling the room.
--               Put its TOP edge where the snow should end, e.g. the bottom of a gap: every
--               open tile above that line gets filled and becomes solid.
--   later on:   eventId = "clearAvalancheSnow", anywhere in the game, removes it again.
--
-- Both scripts are in eventScripts.lua. This file owns what happens between them: the
-- growing pile, the death check, the reset after death.
--
-- Dying once the snow is filling the room is a retry: GameScene puts the player back where they
-- got control, respawns this room's enemies and calls Avalanche.restart(), which skips the
-- opening. Leaving the room before the stop zone resets it all, so the start zone works again.

local EVENT_ID <const> = "avalanche"

local DEFAULT_FILL_SECONDS <const> = 30
local FRAMES_PER_SECOND <const> = 30
local POUR_FRAMES <const> = 5         -- how long the snow takes to rush in once the player is safe; much
                                      -- longer and the gap has scrolled off screen as they fall
local BURY_MARGIN <const> = 4         -- the pile kills once it reaches this far above the player's centre
local RUMBLE_INTERVAL <const> = 75    -- frames between small tremors while the snow is filling
local COLUMN_WIDTH <const> = 3
local FRINGE <const> = 10             -- dithered fuzz under the pile's edge
local Z_PILE <const> = 200            -- over the player (100): you see yourself get buried

--- @class Avalanche
Avalanche = {
    phase = nil,     -- nil (idle) | "intro" | "filling" | "pouring" | "settling"
    level = nil,     -- level the avalanche is happening in
    rect = nil,      -- that level's world rect
    depth = 0,       -- px of snow stacked from the room's top edge
    speed = 0,       -- px per frame the pile grows while filling
    tremor = 0,
    sprite = nil,
    seal = nil,      -- the SnowSeal room being filled while "pouring"
    retry = nil,     -- { level, x, y }: where dying puts the player, while the snow is filling
}

-- The pile is a plain white block with a rugged strip along its lower edge. Drawing that strip
-- column by column is slow on the device, so each shape is drawn into an image the first time
-- it's needed and reused from then on. The pile steps through the shapes as it grows, so the
-- drifts look like they are building up rather than sliding down as one sheet.
local EDGE_SHAPES <const> = 20
local EDGE_STEP <const> = 7           -- px of growth before moving on to the next shape
local EDGE_MIDDLE <const> = 12        -- where the average edge sits within the strip
local EDGE_HEIGHT <const> = 25 + FRINGE
local edgeCache = { width = nil, images = {} }

-- Lumps from several sines of different lengths. Whole multiples of `turn`, so the last shape
-- leads smoothly back into the first.
local function bumpFor(column, turn)
    return EDGE_MIDDLE
        + 5 * math.sin(column * 0.23 + turn)
        + 4 * math.sin(column * 0.61 - turn * 2)
        + 2.5 * math.sin(column * 1.7 + turn * 3)
        + 1.5 * math.sin(column * 4.3)
end

local function edgeImage(width, depth)
    if edgeCache.width ~= width then
        edgeCache.width = width
        edgeCache.images = {}
    end
    local shape = math.floor(depth / EDGE_STEP) % EDGE_SHAPES
    local image = edgeCache.images[shape]
    if image then return image end

    image = gfx.image.new(width, EDGE_HEIGHT)
    gfx.pushContext(image)
    local turn = shape / EDGE_SHAPES * 2 * math.pi
    for column = 0, (width - 1) // COLUMN_WIDTH do
        local x = column * COLUMN_WIDTH
        local bottom = math.max(0, math.floor(bumpFor(column, turn)))
        gfx.setColor(gfx.kColorWhite)
        gfx.fillRect(x, 0, COLUMN_WIDTH, bottom)
        -- loose, crumbly snow under the edge, thinning out downwards
        gfx.setDitherPattern(0.75, gfx.image.kDitherTypeBayer8x8)
        gfx.fillRect(x, bottom, COLUMN_WIDTH, FRINGE // 2)
        gfx.setDitherPattern(0.4, gfx.image.kDitherTypeBayer8x8)
        gfx.fillRect(x, bottom + FRINGE // 2, COLUMN_WIDTH, FRINGE // 2)
    end
    gfx.popContext()
    edgeCache.images[shape] = image
    return image
end

-- The rugged edge for snow `depth` px deep in a room `width` px wide: its image, and the y
-- (from the room's top) to draw it at. Everything above that y is plain white.
function Avalanche.edge(width, depth)
    return edgeImage(width, depth), math.floor(depth) - EDGE_MIDDLE
end

local function createSprite(rect)
    local sprite = gfx.sprite.new()
    sprite:setSize(rect.width, rect.height)
    sprite:setCenter(0, 0)
    sprite:moveTo(rect.x, rect.y)
    sprite:setZIndex(Z_PILE)
    sprite:setUpdatesEnabled(false)
    sprite.draw = function()
        if Avalanche.depth <= 0 then return end
        local edge, edgeTop = Avalanche.edge(rect.width, Avalanche.depth)
        if edgeTop > 0 then
            gfx.setColor(gfx.kColorWhite)
            gfx.fillRect(0, 0, rect.width, edgeTop)
        end
        edge:draw(0, edgeTop)
    end
    sprite:add()
    return sprite
end

--------------------------------------------------------------------------------
-- State changes (called by the event script and the stop zone)
--------------------------------------------------------------------------------

-- Removes the pile and every flake; doesn't touch the retry point or the event's fired state
local function clearSnow()
    if Avalanche.sprite then
        Avalanche.sprite:remove()
        Avalanche.sprite = nil
    end
    if Avalanche.phase then
        Snow.clear()
        gfx.sprite.setAlwaysRedraw(false)
    end
    Avalanche.phase = nil
    Avalanche.seal = nil
    Avalanche.depth = 0
end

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

-- The pile starts creeping down; it reaches the room's floor after `seconds`. Where the player
-- stands right now becomes the retry point.
function Avalanche.startFilling(seconds)
    if Avalanche.phase ~= "intro" then return end
    seconds = (seconds and seconds > 0) and seconds or DEFAULT_FILL_SECONDS
    Avalanche.speed = Avalanche.rect.height / (seconds * FRAMES_PER_SECOND)
    Avalanche.phase = "filling"
    local player = Events.scene.player
    Avalanche.retry = { level = Avalanche.level, x = player.x, y = player.y }
end

-- After a death: the old snow is gone and it starts over straight away, at the same speed and
-- without the opening. The event stays "fired", so standing in the start zone can't replay it.
function Avalanche.restart()
    if not Avalanche.retry then return end
    clearSnow()
    Avalanche.begin(Avalanche.level, Avalanche.rect)
    Avalanche.phase = "filling"
end

-- The player made it: the snow stops falling, and what's up there pours down to world height
-- `bottomY`, into the open tiles only. See EventScripts.avalancheStop for the rest.
function Avalanche.pour(bottomY)
    if Avalanche.phase ~= "filling" then return end
    local bottom = bottomY - Avalanche.rect.y
    -- start from the top of the screen if the pile is further up, so all of it is seen
    local viewTop = Events.scene.camera.y - Avalanche.rect.y
    local depth = math.min(math.max(Avalanche.depth, viewTop), bottom)
    Avalanche.sprite:remove() -- the seal's own sprite takes over
    Avalanche.sprite = nil
    Avalanche.seal = SnowSeal.start(Avalanche.level, bottom, depth)
    Avalanche.speed = (Avalanche.seal.bottom - depth) / POUR_FRAMES
    Avalanche.phase = "pouring"
    Avalanche.retry = nil -- beaten: dying uses the normal checkpoint again
    Snow.setHeavy(false)
end

function Avalanche.isFilling()
    return Avalanche.phase == "filling"
end

function Avalanche.isPouring()
    return Avalanche.phase == "pouring"
end

-- Throws the avalanche away entirely. If the player hadn't beaten it yet, it can be triggered
-- again; once beaten (pouring, or long over) it stays gone for the session.
function Avalanche.reset()
    if Avalanche.wantsSnow() then Events.fired[EVENT_ID] = nil end
    clearSnow()
    Avalanche.level = nil
    Avalanche.rect = nil
    Avalanche.retry = nil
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
    if scene.camera.transition then return end -- player is frozen (leaving, or fading back in)

    if phase == "pouring" then
        local seal = Avalanche.seal
        seal.depth = math.min(seal.depth + Avalanche.speed, seal.bottom)
        if seal.depth >= seal.bottom then Avalanche.phase = "settling" end
        return
    elseif phase == "settling" then
        if Snow.isEmpty() then Avalanche.reset() end -- the last flakes have left the screen
        return
    end

    if phase ~= "filling" or player.dead then return end

    Avalanche.depth = math.min(Avalanche.depth + Avalanche.speed, Avalanche.rect.height)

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

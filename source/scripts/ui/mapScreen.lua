local pd <const> = playdate
local gfx <const> = pd.graphics
local ldtk <const> = LDtk

-- Full-screen map, opened and closed with B. Only rooms the player has been in are drawn
-- (GameScene.visitedLevels, filled in by setActiveLevel). It opens centered on the player;
-- the d-pad scrolls it. While it is open main.lua pauses the game.
MapScreen = {
    scene = nil,
    panX = 0, panY = 0, -- world point at the center of the screen
}

local SCREEN_W <const> = 400
local SCREEN_H <const> = 240
local SCALE <const> = 1 / 10         -- a 400x240 room is drawn 40x24
local SCROLL_SPEED <const> = 4       -- screen pixels per frame while the d-pad is held
local BLINK_MS <const> = 300         -- current room / player marker blink

function MapScreen.isOpen()
    return MapScreen.scene ~= nil
end

-- Bounds of every visited room, in world pixels, so scrolling can't wander off into nothing.
local function visitedBounds(scene)
    local minX, minY, maxX, maxY
    for name in pairs(scene.visitedLevels) do
        local r = ldtk.get_rect(name)
        if r then
            minX = math.min(minX or r.x, r.x)
            minY = math.min(minY or r.y, r.y)
            maxX = math.max(maxX or r.x + r.width, r.x + r.width)
            maxY = math.max(maxY or r.y + r.height, r.y + r.height)
        end
    end
    return minX, minY, maxX, maxY
end

function MapScreen.open(scene)
    MapScreen.scene = scene
    local player = scene.player
    MapScreen.panX, MapScreen.panY = player.x, player.y
end

function MapScreen.close()
    MapScreen.scene = nil
    -- the sprite system only redraws dirty areas, so make it paint over the map
    gfx.sprite.addDirtyRect(0, 0, SCREEN_W, SCREEN_H)
end

-- Called by main.lua every frame while the map is open
function MapScreen.update()
    if pd.buttonJustPressed(pd.kButtonB) then
        MapScreen.close()
        return
    end

    local step = SCROLL_SPEED / SCALE
    if pd.buttonIsPressed(pd.kButtonLeft) then MapScreen.panX -= step end
    if pd.buttonIsPressed(pd.kButtonRight) then MapScreen.panX += step end
    if pd.buttonIsPressed(pd.kButtonUp) then MapScreen.panY -= step end
    if pd.buttonIsPressed(pd.kButtonDown) then MapScreen.panY += step end

    local minX, minY, maxX, maxY = visitedBounds(MapScreen.scene)
    if minX then
        MapScreen.panX = math.max(minX, math.min(maxX, MapScreen.panX))
        MapScreen.panY = math.max(minY, math.min(maxY, MapScreen.panY))
    end
end

local function toScreen(wx, wy)
    return SCREEN_W / 2 + (wx - MapScreen.panX) * SCALE,
           SCREEN_H / 2 + (wy - MapScreen.panY) * SCALE
end

function MapScreen.draw()
    local scene = MapScreen.scene
    if not scene then return end
    local blinkOn = (pd.getCurrentTimeMilliseconds() // BLINK_MS) % 2 == 0

    gfx.pushContext()
    gfx.setDrawOffset(0, 0)
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, 0, SCREEN_W, SCREEN_H)

    -- visited rooms: white blocks with a 1px black gap, so neighbouring rooms stay distinct
    for name in pairs(scene.visitedLevels) do
        local r = ldtk.get_rect(name)
        if r then
            local x, y = toScreen(r.x, r.y)
            local w, h = r.width * SCALE, r.height * SCALE
            gfx.setColor(gfx.kColorWhite)
            gfx.fillRect(x, y, w - 1, h - 1)
            if name == scene.level_name then
                -- the room you're in: dithered so it stands out
                gfx.setDitherPattern(0.5, gfx.image.kDitherTypeBayer2x2)
                gfx.fillRect(x + 2, y + 2, w - 5, h - 5)
                gfx.setColor(gfx.kColorWhite)
            end
        end
    end

    -- player marker
    if blinkOn then
        local px, py = toScreen(scene.player.x, scene.player.y)
        gfx.setColor(gfx.kColorWhite)
        gfx.fillCircleAtPoint(px, py, 4)
        gfx.setColor(gfx.kColorBlack)
        gfx.fillCircleAtPoint(px, py, 2)
    end

    -- header and controls, on black strips so rooms scroll underneath them
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, 0, SCREEN_W, 20)
    gfx.fillRect(0, SCREEN_H - 20, SCREEN_W, 20)
    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.drawTextAligned("*MAP*", SCREEN_W / 2, 3, kTextAlignment.center)
    gfx.drawTextAligned("B: close   D-pad: scroll", SCREEN_W / 2, SCREEN_H - 18, kTextAlignment.center)
    gfx.popContext()
end

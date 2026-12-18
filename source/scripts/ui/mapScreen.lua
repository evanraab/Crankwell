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
local BLINK_MS <const> = 300         -- player marker blink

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

local TILE_SIZE <const> = 20           -- world pixels per tile
local PX <const> = TILE_SIZE * SCALE  -- screen pixels per tile on the map (2)
-- sparse dots for a room's open space, so rooms read as lit areas against the black void
local FILL <const> = { 0x88, 0x00, 0x22, 0x00, 0x88, 0x00, 0x22, 0x00 }

local roomImages = {} -- level name -> its full map picture, made by captureRoom
-- level name -> what the player has seen of it: { cols, rows, seen = { [tile] = true },
-- img = the seen tiles of its picture, lastKey = the last view revealed }
local fog = {}

local function fogFor(levelName, cols, rows)
    local f = fog[levelName]
    if not f then
        f = { cols = cols, rows = rows, seen = {}, img = gfx.image.new(cols * PX, rows * PX, gfx.kColorClear) }
        fog[levelName] = f
    end
    return f
end

-- a room's top-left corner on screen, floored so rooms line up pixel for pixel
local function roomScreenPos(r)
    local x, y = toScreen(r.x, r.y)
    return math.floor(x), math.floor(y)
end

-- Makes a room's map picture from its tile layers (GameScene:addTileLayers passes them).
-- Open space is dotted, and a white line runs wherever open space meets a solid tile, so
-- the map shows the room's real shape. Open room edges stay open: they're the exits.
-- Called every time the room loads, so tiles removed by events show up on the next visit.
function MapScreen.captureRoom(levelName, layers)
    local cols, rows
    local solid = {}
    for _, entry in ipairs(layers) do
        if entry.emptyTiles then
            local empty = {}
            for _, id in ipairs(entry.emptyTiles) do empty[id] = true end
            local tm = entry.tilemap
            cols, rows = tm:getSize()
            for row = 0, rows - 1 do
                for col = 0, cols - 1 do
                    local index = tm:getTileAtPosition(col + 1, row + 1)
                    if index and index > 0 and not empty[index] then
                        solid[row * cols + col] = true
                    end
                end
            end
        end
    end
    if not cols then return end

    local function isSolid(col, row)
        if col < 0 or row < 0 or col >= cols or row >= rows then return false end
        return solid[row * cols + col] == true
    end

    local img = gfx.image.new(cols * PX, rows * PX, gfx.kColorClear)
    gfx.pushContext(img)
    gfx.setPattern(FILL)
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if not isSolid(col, row) then gfx.fillRect(col * PX, row * PX, PX, PX) end
        end
    end
    gfx.setColor(gfx.kColorWhite)
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            if not isSolid(col, row) then
                local x, y = col * PX, row * PX
                if isSolid(col - 1, row) then gfx.fillRect(x, y, 1, PX) end
                if isSolid(col + 1, row) then gfx.fillRect(x + PX - 1, y, 1, PX) end
                if isSolid(col, row - 1) then gfx.fillRect(x, y, PX, 1) end
                if isSolid(col, row + 1) then gfx.fillRect(x, y + PX - 1, PX, 1) end
                -- inside corners, so diagonal walls don't leave holes in the outline
                if isSolid(col - 1, row - 1) then gfx.drawPixel(x, y) end
                if isSolid(col + 1, row - 1) then gfx.drawPixel(x + PX - 1, y) end
                if isSolid(col - 1, row + 1) then gfx.drawPixel(x, y + PX - 1) end
                if isSolid(col + 1, row + 1) then gfx.drawPixel(x + PX - 1, y + PX - 1) end
            end
        end
    end
    gfx.popContext()
    roomImages[levelName] = img

    -- redo the seen part from the new picture (tiles may have changed since it was made)
    local f = fogFor(levelName, cols, rows)
    f.lastKey = nil
    f.img:clear(gfx.kColorClear)
    gfx.pushContext(f.img)
    for tile in pairs(f.seen) do
        local col, row = tile % cols, tile // cols
        img:draw(col * PX, row * PX, gfx.kImageUnflipped,
            pd.geometry.rect.new(col * PX, row * PX, PX, PX))
    end
    gfx.popContext()
end

-- Called by main.lua every frame with the camera's view (world pixels): the tiles of the
-- current room that are on screen become part of the map. A one-screen room is seen whole
-- as soon as you enter; bigger rooms fill in as you move through them.
function MapScreen.reveal(levelName, viewX, viewY, viewW, viewH)
    local full = roomImages[levelName]
    local f = fog[levelName]
    local r = ldtk.get_rect(levelName)
    if not (full and f and r) then return end

    local c0 = math.max(0, math.floor((viewX - r.x) / TILE_SIZE))
    local r0 = math.max(0, math.floor((viewY - r.y) / TILE_SIZE))
    local c1 = math.min(f.cols - 1, math.floor((viewX + viewW - 1 - r.x) / TILE_SIZE))
    local r1 = math.min(f.rows - 1, math.floor((viewY + viewH - 1 - r.y) / TILE_SIZE))
    if c0 > c1 or r0 > r1 then return end

    local key = c0 .. "," .. r0 .. "," .. c1 .. "," .. r1
    if f.lastKey == key then return end -- the view hasn't moved a whole tile
    f.lastKey = key

    local anyNew = false
    for row = r0, r1 do
        for col = c0, c1 do
            local tile = row * f.cols + col
            if not f.seen[tile] then
                f.seen[tile] = true
                anyNew = true
            end
        end
    end
    if not anyNew then return end

    local x, y = c0 * PX, r0 * PX
    gfx.pushContext(f.img)
    full:draw(x, y, gfx.kImageUnflipped,
        pd.geometry.rect.new(x, y, (c1 - c0 + 1) * PX, (r1 - r0 + 1) * PX))
    gfx.popContext()
end

function MapScreen.draw()
    local scene = MapScreen.scene
    if not scene then return end
    local blinkOn = (pd.getCurrentTimeMilliseconds() // BLINK_MS) % 2 == 0

    gfx.pushContext()
    gfx.setDrawOffset(0, 0)
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, 0, SCREEN_W, SCREEN_H)

    for name in pairs(scene.visitedLevels) do
        local r = ldtk.get_rect(name)
        if r then
            local x, y = roomScreenPos(r)
            local f = fog[name]
            if f then f.img:draw(x, y) end -- only what the player has seen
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

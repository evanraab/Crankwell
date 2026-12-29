local gfx <const> = playdate.graphics
local ldtk <const> = LDtk

-- Packed snow left behind by an avalanche: it fills every open tile of a room from the top
-- down to a line, and is solid, so nothing gets through. It stays for the rest of the session
-- (GameScene puts it back whenever the room loads) until SnowSeal.removeAll() is called, which
-- the "clearAvalancheSnow" event does.
--
-- Enemies under the snow are removed, and don't spawn again until it's gone.

local TILE_SIZE <const> = 20
local Z_SNOW <const> = 150   -- over the player (100) and everything lying in the room

--- @class SnowSeal
SnowSeal = {
    -- level name -> { bottom, depth, solid, rects, sprites }. Distances are px from the room's
    -- top: `bottom` is where the snow ends, `depth` how far it has poured so far.
    rooms = {},
}

-- The open (not solid) space above `bottom`, as few rects as possible, in room coordinates
local function openRects(level_name, bottom)
    local scene = Events.scene
    local layers = {}
    local cols = 0
    for _, entry in ipairs(scene.tileLayers[level_name] or {}) do
        if entry.emptyTiles then
            local empty = {}
            for _, id in ipairs(entry.emptyTiles) do empty[id] = true end
            layers[#layers + 1] = { tilemap = entry.tilemap, empty = empty }
            cols = math.max(cols, (entry.tilemap:getSize()))
        end
    end

    local function isOpen(col, row)
        for _, layer in ipairs(layers) do
            local index = layer.tilemap:getTileAtPosition(col + 1, row + 1)
            if index and index > 0 and not layer.empty[index] then return false end
        end
        return true
    end

    local rects = {}
    local above = {} -- "col,width" -> rect ending at the previous row, to extend downwards
    for row = 0, bottom // TILE_SIZE - 1 do
        local current = {}
        local start = nil
        for col = 0, cols do -- one past the last column closes a run that reaches the edge
            local open = col < cols and isOpen(col, row)
            if open and not start then
                start = col
            elseif not open and start then
                local key = start .. "," .. (col - start)
                local rect = above[key]
                if rect then
                    rect.h += TILE_SIZE
                else
                    rect = { x = start * TILE_SIZE, y = row * TILE_SIZE, w = (col - start) * TILE_SIZE, h = TILE_SIZE }
                    rects[#rects + 1] = rect
                end
                current[key] = rect
                start = nil
            end
        end
        above = current
    end
    return rects
end

-- The part of the edge image that lies across one rect, kept until the edge changes shape.
-- (image:draw's source rect argument draws nothing inside a sprite's draw, hence the copy.)
local function croppedEdge(r, edge)
    if r.edge ~= edge then
        local _, height = edge:getSize()
        r.edge = edge
        r.edgePiece = gfx.image.new(r.w, height)
        gfx.pushContext(r.edgePiece)
        edge:draw(-r.x, 0)
        gfx.popContext()
    end
    return r.edgePiece
end

local function drawSnow(room, width)
    local edge, edgeTop = Avalanche.edge(width, room.depth)
    for _, r in ipairs(room.rects) do
        if r.y < room.depth then
            -- the edge only shows in the rects the snow has just reached
            local reached = room.depth <= r.y + r.h
            local bottom = reached and edgeTop or r.y + r.h
            if bottom > r.y then
                gfx.setColor(gfx.kColorWhite)
                gfx.fillRect(r.x, r.y, r.w, bottom - r.y)
            end
            if reached then croppedEdge(r, edge):draw(r.x, edgeTop) end
        end
    end
end

-- Remembers a sprite with its level, so it goes away when the level unloads
local function track(level_name, room, sprite)
    room.sprites[#room.sprites + 1] = sprite
    local loaded = Events.scene.loadedLevels[level_name]
    if loaded then loaded[#loaded + 1] = sprite end
end

local function addSnowSprite(level_name, room)
    local rect = ldtk.get_rect(level_name)
    local sprite = gfx.sprite.new()
    sprite:setSize(rect.width, rect.height)
    sprite:setCenter(0, 0)
    sprite:moveTo(rect.x, rect.y)
    sprite:setZIndex(Z_SNOW)
    sprite:setUpdatesEnabled(false)
    sprite.draw = function() drawSnow(room, rect.width) end
    sprite:add()
    track(level_name, room, sprite)
end

local function addCollision(level_name, room)
    local rect = ldtk.get_rect(level_name)
    for _, r in ipairs(room.rects) do
        track(level_name, room, gfx.sprite.addEmptyCollisionSprite(rect.x + r.x, rect.y + r.y, r.w, r.h))
    end
end

-- Starts filling the (loaded) room `level_name`. `bottom` is where the snow stops, rounded to a
-- tile. Only for show until SnowSeal.makeSolid; the caller grows `depth` on the returned room.
function SnowSeal.start(level_name, bottom, depth)
    bottom = math.floor(bottom / TILE_SIZE) * TILE_SIZE
    local room = { bottom = bottom, depth = depth or bottom, solid = false, sprites = {} }
    room.rects = openRects(level_name, bottom)
    SnowSeal.rooms[level_name] = room
    addSnowSprite(level_name, room)
    return room
end

-- The snow has packed down: blocks everything. Make sure the player is clear of it first.
function SnowSeal.makeSolid(level_name)
    local room = SnowSeal.rooms[level_name]
    if not room or room.solid then return end
    room.depth = room.bottom
    room.solid = true

    local enemies = Events.scene.enemySprites[level_name] or {}
    for i = #enemies, 1, -1 do
        local x, y = enemies[i]:getPosition()
        if SnowSeal.isBuried(level_name, x, y) then
            enemies[i]:remove()
            table.remove(enemies, i)
        end
    end
    addCollision(level_name, room)
end

-- Whether world point x, y is under solid snow in that room
function SnowSeal.isBuried(level_name, _, y)
    local room = SnowSeal.rooms[level_name]
    return room ~= nil and room.solid and y < ldtk.get_rect(level_name).y + room.bottom
end

-- Called by GameScene while loading a level: puts its snow back, if it has any
function SnowSeal.onLevelLoaded(level_name)
    local room = SnowSeal.rooms[level_name]
    if not room then return end
    room.sprites = {}
    addSnowSprite(level_name, room)
    if room.solid then addCollision(level_name, room) end
end

-- Clears the snow from every room, loaded or not. Their enemies are back the next time the
-- room is entered.
function SnowSeal.removeAll()
    for _, room in pairs(SnowSeal.rooms) do
        for _, sprite in ipairs(room.sprites) do sprite:remove() end
    end
    SnowSeal.rooms = {}
end

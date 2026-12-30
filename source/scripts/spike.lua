
local gfx <const> = playdate.graphics

local spikeImage <const> = gfx.image.new("images/hazzards/spikes/spike")

local TILE <const> = 20
local PIVOT <const> = TILE / 2 -- tile centre, which the art and hitbox turn about
-- Hitbox of an upright spike, relative to the tile's top-left (the art fills the tile)
local HITBOX <const> = { x = 4, y = 6, w = 12, h = 14 }

-- Clockwise turn (degrees) from the upright art to point each way
local ANGLES <const> = { Up = 0, Right = 90, Down = 180, Left = 270 }

-- Turns the offset (dx, dy) clockwise by a multiple of 90 degrees (screen y points down)
local function rotate(dx, dy, angle)
    if angle == 90 then return -dy, dx
    elseif angle == 180 then return -dx, -dy
    elseif angle == 270 then return dy, -dx
    end
    return dx, dy
end

-- One image per direction, made on first use and shared by every spike
local images = { Up = spikeImage }
local function imageFor(direction)
    if not images[direction] then
        local w, h = spikeImage:getSize()
        local image = gfx.image.new(w, h)
        gfx.pushContext(image)
        spikeImage:drawRotated(w / 2, h / 2, ANGLES[direction])
        gfx.popContext()
        images[direction] = image
    end
    return images[direction]
end

-- The LDtk level containing a world position. Remembers the last one found, since a level's
-- spikes are all created together.
local levelNames, lastLevel
local function levelAt(x, y)
    local function contains(name)
        local r = LDtk.get_rect(name)
        return x >= r.x and x < r.x + r.width and y >= r.y and y < r.y + r.height
    end
    if lastLevel and contains(lastLevel) then return lastLevel end
    levelNames = levelNames or LDtk.get_level_names()
    for _, name in ipairs(levelNames) do
        if contains(name) then
            lastLevel = name
            return name
        end
    end
    return nil
end

-- True if the tile at a world position is tagged Solid. Reads the level data rather than the
-- wall sprites, so it also works in a neighbouring room that hasn't been loaded yet.
local function isWallAt(x, y)
    local level = levelAt(x, y)
    if not level then return false end
    local rect = LDtk.get_rect(level)
    local col, row = (x - rect.x) // TILE, (y - rect.y) // TILE
    for layerName, layer in pairs(LDtk.get_layers(level) or {}) do
        local id = layer.tiles and layer.tiles[row * layer.tilemap_width + col + 1] or 0
        if id > 0 then
            local solidIDs = LDtk.get_tileIDs(level, "Solid", layerName)
            if solidIDs and table.indexOfElement(solidIDs, id) then return true end
        end
    end
    return false
end

-- Points away from whichever neighbouring tile is solid: floor first, then ceiling, then
-- walls. The neighbour can be in the next room, for a spike on its room's edge. The bottom of
-- the room always counts as floor, so spikes lining a pit there don't turn to its side walls.
local function detectDirection(x, y)
    local cx, cy = x + PIVOT, y + PIVOT
    local onBottomRow = levelAt(cx, cy) ~= levelAt(cx, cy + TILE)
    if onBottomRow or isWallAt(cx, cy + TILE) then return "Up" end
    if isWallAt(cx, cy - TILE) then return "Down" end
    if isWallAt(cx - TILE, cy) then return "Right" end
    if isWallAt(cx + TILE, cy) then return "Left" end
    return "Up"
end

--- @class Spike : playdate.graphics.sprite
--- @overload fun(...): Spike
Spike = {}
class('Spike').extends(gfx.sprite)

-- touching it kills outright instead of costing a heart (checked in PlayerCollision)
Spike.instantKill = true


--- LDtk fields (optional):
---   direction  SpikeDirection   Up/Down/Left/Right; empty = detect from the touching wall
function Spike:init(x, y, entity)
    local fields = entity and entity.fields or {}
    local direction = ANGLES[fields.direction] and fields.direction or detectDirection(x, y)
    local angle = ANGLES[direction]
    self.direction = direction

    self:setZIndex(Z_INDEXES.Hazzard)
    self:setImage(imageFor(direction))
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:add()

    -- Turn the hitbox about the tile centre along with the art
    local ax, ay = rotate(HITBOX.x - PIVOT, HITBOX.y - PIVOT, angle)
    local bx, by = rotate(HITBOX.x + HITBOX.w - PIVOT, HITBOX.y + HITBOX.h - PIVOT, angle)
    local left = math.min(ax, bx) + PIVOT
    local top = math.min(ay, by) + PIVOT
    self:setTag(TAGS.Hazzard)
    self:setCollideRect(left, top, math.abs(bx - ax), math.abs(by - ay))
end


local gfx <const> = playdate.graphics

local spikeImage <const> = gfx.image.new("images/hazzards/spikes/spike")

local TILE <const> = 20
-- The art is drawn from the tile's top-left, so this is the tile centre in image coords
local PIVOT <const> = TILE / 2
-- Hitbox of an upright spike, relative to the tile's top-left
local HITBOX <const> = { x = 5, y = 10, w = 12, h = 12 }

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

-- The art hangs a few px past its tile (the base sinks into the ground), so a spike on a
-- room's edge would show in the neighbouring room. Returns the image with whatever falls
-- outside `room` (world rect) left blank; same size, so placement and hitbox don't change.
local clippedImages = {}
local function clipToRoom(image, direction, imageX, imageY, room)
    local w, h = image:getSize()
    local left = math.max(0, room.x - imageX)
    local top = math.max(0, room.y - imageY)
    local right = math.min(w, room.x + room.width - imageX)
    local bottom = math.min(h, room.y + room.height - imageY)
    if left == 0 and top == 0 and right == w and bottom == h then return image end

    local key = table.concat({ direction, left, top, right, bottom }, ",")
    if not clippedImages[key] then
        local clipped = gfx.image.new(w, h)
        gfx.pushContext(clipped)
        gfx.setClipRect(left, top, right - left, bottom - top)
        image:draw(0, 0)
        gfx.popContext()
        clippedImages[key] = clipped
    end
    return clippedImages[key]
end

local function isWallAt(x, y)
    for _, s in ipairs(gfx.sprite.querySpritesAtPoint(x, y)) do
        if s.isWall then return true end
    end
    return false
end

-- Points away from whichever neighbouring tile is solid: floor first, then ceiling, then
-- walls. Needs the level's walls to exist already (GameScene adds tiles before entities).
local function detectDirection(x, y)
    local cx, cy = x + PIVOT, y + PIVOT
    if isWallAt(cx, cy + TILE) then return "Up" end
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
--- `levelRect`: the LDtk level's world rect (x, y, width, height)
function Spike:init(x, y, entity, levelRect)
    local fields = entity and entity.fields or {}
    local direction = ANGLES[fields.direction] and fields.direction or detectDirection(x, y)
    local angle = ANGLES[direction]
    self.direction = direction

    local image = imageFor(direction)
    local w, h = image:getSize()

    -- The image turns about its own centre; place it so the tile centre stays put
    local px, py = rotate(PIVOT - w / 2, PIVOT - h / 2, angle)
    local imageX = x + PIVOT - (w / 2 + px)
    local imageY = y + PIVOT - (h / 2 + py)

    self:setZIndex(Z_INDEXES.Hazzard)
    self:setImage(clipToRoom(image, direction, imageX, imageY, levelRect))
    self:setCenter(0, 0)
    self:moveTo(imageX, imageY)
    self:add()

    -- Turn the hitbox about the tile centre too, then make it relative to the image
    local ax, ay = rotate(HITBOX.x - PIVOT, HITBOX.y - PIVOT, angle)
    local bx, by = rotate(HITBOX.x + HITBOX.w - PIVOT, HITBOX.y + HITBOX.h - PIVOT, angle)
    local left = math.min(ax, bx) + PIVOT + x - imageX
    local top = math.min(ay, by) + PIVOT + y - imageY
    self:setTag(TAGS.Hazzard)
    self:setCollideRect(left, top, math.abs(bx - ax), math.abs(by - ay))
end

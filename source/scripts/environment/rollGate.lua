local pd <const> = playdate
local gfx <const> = pd.graphics
local rollGateImage <const> = gfx.image.new("images/terrain/bramble-gate")

local TILE <const> = 20

local function isWallAt(x, y)
    for _, s in ipairs(gfx.sprite.querySpritesAtPoint(x, y)) do
        if s.isWall then return true end
    end
    return false
end

-- The art grows out of a wall on its right. Flip it when the wall is on the left instead.
-- A wall on just one side decides it. Otherwise (e.g. a gate in the level's outermost
-- column, with nothing past the level edge) it goes by which half of the level it's in.
-- Needs the level's walls to exist already (GameScene adds tiles before entities).
local function wallIsOnLeft(x, y, levelRect)
    local cx, cy = x + TILE / 2, y + TILE / 2
    local left, right = isWallAt(cx - TILE, cy), isWallAt(cx + TILE, cy)
    if left ~= right then return left end
    if levelRect then return cx < levelRect.x + levelRect.width / 2 end
    return false
end

--- @class RollGate : playdate.graphics.sprite
--- @overload fun(...): RollGate
RollGate = {}
class("RollGate").extends(playdate.graphics.sprite)

--- `levelRect`: the LDtk level's world rect (x, y, width, height)
function RollGate:init(x, y, entity, levelRect)
    RollGate.super.init(self)

    self:setImage(rollGateImage, wallIsOnLeft(x, y, levelRect) and gfx.kImageFlippedX or gfx.kImageUnflipped)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setCollideRect(0, 0, self:getSize())
    self:setTag(TAGS.RollGate)
    self:add()
end

function RollGate:update()
    RollGate.super.update(self)
end

function RollGate:allowPlayerThrough()

end

import "CoreLibs/object"
import "CoreLibs/sprites"

local gfx <const> = playdate.graphics

local SIZE <const> = 20           -- TILE_SIZE in GameScene
local PUSH_SPEED <const> = 1.5    -- slower than running, so it feels heavy
local GRAVITY <const> = 0.5
local MAX_FALL <const> = 8

-- placeholder art: black square with a white inset border
local blockImage <const> = gfx.image.new(SIZE, SIZE)
gfx.pushContext(blockImage)
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, 0, SIZE, SIZE)
    gfx.setColor(gfx.kColorWhite)
    gfx.drawRect(3, 3, SIZE - 6, SIZE - 6)
gfx.popContext()

-- weak keys so removed blocks (unloaded levels) get collected
local instances = setmetatable({}, { __mode = "k" })

--- @class PushBlock : playdate.graphics.sprite
--- @overload fun(...): PushBlock
PushBlock = {}
class('PushBlock').extends(gfx.sprite)

function PushBlock:init(x, y)
    PushBlock.super.init(self)
    self:setImage(blockImage)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setCollideRect(0, 0, SIZE, SIZE)
    self:setZIndex(Z_INDEXES.Platform)
    self.startX, self.startY = x, y
    self.pushX = 0
    self.yVelocity = 0
    instances[self] = true
    self:add()
end

-- Called by the player each frame they walk into the block; dir is -1 or 1.
function PushBlock:push(dir)
    self.pushX = dir * PUSH_SPEED
end

function PushBlock:collisionResponse(other)
    return gfx.sprite.kCollisionTypeSlide
end

function PushBlock:update()
    self.yVelocity = math.min(self.yVelocity + GRAVITY, MAX_FALL)
    -- only movable while resting on something, not mid-fall
    local dx = (self.yVelocity <= GRAVITY) and self.pushX or 0
    self.pushX = 0

    local _, _, collisions, length = self:moveWithCollisions(self.x + dx, self.y + self.yVelocity)
    for i = 1, length do
        local c = collisions[i]
        if c.normal.y == -1 then
            self.yVelocity = 0
            if c.other:getTag() == TAGS.Platform then
                c.other:addRider(self)
            end
        end
    end
end

function PushBlock:resetPosition()
    self:moveTo(self.startX, self.startY)
    self.yVelocity, self.pushX = 0, 0
end

-- Puts every block back where it spawned (called when the player respawns).
function PushBlock.resetAll()
    for block in pairs(instances) do
        block:resetPosition()
    end
end

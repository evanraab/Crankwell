local pd <const> = playdate
local gfx <const> = pd.graphics
local rollGateImage <const> = gfx.image.new("images/terrain/bramble-gate")

--- @class RollGate : playdate.graphics.sprite
--- @overload fun(...): RollGate
RollGate = {}
class("RollGate").extends(playdate.graphics.sprite)

function RollGate:init(x, y, entity)
    RollGate.super.init(self)

    self:setImage(rollGateImage)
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


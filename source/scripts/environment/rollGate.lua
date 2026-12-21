local pd <const> = playdate
local gfx <const> = pd.graphics

--- @class RollGate : playdate.graphics.sprite
--- @overload fun(...): RollGate
RollGate = {}
class("RollGate").extends(playdate.graphics.sprite)

function RollGate:init(x, y, entity)
    RollGate.super.init(self)
    
end

function RollGate:update()
    RollGate.super.update(self)
end

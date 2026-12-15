local pd <const> = playdate
local gfx <const> = pd.graphics

--- @class Ladder : playdate.graphics.sprite
--- @overload fun(...): Ladder
Ladder = {}
class("Ladder").extends(playdate.graphics.sprite)

function Ladder:init(x, y, entity)
    Ladder.super.init(self)
    
end

function Ladder:update()
    Ladder.super.update(self)
end

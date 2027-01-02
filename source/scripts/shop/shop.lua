local pd <const> = playdate
local gfx <const> = pd.graphics

--- @class Shop : playdate.graphics.sprite
--- @overload fun(...): Shop
Shop = {}
class("Shop").extends(playdate.graphics.sprite)

function Shop:init(x, y, entity)
    Shop.super.init(self)
    
end

function Shop:update()
    Shop.super.update(self)
end

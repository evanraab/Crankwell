--- @class Heart : Collectible
--- @overload fun(...): Heart
Heart = {}
class("Heart").extends(Collectible)

local HEAL_AMOUNT <const> = 1
local BOTTOM_PADDING <const> = 4

function Heart:init(x, y, entity)
    -- Collectible loads the image from this path and handles pickedUp / removal
    Heart.super.init(self, x, y, entity, "images/items/hearts/player-heart")
    if entity.fields.pickedUp then
        return
    end

    -- player-heart.png is 20x20 but the drawing ends at row 15 (4px of transparent padding below),
    -- so drop the sprite by that padding to rest the heart on the ground
    self:moveBy(0, BOTTOM_PADDING)
end

-- Called by Collectible:pickUp, which then marks it collected and removes it
function Heart:onPickUp(player)
    player:heal(HEAL_AMOUNT)
end

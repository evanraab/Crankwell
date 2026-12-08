--- @class Heart : Collectible
--- @overload fun(...): Heart
Heart = {}
class("Heart").extends(Collectible)

local HEAL_AMOUNT <const> = 1

function Heart:init(x, y, entity)
    -- Collectible loads the image from this path and handles pickedUp / removal
    Heart.super.init(self, x, y, entity, "images/items/hearts/player-heart")
end

-- Called by Collectible:pickUp, which then marks it collected and removes it
function Heart:onPickUp(player)
    player:heal(HEAL_AMOUNT)
end

--- Haypile currency pickups. Each tier is its own LDtk entity (pivot 0,0, 20x20, placed in
--- the cell just above the ground) that adds its value to the player's Haypile total when
--- touched. Collectible handles pickedUp, so a collected one stays gone when the room reloads.
---
--- To add a tier: add an entry to TIERS, register the class in GameScene's entitySpawners,
--- and add a matching entity in World.ldtk.

local TIERS <const> = {
    -- bottomPadding: transparent/empty rows under the drawing, so it rests on the ground
    Haypile = { value = 5, image = "images/haypile/flower", bottomPadding = 1 },
    Haypile50 = { value = 50, image = "images/haypile/haypile-50", bottomPadding = 0 }, -- placeholder art
}

--- @class Haypile : Collectible
--- @overload fun(...): Haypile
Haypile = {}
class("Haypile").extends(Collectible)

function Haypile:init(x, y, entity, tierName)
    local tier = TIERS[tierName or "Haypile"]
    self.value = tier.value
    Haypile.super.init(self, x, y, entity, tier.image)
    if entity.fields.pickedUp then
        return
    end
    self:moveBy(0, tier.bottomPadding)
end

-- Called by Collectible:pickUp, which then marks it collected and removes it
function Haypile:onPickUp(player)
    player:addHaypile(self.value)
end

--- The 50 tier. Same behaviour, bigger value and different art.
--- @class Haypile50 : Haypile
--- @overload fun(...): Haypile50
Haypile50 = {}
class("Haypile50").extends(Haypile)

function Haypile50:init(x, y, entity)
    Haypile50.super.init(self, x, y, entity, "Haypile50")
end

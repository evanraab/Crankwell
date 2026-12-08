--- @class Key: Collectible
--- @overload fun(...): Key
Key = {}
class('Key').extends(Collectible)

function Key:init(x, y, entity)
    self.keyId = entity.fields.keyId
    Key.super.init(self, x, y, entity, "images/items/Keys/" .. self.keyId)
end

function Key:onPickUp(player)
    player.inventory:add("key_" .. self.keyId)
end
local gfx <const> = playdate.graphics

---@class KeyDoor : Door
--- @overload fun(...): KeyDoor
KeyDoor = {}
class('KeyDoor').extends(Door)

local keyDoorImage <const> = gfx.image.new("images/doors/key-door")
assert(keyDoorImage, "missing images/doors/key-door.png")

function KeyDoor:init(x, y, entity)
    self.keyId = entity.fields.Keys
    -- loaded directly: key-door.png isn't named as an image table, so LDtk's tileset can't be used in-game
    KeyDoor.super.init(self, x, y, entity, keyDoorImage)
end

function KeyDoor:tryUnlock(player)
    if player.inventory:consume("key_" .. self.keyId) then
        self:open()
        return true
    end
    return false
end
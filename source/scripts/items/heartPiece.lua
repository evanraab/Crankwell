--- A piece of a heart container. Collecting HEART_PIECES_PER_CONTAINER of them raises the
--- player's max health by one heart (see Player:addHeartPiece).
---
--- Get one from a chest: set the LDtk chest's `item` field to "HeartPiece" (see
--- Drops.ITEMS). A shop can hand one out the same way with
--- Drops.spawn(Drops.newRecord("HeartPiece"), 0, 0):pickUp(player).

--- @class HeartPiece : Collectible
--- @overload fun(...): HeartPiece
HeartPiece = {}
class("HeartPiece").extends(Collectible)

local BOTTOM_PADDING <const> = 4 -- same 20x20 art as the heart: drawing ends at row 15

function HeartPiece:init(x, y, entity)
    HeartPiece.super.init(self, x, y, entity, "images/items/hearts/heart-piece")
    if entity.fields.pickedUp then
        return
    end
    self:moveBy(0, BOTTOM_PADDING)
end

-- Called by Collectible:pickUp, which then marks it collected and removes it
function HeartPiece:onPickUp(player)
    local gotContainer = player:addHeartPiece()
    DialogueBox.show("gotHeartPiece")
    if gotContainer then
        DialogueBox.show("gotHeartContainer")
    end
end

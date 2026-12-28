local gfx <const> = playdate.graphics


--- @class Switch: playdate.graphics.sprite
--- @overload fun(...): Switch
Switch = {}
class('Switch').extends(gfx.sprite)

local switchImage <const> = gfx.image.new("images/switches/door-switch")
    assert(switchImage, "switch entity has no tile image")

-- image is optional: subclasses (e.g. SlamSwitch) pass their own art, otherwise the default switch art is used
function Switch:init(x, y, entity, image)
    self.fields = entity.fields
    self.switchId = entity.fields.switchId
    if self.fields.activated then
        return
    end

    self:setImage(image or switchImage)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:add()

    self:setCollideRect(0, 0, self:getSize())
end

function Switch:onJumpedOn(player)
    self:activate()
    return true
end

-- Tells every door etc. listening to `switchId` that it was activated. Switches use this,
-- and so can anything else (a dialogue choice with switchId = "...").
function Switch.fire(switchId, except)
    if switchId == nil then return end
    for _, s in ipairs(gfx.sprite.getAllSprites()) do
        if s ~= except and s.listensTo and s:listensTo(switchId) then
            s:onSwitchActivated()
        end
    end
end

-- Same, but only for doors in the room the player is in (not the neighbouring rooms that are
-- kept loaded). Lets one shared id, e.g. "EventSwitch", be used by a door in every room.
function Switch.fireInCurrentRoom(switchId)
    local scene = Events.scene
    local sprites = scene and scene.loadedLevels[scene.level_name]
    if switchId == nil or not sprites then return end
    for _, s in ipairs(sprites) do
        if s.listensTo and s:listensTo(switchId) then
            s:onSwitchActivated()
        end
    end
end

function Switch:activate()
    self.fields.activated = true
    Switch.fire(self.switchId, self)
    self:remove()
end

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

function Switch:activate()
    self.fields.activated = true
    if self.switchId ~= nil then
        for _, s in ipairs(gfx.sprite.getAllSprites()) do
            if s ~= self and s.listensTo and s:listensTo(self.switchId) then
                s:onSwitchActivated()
            end
        end
    end
    self:remove()
end

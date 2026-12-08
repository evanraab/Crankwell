local pd <const> = playdate
local gfx <const> = pd.graphics

-- landing juice: the art dips this many pixels, then eases back over PRESS_FRAMES
local PRESS_DEPTH <const> = 3
local PRESS_FRAMES <const> = 8

--- @class SlamSwitch : Switch
--- @overload fun(...): SlamSwitch
SlamSwitch = {}
class("SlamSwitch").extends(Switch)

local switchImage <const> = gfx.image.new("images/switches/slam-switch")
assert(switchImage, "switch entity has no tile image")


function SlamSwitch:init(x, y, entity)
    SlamSwitch.super.init(self, x, y, entity, switchImage)
    self.restY = y
    self.pressTimer = 0
end

-- checks if player is slamming in order to activate the switch
function SlamSwitch:onJumpedOn(player)
    if player.slam:isPowerSlamming() then
        self:activate()
    else
        self:press()
    end
    return false -- prevents bounce
end

function SlamSwitch:press()
    self.pressTimer = PRESS_FRAMES
    self:setPressOffset(PRESS_DEPTH)
end

-- Moves only the art: the collide rect is shifted back up by the same amount so the
-- hitbox stays put and the player standing on it isn't affected.
function SlamSwitch:setPressOffset(offset)
    local w, h = self:getSize()
    local x = self:getPosition()
    self:moveTo(x, self.restY + offset)
    self:setCollideRect(0, -offset, w, h)
end

function SlamSwitch:update()
    if self.pressTimer > 0 then
        self.pressTimer -= 1
        self:setPressOffset(math.ceil(PRESS_DEPTH * self.pressTimer / PRESS_FRAMES))
    end
end

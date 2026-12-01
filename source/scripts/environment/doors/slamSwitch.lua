local pd <const> = playdate
local gfx <const> = pd.graphics

--- @class SlamSwitch : playdate.graphics.sprite
--- @overload fun(...): SlamSwitch
SlamSwitch = {}
class("SlamSwitch").extends(Switch)

-- checks if player is slamming in order to activate the switch
function SlamSwitch:onJumpedOn(player)
    if player.slam:isPowerSlamming() then
        self:activate()
    end
    return false -- prevents bounce
end
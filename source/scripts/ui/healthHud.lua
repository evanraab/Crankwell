local gfx <const> = playdate.graphics

local MARGIN <const> = 4  -- px from the left and top screen edges
local SPACING <const> = 2 -- px between hearts
local EMPTY_ALPHA <const> = 0.3 -- lost hearts are drawn dithered at this opacity

local heartImage <const> = gfx.image.new("images/hearts/player-heart")
assert(heartImage, "missing images/hearts/player-heart.png")
local HEART_W <const>, HEART_H <const> = heartImage:getSize()

-- Row of hearts in the top-left corner. Full hearts are solid, lost ones faded.
HealthHud = {}

-- Call in screen space (draw offset 0, 0)
function HealthHud.draw(health)
    if not health then return end
    local x, y = MARGIN, MARGIN
    for i = 1, health.max do
        if i <= health.current then
            heartImage:draw(x, y)
        else
            heartImage:drawFaded(x, y, EMPTY_ALPHA, gfx.image.kDitherTypeBayer4x4)
        end
        x += HEART_W + SPACING
    end
end

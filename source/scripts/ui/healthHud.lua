local gfx <const> = playdate.graphics

local MARGIN <const> = 4  -- px from the left and top screen edges
local SPACING <const> = 2 -- px between hearts

local heartImage <const> = gfx.image.new("images/items/hearts/player-heart")
assert(heartImage, "missing images/items/hearts/player-heart.png")
local HEART_W <const>, HEART_H <const> = heartImage:getSize()

-- Row of hearts in the top-left corner. Lost hearts aren't drawn.
HealthHud = {}

-- Call in screen space (draw offset 0, 0)
function HealthHud.draw(health)
    if not health then return end
    local x, y = MARGIN, MARGIN
    for _ = 1, health.current do
        heartImage:draw(x, y)
        x += HEART_W + SPACING
    end
end

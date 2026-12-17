local gfx <const> = playdate.graphics

local MARGIN <const> = 4  -- px from the left and top screen edges
local SPACING <const> = 2 -- visible px between hearts

local heartImage <const> = gfx.image.new("images/items/hearts/player-heart")
assert(heartImage, "missing images/items/hearts/player-heart.png")
local HEART_W <const>, HEART_H <const> = heartImage:getSize()
-- player-heart.png is 20px wide but the heart itself spans columns 2-17: 2px of transparent
-- padding on each side, which would otherwise add 4px to every gap
local SIDE_PADDING <const> = 2
local STEP <const> = HEART_W - 2 * SIDE_PADDING + SPACING

-- Row of hearts in the top-left corner. Lost hearts aren't drawn.
HealthHud = {}

-- Call in screen space (draw offset 0, 0)
function HealthHud.draw(health)
    if not health then return end
    local x, y = MARGIN, MARGIN
    for _ = 1, health.current do
        heartImage:draw(x, y)
        x += STEP
    end
end

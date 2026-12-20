local gfx <const> = playdate.graphics

local LIFETIME_FRAMES <const> = 40
local RISE_PIXELS <const> = 16      -- how far it drifts up over its life
local START_ABOVE <const> = 22      -- px above the player's centre where it appears
local MERGE_WINDOW <const> = 20     -- a new amount within this many frames adds to the same popup

-- Text with a 1px black outline so it reads on both the black background and white tiles
local function makeImage(text)
    local w, h = gfx.getTextSize(text)
    local image = gfx.image.new(w + 2, h + 2)
    gfx.pushContext(image)
    gfx.setImageDrawMode(gfx.kDrawModeFillBlack)
    for dx = 0, 2 do
        for dy = 0, 2 do
            if dx ~= 1 or dy ~= 1 then gfx.drawText(text, dx, dy) end
        end
    end
    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.drawText(text, 1, 1)
    gfx.popContext()
    return image
end

--- A short "+x" that rises above a target sprite (the player) and disappears.
--- Amounts added in quick succession stack into one popup instead of overlapping.
--- @class FloatingAmount : playdate.graphics.sprite
--- @overload fun(...): FloatingAmount
FloatingAmount = {}
class("FloatingAmount").extends(gfx.sprite)

local current = nil -- the newest popup, so quick pickups can add to it

function FloatingAmount.show(target, amount)
    if current and current.target == target and current.age <= MERGE_WINDOW then
        current:setAmount(current.amount + amount)
        current.age = 0
        return current
    end
    current = FloatingAmount(target, amount)
    return current
end

function FloatingAmount:init(target, amount)
    FloatingAmount.super.init(self)
    self.target = target
    self.age = 0
    self:setAmount(amount)
    self:setZIndex(Z_INDEXES.Player + 1)
    self:follow()
    self:add()
end

function FloatingAmount:setAmount(amount)
    self.amount = amount
    self:setImage(makeImage("+" .. amount))
end

function FloatingAmount:follow()
    local rise = RISE_PIXELS * (self.age / LIFETIME_FRAMES)
    self:moveTo(math.floor(self.target.x + 0.5), math.floor(self.target.y - START_ABOVE - rise + 0.5))
end

function FloatingAmount:update()
    self.age += 1
    if self.age >= LIFETIME_FRAMES then
        if current == self then current = nil end
        self:remove()
        return
    end
    self:follow()
end

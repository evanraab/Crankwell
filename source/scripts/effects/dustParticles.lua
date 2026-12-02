local gfx <const> = playdate.graphics

-- Subtle dust puffs kicked up at the player's feet on jump and landing.
-- Deliberately small and short-lived: a few single-pixel specks that drift
-- sideways along the ground, rise a touch, and fade out.

--- @class DustStyle
--- @field count integer        specks per puff
--- @field minSpeed number      horizontal speed range, px/frame
--- @field maxSpeed number
--- @field rise number          max upward speed, px/frame
--- @field drag number          per-frame velocity multiplier
--- @field minLife integer      lifetime range, frames
--- @field maxLife integer

DustParticles = {}

--- @type DustStyle
DustParticles.JUMP = {
    count = 3,
    minSpeed = 0.4,
    maxSpeed = 1.0,
    rise = 0.4,
    drag = 0.85,
    minLife = 6,
    maxLife = 10,
}

--- @type DustStyle
DustParticles.LAND = {
    count = 4,
    minSpeed = 0.6,
    maxSpeed = 1.4,
    rise = 0.3,
    drag = 0.85,
    minLife = 7,
    maxLife = 11,
}

-- specks: a white 2x2 dot that shrinks to a single pixel before vanishing
local speckSolid = gfx.image.new(2, 2, gfx.kColorClear)
gfx.pushContext(speckSolid)
gfx.setColor(gfx.kColorWhite)
gfx.fillRect(0, 0, 2, 2)
gfx.popContext()

local speckSmall = gfx.image.new(1, 1, gfx.kColorWhite)

--- @class DustParticle : playdate.graphics.sprite
--- @overload fun(...): DustParticle
DustParticle = {}
class('DustParticle').extends(gfx.sprite)

--- @param dir integer -1 or 1: which way along the ground this speck drifts
--- @param style DustStyle
function DustParticle:init(x, y, dir, style)
    local big = math.random() < 0.35
    DustParticle.super.init(self, big and speckSolid or speckSmall)

    local speed = style.minSpeed + math.random() * (style.maxSpeed - style.minSpeed)
    self.vx = dir * speed
    self.vy = -math.random() * style.rise
    self.drag = style.drag
    self.px = x
    self.py = y
    self.life = math.random(style.minLife, style.maxLife)
    self.big = big

    self:setZIndex(Z_INDEXES.Player - 1)
    self:moveTo(x, y)
    self:add()
end

function DustParticle:update()
    self.life -= 1
    if self.life <= 0 then
        self:remove()
        return
    end

    self.vx *= self.drag
    self.vy *= self.drag
    self.px += self.vx
    self.py += self.vy
    self:moveTo(self.px, self.py)

    -- shrink, then flicker out
    if self.big and self.life <= 4 then
        self.big = false
        self:setImage(speckSmall)
    end
    if self.life <= 2 then
        self:setVisible(self.life % 2 == 0)
    end
end

--- Spawns a small dust puff at (x, y), the player's feet in world space.
--- @param style? DustStyle defaults to DustParticles.LAND
function DustParticles.puff(x, y, style)
    style = style or DustParticles.LAND
    for i = 1, style.count do
        local dir = (i % 2 == 0) and 1 or -1
        local ox = dir * math.random(1, 4)
        DustParticle(x + ox, y - math.random(0, 1), dir, style)
    end
end

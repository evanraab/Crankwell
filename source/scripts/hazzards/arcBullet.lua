-- A Bullet that falls under gravity, so it travels in an arc (a lobbed shot).
-- Movement and collision are inherited from Bullet; this only bends velocityY each frame.

local DEFAULT_GRAVITY <const> = 0.2 -- pixels per frame, added to velocityY every frame

---@class ArcBullet : Bullet
---@overload fun(...): ArcBullet
ArcBullet = {}
class("ArcBullet").extends(Bullet)

function ArcBullet:init()
    ArcBullet.super.init(self)
    self.gravity = DEFAULT_GRAVITY
end

-- Upward launch speed needed for the shot to peak `height` pixels above where it was fired
-- (from v^2 = 2 * g * h). Lets level design think in pixels instead of velocities.
function ArcBullet.launchSpeedForHeight(height, gravity)
    return math.sqrt(2 * (gravity or DEFAULT_GRAVITY) * height)
end

function ArcBullet:update()
    self.velocityY += self.gravity
    ArcBullet.super.update(self)
end

local gfx <const> = playdate.graphics

local SIZE <const> = 20             -- matches the LDtk entity box (pivot 0,0)
local ORB_RADIUS <const> = 6
local HITBOX_INSET <const> = 2      -- a touch more forgiving than the drawing
local BOB_PIXELS <const> = 2
local BOB_PERIOD_FRAMES <const> = 60

local DEFAULT_EXTRA_LIFT <const> = 32     -- one more full flutter lift's worth
local DEFAULT_RESPAWN_FRAMES <const> = 120

local function makeImage()
    local image = gfx.image.new(SIZE, SIZE)
    gfx.pushContext(image)
    local c = SIZE / 2
    gfx.setColor(gfx.kColorWhite)
    gfx.fillCircleAtPoint(c, c, ORB_RADIUS + 1)
    gfx.setColor(gfx.kColorBlack)
    gfx.setLineWidth(2)
    gfx.drawCircleAtPoint(c, c, ORB_RADIUS)
    gfx.setLineWidth(1)
    -- small wing-ish highlights either side, so it reads as a flutter thing
    gfx.drawLine(c - ORB_RADIUS - 3, c - 2, c - ORB_RADIUS - 1, c)
    gfx.drawLine(c + ORB_RADIUS + 3, c - 2, c + ORB_RADIUS + 1, c)
    gfx.fillCircleAtPoint(c - 2, c - 2, 1)
    gfx.popContext()
    return image
end
local orbImage <const> = makeImage()

--- A floating orb placed in the air. Touching it while fluttering adds extra lift to that
--- flutter; touching it after a flutter (still airborne) lets the next flutter start right
--- away instead of waiting out the cooldown. It disappears when used and comes back after
--- a delay, or when the player lands if the delay is 0. Touching it at any other time
--- (grounded, normal jump before any flutter) does nothing and leaves it in place.
--- Handled by PlayerCollision:moveAndCollide.
---
--- LDtk fields (optional):
---   extraLift      Int  pixels of rise added to a flutter in progress (default 32)
---   respawnFrames  Int  frames before it comes back after being used (default 120, 0 = on landing)
--- @class FlutterOrb : playdate.graphics.sprite
--- @overload fun(...): FlutterOrb
FlutterOrb = {}
class('FlutterOrb').extends(gfx.sprite)

function FlutterOrb:init(x, y, entity)
    FlutterOrb.super.init(self)
    local fields = (entity and entity.fields) or {}
    self.extraLift = fields.extraLift or DEFAULT_EXTRA_LIFT
    self.respawnFrames = fields.respawnFrames or DEFAULT_RESPAWN_FRAMES

    self.baseY = y
    self.bobTimer = 0
    self.used = false
    self.respawnTimer = 0
    self.player = nil

    self:setImage(orbImage)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setZIndex(Z_INDEXES.Pickup)
    self:setTag(TAGS.Interactable) -- overlap: the player passes through it
    self:setCollideRect(HITBOX_INSET, HITBOX_INSET, SIZE - 2 * HITBOX_INSET, SIZE - 2 * HITBOX_INSET)
    self:add()
end

-- Called by PlayerCollision when the player overlaps the orb.
function FlutterOrb:touch(player)
    if self.used then return end
    if not player.flutter:extendFlutter(self.extraLift) then return end

    self.used = true
    self.player = player
    self.respawnTimer = self.respawnFrames
    self:setVisible(false)
    self:setCollisionsEnabled(false)
end

function FlutterOrb:respawn()
    self.used = false
    self:setVisible(true)
    self:setCollisionsEnabled(true)
end

function FlutterOrb:update()
    if self.used then
        if self.respawnFrames > 0 then
            self.respawnTimer -= 1
            if self.respawnTimer <= 0 then self:respawn() end
        elseif self.player and self.player.grounded then
            self:respawn()
        end
        return
    end

    self.bobTimer = (self.bobTimer + 1) % BOB_PERIOD_FRAMES
    local offset = math.floor(math.sin(self.bobTimer / BOB_PERIOD_FRAMES * 2 * math.pi) * BOB_PIXELS + 0.5)
    if self.y ~= self.baseY + offset then
        self:moveTo(self.x, self.baseY + offset)
    end
end

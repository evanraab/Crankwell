local gfx <const> = playdate.graphics

local TILE_SIZE <const> = 20

-- Upward launch speeds (RISE_GRAVITY is 0.5, so apex ≈ v²; a full jump is -7.9 ≈ 62px)
-- A plain landing hops back up at a fraction of the fall speed, so repeated hops die down
-- and the player comes to rest on the tile. Landing from a full jump hops about one tile.
local HOP_RESTITUTION <const> = 0.45     -- hop speed = fall speed * this
local HOP_MAX_VELOCITY <const> = -6      -- cap on the plain hop
local HOP_MIN_FALL_SPEED <const> = 4     -- slower landings than this just land, no hop
local HELD_JUMP_VELOCITY <const> = -9.5  -- landing while holding jump: a boosted jump (~4.5 tiles)
local SLAM_VELOCITY <const> = -11        -- slamming onto it: a big launch (~6 tiles)

local SLAM_SHAKE_MAGNITUDE <const> = 3
local SLAM_SHAKE_FRAMES <const> = 8

local SQUASH_FRAMES <const> = 6          -- frames the compressed sprite shows after a bounce

-- Draws the tile: a base block, a zig-zag coil and a top plate. `squash` lowers the plate.
local function drawSpring(squash)
    local img = gfx.image.new(TILE_SIZE, TILE_SIZE, gfx.kColorClear)
    gfx.pushContext(img)
    local plateY = squash and 9 or 2
    local baseY = 14

    -- base
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, baseY, TILE_SIZE, TILE_SIZE - baseY)
    gfx.setColor(gfx.kColorWhite)
    gfx.drawLine(2, baseY + 2, TILE_SIZE - 3, baseY + 2)

    -- coil between the plate and the base
    gfx.setColor(gfx.kColorBlack)
    gfx.setLineWidth(2)
    local top, bottom = plateY + 3, baseY
    local turns = 3
    local step = (bottom - top) / (turns * 2)
    local prevX, prevY = 6, top
    for i = 1, turns * 2 do
        local x = (i % 2 == 1) and 14 or 6
        local y = top + step * i
        gfx.drawLine(prevX, prevY, x, y)
        prevX, prevY = x, y
    end
    gfx.setLineWidth(1)

    -- top plate
    gfx.fillRoundRect(0, plateY, TILE_SIZE, 4, 1)
    gfx.popContext()
    return img
end

local readyImage <const> = drawSpring(false)
local squashedImage <const> = drawSpring(true)

--- A solid 20x20 spring object. Landing on it gives a small springy hop that dies down (a big
--- jump if jump is held); slamming onto it launches the player high. The bounce is applied by
--- PlayerCollision, which calls onLanded() when the player lands on top.
---
--- LDtk fields (all optional, positive numbers; bigger = higher):
---   hopMaxVelocity Float cap on the launch speed of a plain landing's hop
---   jumpVelocity  Float  launch speed when landing with jump held
---   slamVelocity  Float  launch speed when slamming onto it
--- @class SpringObject : playdate.graphics.sprite
--- @overload fun(...): SpringObject
SpringObject = {}
class('SpringObject').extends(gfx.sprite)

local function fieldVelocity(value, default)
    return value and -math.abs(value) or default
end

function SpringObject:init(x, y, entity)
    SpringObject.super.init(self)
    local fields = (entity and entity.fields) or {}

    local function profile(velocity)
        return {
            velocity = velocity,
            -- stay airborne so the landing/jump-cut logic doesn't eat the bounce
            onBounce = function(player) player.touchingGround = false end,
        }
    end
    self.hopMaxVelocity = fieldVelocity(fields.hopMaxVelocity, HOP_MAX_VELOCITY)
    self.jumpProfile = profile(fieldVelocity(fields.jumpVelocity, HELD_JUMP_VELOCITY))
    self.slamProfile = profile(fieldVelocity(fields.slamVelocity, SLAM_VELOCITY))

    self.squashTimer = 0
    self:setImage(readyImage)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setCollideRect(0, 0, TILE_SIZE, TILE_SIZE)
    self:setZIndex(Z_INDEXES.Platform)
    self:add()
end

-- Called by PlayerCollision when the player lands on top, with their downward speed. Returns
-- the bounce profile to apply, or nil for a landing too soft to bounce.
function SpringObject:onLanded(player, slammed, fallSpeed)
    local held = playdate.buttonIsPressed(playdate.kButtonUp)
    if not slammed and not held and fallSpeed < HOP_MIN_FALL_SPEED then
        return nil
    end

    self.squashTimer = SQUASH_FRAMES
    self:setImage(squashedImage)

    if slammed then
        if player.gameManager then
            player.gameManager.camera:shake(SLAM_SHAKE_MAGNITUDE, SLAM_SHAKE_FRAMES)
        end
        return self.slamProfile
    end
    if held then
        return self.jumpProfile
    end
    return {
        velocity = math.max(-fallSpeed * HOP_RESTITUTION, self.hopMaxVelocity),
        onBounce = function(p) p.touchingGround = false end,
    }
end

function SpringObject:update()
    if self.squashTimer > 0 then
        self.squashTimer -= 1
        if self.squashTimer == 0 then
            self:setImage(readyImage)
        end
    end
end

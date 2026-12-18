local gfx <const> = playdate.graphics

local TILE_SIZE <const> = 20

-- Upward launch speeds (RISE_GRAVITY is 0.5, so apex ≈ v²; a full jump is -7.9 ≈ 62px).
-- Slamming is the only way to get real height; any other landing gives the same small hop
-- whatever the fall height.
local HOP_VELOCITY <const> = -4          -- plain landing: a small hop (~18px)
local SLAM_VELOCITY <const> = -11        -- slamming onto it: a big launch (~6 tiles)
local HOP_MIN_FALL_SPEED <const> = 4     -- slower landings (walking on, tiny drops) don't hop
-- Landing again this soon after a hop is the hop coming back down: settle instead of hopping
-- forever, so the player can stand on it and jump off normally.
local SETTLE_FRAMES <const> = 30

local SLAM_SHAKE_MAGNITUDE <const> = 3
local SLAM_SHAKE_FRAMES <const> = 8

local SQUASH_FRAMES <const> = 6          -- frames the compressed sprite shows after a bounce
-- frames it stays squashed after the player was last seen standing on it; covers the player
-- updating before or after this sprite in a frame, so it doesn't flicker
local STOOD_ON_FRAMES <const> = 2
-- how far the cap's top drops in the squashed frame; the collide rect drops with it while
-- stood on, so the player stands on the art instead of floating above it
local SQUASH_DEPTH <const> = 6

-- Frame 1: at rest, frame 2: squashed (shown briefly after a bounce and while stood on)
local frames <const> = gfx.imagetable.new("images/bounce-mushroom/bounce-mushroom")
local readyImage <const> = frames:getImage(1)
local squashedImage <const> = frames:getImage(2)

--- A solid 20x20 spring object. Slamming onto it launches the player high; any other landing
--- gives one small hop, the same from any height, then the player settles on top. The bounce is applied by
--- PlayerCollision, which calls onLanded() when the player lands on top.
---
--- LDtk fields (all optional, positive numbers; bigger = higher):
---   hopVelocity   Float  launch speed of the small hop from a plain landing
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
    self.hopProfile = profile(fieldVelocity(fields.hopVelocity, HOP_VELOCITY))
    self.slamProfile = profile(fieldVelocity(fields.slamVelocity, SLAM_VELOCITY))

    self.squashTimer = 0
    self.settleTimer = 0
    self.stoodOnTimer = 0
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
    if not slammed and (fallSpeed < HOP_MIN_FALL_SPEED or self.settleTimer > 0) then
        self.settleTimer = 0
        return nil
    end

    self.squashTimer = SQUASH_FRAMES
    self:refreshImage()

    if slammed then
        self.settleTimer = 0
        if player.gameManager then
            player.gameManager.camera:shake(SLAM_SHAKE_MAGNITUDE, SLAM_SHAKE_FRAMES)
        end
        return self.slamProfile
    end
    self.settleTimer = SETTLE_FRAMES
    return self.hopProfile
end

-- Called by PlayerCollision every frame the player is standing on top without bouncing.
function SpringObject:onStoodOn(player)
    local wasPressed = self.stoodOnTimer > 0
    self.stoodOnTimer = STOOD_ON_FRAMES
    self:refreshImage()
    if not wasPressed then
        self:setCollideRect(0, SQUASH_DEPTH, TILE_SIZE, TILE_SIZE - SQUASH_DEPTH)
        -- sink with the cap; stops early if something else (a floor tile next to it) holds them up
        player:moveWithCollisions(player.x, player.y + SQUASH_DEPTH)
    end
end

function SpringObject:refreshImage()
    local squashed = self.squashTimer > 0 or self.stoodOnTimer > 0
    self:setImage(squashed and squashedImage or readyImage)
end

function SpringObject:update()
    if self.settleTimer > 0 then
        self.settleTimer -= 1
    end
    if self.squashTimer > 0 then self.squashTimer -= 1 end
    if self.stoodOnTimer > 0 then
        self.stoodOnTimer -= 1
        if self.stoodOnTimer == 0 then
            self:setCollideRect(0, 0, TILE_SIZE, TILE_SIZE)
        end
    end
    self:refreshImage()
end

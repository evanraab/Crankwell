local gfx <const> = playdate.graphics

local BOUNCE_VELOCITY <const> = -6
local STOMP_GRACE_FRAMES <const> = 6
local LANDING_GRACE_PIXELS <const> = 6

-- player.y to the bottom edge of the collide rect (32x32 sprite, centred, rect 6,11,19,20)
local FEET_OFFSET <const> = 15
-- how far above the feet a wall's top can be and still be walked onto from a slope
-- (half the hitbox width, plus this frame's horizontal movement: see isSlopeStep)
local SLOPE_STEP <const> = 11
-- how close (px) a solid's top must be to the feet for a side hit to count as a floor seam
local SEAM_TOLERANCE <const> = 1
-- how close (px) a grounded player's feet must be to a ladder's top to be held up by it
local LADDER_TOP_TOLERANCE <const> = 1

-- default bounce values
local DEFAULT_BOUNCE <const> = {
    velocity = BOUNCE_VELOCITY,
    graceFrames = STOMP_GRACE_FRAMES,
}
--- @class PlayerCollision
--- @overload fun(...): PlayerCollision
PlayerCollision = {}
class('PlayerCollision').extends()

function PlayerCollision:init(player)
    self.player = player
    self.stompGrace = 0
    self.onSlope = false
    self.feetBeforeMove = 0
    self.xBeforeMove = 0
end

function PlayerCollision:getResponse(other)
    local tag = other:getTag()
    if tag == TAGS.Hazzard or tag == TAGS.Enemy 
    or tag == TAGS.Pickup or tag == TAGS.Checkpoint
    or tag == TAGS.Interactable then
        return gfx.sprite.kCollisionTypeOverlap
    end

    -- Breakable blocks are solid until the player slams into them, at which point
    -- the player should pass through (the block removes itself in moveAndCollide).
    if tag == TAGS.Breakable and self.player.slam:isPowerSlamming() then
        return gfx.sprite.kCollisionTypeOverlap
    end

    -- Roll gates are solid unless the player is curled up in the ball
    -- (rolling needs the roll ability, so that doesn't need checking here).
    if tag == TAGS.RollGate and self.player.roll:isRolling() then
        return gfx.sprite.kCollisionTypeOverlap
    end

    -- Tunnels let a rolling ball in (or out of the one it just came out of); otherwise
    -- they're solid. An exit-only tunnel can't be rolled into, and none can just after
    -- coming out of one (player.tunnelCooldown).
    local player = self.player
    if tag == TAGS.Tunnel and player.roll:isRolling()
    and ((other:canEnter() and player.tunnelCooldown == 0) or player.tunnelExit == other) then
        return gfx.sprite.kCollisionTypeOverlap
    end

    if self:isSlopeStep(other) then
        return gfx.sprite.kCollisionTypeOverlap
    end

    -- jump-through platforms: solid only from above, and never while on a ladder, so a
    -- ladder can run up through one
    if tag == TAGS.JumpThrough
    and (self.player.climbing or JumpThroughPlatform.passesThrough(self.player, other)) then
        return gfx.sprite.kCollisionTypeOverlap
    end

    return gfx.sprite.kCollisionTypeSlide
end

-- Walking up a slope, the hitbox's uphill side reaches the block at the top of the slope
-- while the feet are still lower than that block's top. Let the player pass into a wall
-- whose top is just above their feet; snapToSlopes then lifts them onto it. Anything
-- taller still blocks, because the part above the step is its own wall rect.
function PlayerCollision:isSlopeStep(other)
    if not (self.onSlope and other.isWall) then return false end
    local _, spriteY = other:getBounds()
    local _, rectY = other:getCollideBounds()
    local top = spriteY + rectY
    -- the hitbox's side also moves this far ahead of the feet during the move
    local step = SLOPE_STEP + math.abs(self.player.xVelocity)
    return top < self.feetBeforeMove and top >= self.feetBeforeMove - step
end

-- Walking along a floor made of separate sprites (e.g. level walls then breakable blocks),
-- the player can reach a seam with their side exactly touching the next sprite's edge. The
-- step down from gravity then hits that sprite's top corner, and moveWithCollisions may
-- resolve it as a side hit, stopping the player every frame. A side hit on a solid whose
-- top is level with the grounded player's feet is such a seam, not a wall.
function PlayerCollision:isSeamSnag(collision, wasGrounded)
    if not wasGrounded or collision.type ~= gfx.sprite.kCollisionTypeSlide then return false end
    if collision.normal.x == 0 or self.player.yVelocity < 0 then return false end
    local _, spriteY = collision.other:getBounds()
    local _, rectY = collision.other:getCollideBounds()
    local top = spriteY + rectY
    return math.abs(top - self.feetBeforeMove) <= SEAM_TOLERANCE
end

-- Returns the collisions without seam snags, their count, and whether any were dropped.
function PlayerCollision:dropSeamSnags(collisions, length, wasGrounded)
    local kept, keptLength, snagged = {}, 0, false
    for i = 1, length do
        if self:isSeamSnag(collisions[i], wasGrounded) then
            snagged = true
        else
            keptLength += 1
            kept[keptLength] = collisions[i]
        end
    end
    return kept, keptLength, snagged
end

-- Would standing with the feet at feetY push the player's head into a level wall? Only the
-- row at the top of the hitbox is checked: the stair-step walls under a slope never reach it.
function PlayerCollision:headBlockedAt(feetY)
    local player = self.player
    local left, top = player:getBounds()
    local rx, ry, rw = player:getCollideBounds()
    local headY = top + ry + (feetY - FEET_OFFSET - player.y)
    -- inset sideways so a wall beside the player doesn't count
    for _, other in ipairs(gfx.sprite.querySpritesInRect(left + rx + 1, headY, rw - 2, 1)) do
        if other.isWall then
            local _, wallY = other:getBounds()
            local _, wallRectY, _, wallRectH = other:getCollideBounds()
            -- a ceiling that only touches the head doesn't count
            if wallY + wallRectY + wallRectH > headY + 0.01 then return true end
        end
    end
    return false
end

-- Slope tiles have no wall sprite, so after moving, put the player's feet on the
-- diagonal: lift them when they've sunk into a slope (walking uphill or landing) and
-- pull them down when they were grounded and the slope drops away (walking downhill),
-- so they don't hop down it. Solid cells count only right after being on a slope, to
-- finish a step onto the block at the top or the flat ground at the bottom.
function PlayerCollision:snapToSlopes(wasGrounded)
    local player = self.player
    local wasOnSlope = self.onSlope
    self.onSlope = false

    -- rising (jumping, bouncing): leave the slope alone
    if player.yVelocity < 0 then return end

    local feet = player.y + FEET_OFFSET
    local surface, kind = Slopes.surfaceBelow(player.x, feet)
    if not surface then return end

    local onSlopeCell = Slopes.isSlope(kind)
    if not (onSlopeCell or wasOnSlope) then return end

    local gap = surface - feet -- > 0: ground is below the feet, < 0: feet are inside it
    local speedX = math.abs(player.xVelocity)
    if gap < 0 then
        -- deeper than this means we came in from the side, not from above or along it
        if -gap > player.yVelocity + speedX + 2 then return end
        -- the slope runs up under a low ceiling: stop there instead of wedging into it
        if self:headBlockedAt(surface) then
            player:moveTo(self.xBeforeMove, self.feetBeforeMove - FEET_OFFSET)
            player.xVelocity = 0
            player.yVelocity = 0
            player.touchingWall = true
            player.touchingGround = wasGrounded
            self.onSlope = wasOnSlope
            return
        end
    elseif gap > 0 then
        if not wasGrounded or gap > speedX + 2 then return end
    end

    player:moveTo(player.x, surface - FEET_OFFSET)
    player.yVelocity = 0
    player.touchingGround = true
    player.doubleJumpAvailable = true
    self.onSlope = onSlopeCell
end

-- A ladder has no collider, so nothing holds the player up while they walk across its top:
-- gravity would sink them past the edge of the ledge beside it, which then blocks them like
-- a wall. While grounded and level with a ladder's top, keep them on it instead.
-- Returns true if the ladder is holding the player up for this move.
function PlayerCollision:standOnLadderTop()
    local player = self.player
    if player.climbing or not player.grounded or player.yVelocity < 0
        or player.slam.slamPhase then
        return false
    end
    local left = player:getBounds()
    local rectX, _, rectW = player:getCollideBounds()
    left += rectX
    local top = Ladder.topUnder(left, left + rectW, player.y + FEET_OFFSET, LADDER_TOP_TOLERANCE)
    if not top then return false end
    player:moveTo(player.x, top - FEET_OFFSET)
    player.yVelocity = 0
    return true
end

-- Moves the player by its velocity and applies the results of any collisions
function PlayerCollision:moveAndCollide()

    -- prevent player from dying from jumping on a boss
    if self.stompGrace > 0 then self.stompGrace -= 1 end

    local player = self.player
    local wasGrounded = player.grounded
    local onLadderTop = self:standOnLadderTop()
    self.feetBeforeMove = player.y + FEET_OFFSET
    self.xBeforeMove = player.x
    local goalX = player.x + player.xVelocity
    local _, _, collisions, length = player:moveWithCollisions(goalX, player.y + player.yVelocity)
    local snagged
    collisions, length, snagged = self:dropSeamSnags(collisions, length, wasGrounded)
    if snagged then
        -- redo the horizontal part of the move along the surface
        local _, _, more, moreLength = player:moveWithCollisions(goalX, player.y)
        more, moreLength = self:dropSeamSnags(more, moreLength, wasGrounded)
        for i = 1, moreLength do collisions[length + i] = more[i] end
        length += moreLength
    end

    player.touchingGround = false
    player.touchingCeiling = false
    player.touchingWall = false
    local hazardHit = nil -- the hazard to take damage from this frame, if any
    local killed = false  -- touched a hazard marked instantKill (spikes, fire)
    -- moveWithCollisions can report the same enemy twice in one landing (e.g. a
    -- corner hit yields both a vertical and a horizontal normal), so track which
    -- enemies were already hit this frame to guarantee one stomp/slam per landing.
    local hitEnemies = {}
    local bouncedOff = false -- launched by a bounce surface this frame (one per landing)

    for i = 1, length do
        local collision = collisions[i]
        local other = collision.other

        if collision.type == gfx.sprite.kCollisionTypeSlide then
            self:handleSurfaceCollision(collision)
            if collision.normal.y == -1 and other:getTag() == TAGS.Platform then
                other:addRider(player)
            end
        end

        if other:isa(Enemy) then
            if not hitEnemies[other] then
                hitEnemies[other] = true
                self:handleEnemyCollision(other, collision)
            end
        elseif other:isa(FlutterOrb) then
            other:touch(player)
        elseif other:isa(KeyDoor) then
            other:tryUnlock(player)
        elseif other:isa(PushBlock) and collision.normal.x ~= 0 and wasGrounded then
            -- normal points away from the block, so push the opposite way
            other:push(-collision.normal.x)
        elseif other:isa(Switch) and collision.normal.y == -1 and not wasGrounded then
            -- only on the landing frame, not every frame the player stands on it
            if other:onJumpedOn(player) then
                self:bouncePlayer()
            end
        elseif other:isa(BouncePlatform) and collision.normal.y == -1 then
            self:prepareSurfaceBounce()
            self:bouncePlayer(other:onBounced())
            bouncedOff = true
        elseif other:isa(SpringObject) and collision.normal.y == -1 and not wasGrounded and not bouncedOff then
            -- read the slam before prepareSurfaceBounce clears it
            local slammed = player.slam.slamPhase == "drop"
            local profile = other:onLanded(player, slammed, player.yVelocity)
            if profile then -- nil: landed too softly to bounce, so it's a normal landing
                self:prepareSurfaceBounce()
                self:bouncePlayer(profile)
                bouncedOff = true
            else
                other:onStoodOn(player)
            end
        elseif other:isa(SpringObject) and collision.normal.y == -1 then
            other:onStoodOn(player)
        elseif other:getTag() == TAGS.Hazzard then
            if other.instantKill then
                killed = true
            else
                hazardHit = hazardHit or other
            end
        elseif other:getTag() == TAGS.Pickup then
            other:pickUp(player)
        elseif other:getTag() == TAGS.Breakable then
            if self.player.slam:isPowerSlamming() then
                other:breakBlock() 
            end
        elseif other:getTag() == TAGS.RollGate then
            -- passing through is decided in getResponse; this just rustles the branches
            other:touchedBy(player, player.roll:isRolling())
        elseif other:getTag() == TAGS.Tunnel then
            if collision.type == gfx.sprite.kCollisionTypeOverlap then
                other:touchedBy(player)
            end
        end
    end

    -- a snag only happens while standing on the seam, so the player is still grounded
    if snagged or onLadderTop then
        player.touchingGround = true
        player.doubleJumpAvailable = true
    end

    -- a bounce surface's neighbouring floor tile mustn't make this count as a landing
    if bouncedOff then
        player.touchingGround = false
    end

    self:snapToSlopes(wasGrounded)
    player.grounded = player.touchingGround

    if killed then
        player:die()
    elseif hazardHit then
        player:takeDamage(1, hazardHit)
    end
end

function PlayerCollision:handleSurfaceCollision(collision)
    local player = self.player

    if collision.normal.y == -1 then
        player.touchingGround = true
        player.doubleJumpAvailable = true
    elseif collision.normal.y == 1 then
        player.touchingCeiling = true
    end

    if collision.normal.x ~= 0 then
        player.touchingWall = true
    end
end

-- Counts a clipped corner/side hit as a landing when the player is falling (or
-- slamming) and their feet are within a few pixels of the enemy's top.
function PlayerCollision:isLandingOnEnemy(enemy, collision)
    if collision.normal.y == 1 then return false end

    local player = self.player
    local falling = player.yVelocity > 0 or player.slam:isPowerSlamming()
    if not falling then return false end

    -- Overlap collisions report a vertical normal even when the player just walked into
    -- the enemy's side (gravity nudges them down every frame), so a stomp is only valid
    -- if the feet started this move at or above the enemy's top.
    -- getCollideBounds is relative to the sprite, so convert to world coordinates
    local _, enemyRy = enemy:getCollideBounds()
    local _, enemySpriteY = enemy:getBounds()
    local enemyTop = enemySpriteY + enemyRy

    return self.feetBeforeMove <= enemyTop + LANDING_GRACE_PIXELS
end

function PlayerCollision:handleEnemyCollision(enemy, collision)
    if self:isLandingOnEnemy(enemy, collision) then
        local slam = self.player.slam
        local bounce
        if slam:isPowerSlamming() then
            bounce = enemy:onSlammed()
            slam.slamPhase = nil
            slam.powered = false
        else
            bounce = enemy:onStomped()
        end
        if bounce then
            -- `true` means default bounce; a table means custom profile
            self:bouncePlayer(type(bounce) == "table" and bounce or nil)
        end
    elseif enemy.canHurtPlayer and self.stompGrace <= 0 then
        self.player:takeDamage(1, enemy)
    end
end

-- Before launching off a bounce surface (BouncePlatform, SpringObject).
function PlayerCollision:prepareSurfaceBounce()
    local player = self.player
    -- a slam bounces too: end it here so it doesn't keep driving the player down,
    -- and since we never count as grounded, onLanding's slam shake doesn't fire
    player.slam.slamPhase = nil
    player.slam.powered = false
    -- a flutter is interrupted too: updateFlutterState runs after this and would
    -- otherwise overwrite the bounce velocity. Reset it like a fresh jump so a new
    -- flutter can start at the bounce's apex.
    player.flutter:resetForJump()
    player.apexGlide:resetApexGlide()
    if player.currentState == "flutter" then
        -- go to "fall", not "jump", so the jump-cut (Up not held) doesn't eat the bounce
        player:changeState("fall")
    end
end

-- bounce upwards; `profile` is optional and falls back to the default
function PlayerCollision:bouncePlayer(profile)
    profile = profile or DEFAULT_BOUNCE

    local velocity = profile.velocity or DEFAULT_BOUNCE.velocity
    self.player.yVelocity = velocity
    -- horizontal movement if necessary
    self.player.xVelocity += (profile.xPush or 0)
    self.stompGrace = profile.graceFrames or DEFAULT_BOUNCE.graceFrames

    if profile.onBounce then
        profile.onBounce(self.player)
    end
end
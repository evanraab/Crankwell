local gfx <const> = playdate.graphics

--- @class PatrolEnemy : Enemy
--- @overload fun(...): PatrolEnemy
PatrolEnemy = {}
class("PatrolEnemy").extends(Enemy)

PatrolEnemy.PATROL_ENEMY_SHEET = "images/enemies/enemy-table-16-16"

PatrolEnemy.TURN_PAUSE_FRAMES = 20

-- Slopes are 45 degrees and xVelocity is only the horizontal part of the move, so slow it
-- down to keep the speed along the slope the same as on flat ground (same as the player)
local SLOPE_SPEED_MULT <const> = 0.71
-- extra px of slack when matching the feet to a slope's surface
local SLOPE_TOLERANCE <const> = 2

-- How far (px) a slope lifts the enemy so its uphill foot doesn't sink into it. Higher sinks
-- less but leaves more of a gap under the downhill foot. Keep it below half the hitbox width.
PatrolEnemy.SLOPE_LIFT = 8

PatrolEnemy.DEBUG = false
local debugProbes = {}

function PatrolEnemy:init(x, y, entity, sheetPath)
    PatrolEnemy.super.init(self, x, y, entity, sheetPath)
    -- the LDtk maxDistance field is in tiles; distanceTraveled is tracked in pixels
    if self.maxDistance then
        self.maxDistance *= Enemy.TILE_SIZE
    end

    -- optional pause
    self.turnPause = (entity.fields and entity.fields.turnPause) or PatrolEnemy.TURN_PAUSE_FRAMES

    self.onSlope = false
    self.feetBeforeMove = 0
end

function PatrolEnemy:update()
    self:updateTurnPause()
    self:checkLedge()

    local prevX, prevY = self:getPosition()
    PatrolEnemy.super.update(self)
    -- check if enemy is a ledge check to control direction since having both breaks the patrol
    if not self.isLedgeEnemy then
        self:patrol(prevX, prevY)
    end
end

-- World position of the feet (bottom centre of the collide rect), plus half the rect's width
function PatrolEnemy:getFeet()
    local x, y = self:getPosition()
    local cx, cy, cw, ch = self:getCollideRect():unpack()
    return x + cx + cw / 2, y + cy + ch, cw / 2
end

-- Slopes (see scripts/environment/slopes.lua) -------------------------------------------
-- Slope tiles have no wall sprite, only the stair-stepped blocks under them do. The enemy
-- stands SLOPE_LIFT above the diagonal, measured at the bottom centre of its hitbox, so the
-- uphill bottom corner is inside those blocks: isSlopeStep lets it through them and
-- snapToSlope sets the height. Same approach as PlayerCollision, plus the lift.

-- True for a level wall whose top is only just above the feet while walking on a slope.
-- Taller walls still block.
function PatrolEnemy:isSlopeStep(other)
    if not (self.onSlope and other.isWall) then return false end
    local _, spriteY = other:getBounds()
    local _, rectY = other:getCollideBounds()
    local top = spriteY + rectY
    local _, _, halfWidth = self:getFeet()
    local step = halfWidth + math.abs(self.xVelocity) + 1
    return top < self.feetBeforeMove and top >= self.feetBeforeMove - step
end

function PatrolEnemy:collisionResponse(other)
    if self:isSlopeStep(other) then
        return gfx.sprite.kCollisionTypeOverlap
    end
    return PatrolEnemy.super.collisionResponse(self, other)
end

function PatrolEnemy:moveAndCollide(prevX, prevY)
    if not self.affectedByGravity then
        return PatrolEnemy.super.moveAndCollide(self, prevX, prevY)
    end

    local wasGrounded, wasOnSlope = self.onGround, self.onSlope
    local _, feetY = self:getFeet()
    self.feetBeforeMove = feetY

    local fullSpeed = self.xVelocity
    if wasOnSlope then self.xVelocity = fullSpeed * SLOPE_SPEED_MULT end
    local hitWall = PatrolEnemy.super.moveAndCollide(self, prevX, prevY)
    self.xVelocity = fullSpeed

    local hitCeiling = self:snapToSlope(prevX, prevY, wasGrounded, wasOnSlope)
    return hitWall or hitCeiling
end

-- The height to stand at for feet at feetX, feetY: the highest ground under the centre and
-- SLOPE_LIFT px to either side. On a slope that is SLOPE_LIFT above the diagonal, and it
-- eases in and out at the slope's ends. Returns the y and whether it's a slope, or nil.
function PatrolEnemy:standingSurface(feetX, feetY)
    local center, kind = Slopes.surfaceBelow(feetX, feetY)
    if not center then return nil end
    local best, onSlope = center, Slopes.isSlope(kind)
    local lift = PatrolEnemy.SLOPE_LIFT
    for side = -1, 1, 2 do
        local surface, sideKind = Slopes.surfaceBelow(feetX + side * lift, feetY)
        -- higher than a 45 degree rise is a wall, not ground
        if surface and surface < best and center - surface <= lift + 0.5 then
            best = surface
            onSlope = onSlope or Slopes.isSlope(sideKind)
        end
    end
    return best, onSlope
end

-- After a move, puts the feet on the slope under them: up when they sank into it (walking
-- uphill, landing), down when it drops away (walking downhill). Solid cells count only right
-- after being on a slope, to finish the step onto the flat ground at either end.
-- Returns true if a low ceiling is in the way, which counts as a wall.
function PatrolEnemy:snapToSlope(prevX, prevY, wasGrounded, wasOnSlope)
    self.onSlope = false

    local feetX, feetY, halfWidth = self:getFeet()
    local surface, onSlopeCell = self:standingSurface(feetX, feetY)
    if not surface then return false end
    if not (onSlopeCell or wasOnSlope) then return false end

    local gap = surface - feetY -- > 0: ground is below the feet, < 0: feet are inside it
    local reach = math.abs(self.xVelocity) + SLOPE_TOLERANCE
    if gap < 0 then
        -- deeper than this means it came in from the side, not from above or along the slope
        if -gap > reach + math.abs(feetY - self.feetBeforeMove) then return false end
        if self:isHeadBlocked(gap) then
            self:moveTo(prevX, prevY)
            self.fallSpeed = 0
            self.yVelocity = 0
            self.onGround = wasGrounded
            self.onSlope = wasOnSlope
            return true
        end
    elseif onSlopeCell and self.onGround then
        -- landed with a corner on one of the blocks under the slope: settle onto the slope
        if gap > halfWidth + SLOPE_TOLERANCE then return false end
    elseif not wasGrounded or gap > reach then
        return false
    end

    self:moveBy(0, gap)
    self.fallSpeed = 0
    self.yVelocity = 0
    self.onGround = true
    self.onSlope = onSlopeCell
    return false
end

-- Would moving by dy (up) push the head into a level wall?
function PatrolEnemy:isHeadBlocked(dy)
    local x, y = self:getPosition()
    local cx, cy, cw = self:getCollideRect():unpack()
    local headY = y + cy + dy
    -- inset sideways so a wall beside the enemy doesn't count
    for _, other in ipairs(gfx.sprite.querySpritesInRect(x + cx + 1, headY, cw - 2, 1)) do
        if other.isWall then
            local _, wallY = other:getBounds()
            local _, rectY, _, rectH = other:getCollideBounds()
            -- a ceiling that only touches the head doesn't count
            if wallY + rectY + rectH > headY + 0.01 then return true end
        end
    end
    return false
end

-- Is there a slope at probeX (or, when leaving a slope, the flat ground at its end) that the
-- enemy can walk onto? The leading foot is half a hitbox ahead of the centre, so at 45
-- degrees the ground there can be that much, plus the slope lift, lower than the feet.
function PatrolEnemy:isSlopeAhead(probeX)
    local _, feetY, halfWidth = self:getFeet()
    -- surfaceBelow only looks one cell down, so start from where the feet are without the lift
    local surface, kind = Slopes.surfaceBelow(probeX, feetY + PatrolEnemy.SLOPE_LIFT)
    if not surface then return false end
    local drop = math.abs(surface - feetY)
    if self.onSlope or Slopes.isSlope(kind) then
        return drop <= halfWidth + PatrolEnemy.SLOPE_LIFT + SLOPE_TOLERANCE + 1
    end
    -- the seam between a block and a slope: a probe exactly on the block's edge misses its sprite
    return drop < 1
end

-- Returns true if there is solid ground just ahead of the leading foot
function PatrolEnemy:isGroundAhead()
    local x, y = self:getPosition() -- top-left, since center is (0, 0)
    -- probe from the collide rect (not the image size) so it tracks the enemy's actual feet
    local cx, cy, cw, ch = self:getCollideRect():unpack()
    local left, right, bottom = x + cx, x + cx + cw, y + cy + ch
    local probeX = (self.xVelocity > 0) and (right + 1) or (left - 2)
    local probeY = bottom + 2

    local sprites = gfx.sprite.querySpritesAtPoint(probeX, probeY)
    local found = false
    for i = 1, #sprites do
        local tag = sprites[i]:getTag()
        if tag ~= TAGS.Enemy and tag ~= TAGS.Player then
            found = true
            break
        end
    end
    found = found or self:isSlopeAhead(probeX)

    if PatrolEnemy.DEBUG then
        debugProbes[#debugProbes + 1] = { x = probeX, y = probeY, found = found }
    end
    return found
end


-- Returns true if a hazard (spikes, etc.) sits just ahead at foot level.
-- Probes a few pixels past the leading edge so the enemy turns before it presses into the hitbox.
local HAZARD_LOOKAHEAD <const> = 4
function PatrolEnemy:isHazardAhead()
    local x, y = self:getPosition()
    local cx, cy, cw, ch = self:getCollideRect():unpack()
    local left, right, bottom = x + cx, x + cx + cw, y + cy + ch
    local probeX = (self.xVelocity > 0) and (right + HAZARD_LOOKAHEAD) or (left - HAZARD_LOOKAHEAD)
    local probeY = bottom - 4

    local sprites = gfx.sprite.querySpritesAtPoint(probeX, probeY)
    for i = 1, #sprites do
        local other = sprites[i]
        if other:getTag() == TAGS.Hazzard then
            -- sprite bounds can be bigger than the hitbox; test the real hitbox
            -- (getCollideBounds is relative to the sprite, so convert to world coordinates)
            local spriteX, spriteY = other:getBounds()
            local bx, by, bw, bh = other:getCollideBounds()
            bx, by = spriteX + bx, spriteY + by
            if probeX >= bx and probeX <= bx + bw and probeY >= by and probeY <= by + bh then
                return true
            end
        end
    end
    return false
end

function PatrolEnemy:checkLedge()
    if self.xVelocity == 0 then
        return
    end

    -- any enemy moving sideways turns back before a hazard, grounded or not
    local turn = self:isHazardAhead()

    -- ground walkers that are currently standing on something also turn at ledges
    if not turn and self.affectedByGravity and self.onGround then
        turn = not self:isGroundAhead()
    end

    if turn then
        self:turnAround(true, false)
        self:resetDistanceTraveled()
    end
end

function PatrolEnemy:patrol(prevX, prevY)
    local x, y = self:getPosition()
    local dx, dy = x - prevX, y - prevY

    if self.patrolAxis == "x" then
        self.distanceTraveled += math.abs(dx)
    elseif self.patrolAxis == "y" then
        self.distanceTraveled += math.abs(dy)
    else
        self.distanceTraveled += math.sqrt(dx * dx + dy * dy)
    end

    if self.maxDistance and self.maxDistance > 0
       and self.distanceTraveled >= self.maxDistance then
        self.distanceTraveled -= self.maxDistance  -- keep overshoot
        self:turnAround(self.patrolAxis ~= "y", self.patrolAxis ~= "x")
    end
end

function PatrolEnemy:turnAround(flipX, flipY)
    if self.turnPauseFrames then return end
    if self.turnPause <= 0 then
        if flipX then self.xVelocity = -self.xVelocity end
        if flipY then self.yVelocity = -self.yVelocity end
        return
    end
    self.pendingXVelocity = flipX and -self.xVelocity or self.xVelocity
    self.pendingYVelocity = flipY and -self.yVelocity or self.yVelocity
    self.xVelocity = 0
    if not self.affectedByGravity then self.yVelocity = 0 end
    self.turnPauseFrames = self.turnPause
end

function PatrolEnemy:updateTurnPause()
    -- hold the countdown while stunned or recovering (ArmoredEnemy), so the turn finishes afterward
    if not self.turnPauseFrames or self:isStunned() or self.recovering then return end
    self.turnPauseFrames -= 1
    if self.turnPauseFrames <= 0 then
        self.turnPauseFrames = nil
        self.xVelocity = self.pendingXVelocity
        if not self.affectedByGravity then self.yVelocity = self.pendingYVelocity end
    end
end

function PatrolEnemy:onHitWall()
    self:turnAround(true, not self.affectedByGravity)
    self:resetDistanceTraveled()
end

-- Call after gfx.sprite.update() while the camera draw offset is active.
-- Filled square = ground found, hollow square = no ground (enemy will turn around).
function PatrolEnemy.drawDebug()
    gfx.setColor(gfx.kColorXOR)
    for i = 1, #debugProbes do
        local p = debugProbes[i]
        if p.found then
            gfx.fillRect(p.x - 2, p.y - 2, 5, 5)
        else
            gfx.drawRect(p.x - 2, p.y - 2, 5, 5)
        end
    end
    debugProbes = {}
end
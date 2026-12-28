local gfx <const> = playdate.graphics

--- @class PatrolEnemy : Enemy
--- @overload fun(...): PatrolEnemy
PatrolEnemy = {}
class("PatrolEnemy").extends(Enemy)

PatrolEnemy.PATROL_ENEMY_SHEET = "images/enemies/enemy-table-16-16"

PatrolEnemy.TURN_PAUSE_FRAMES = 20
-- ground patrollers walk slopes unless the LDtk Bool field `walksSlopes` is set to false
PatrolEnemy.WALKS_SLOPES = true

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

local SLOPE_LEDGE_REACH <const> = 4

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

    -- slope tiles have no sprite: count a slope surface within reach of the leading foot as
    -- ground, above it (uphill) or below it (downhill). A 45 degree slope moves about half
    -- the hitbox width over that distance.
    if not found and self.walksSlopes then
        local surface = Slopes.nearestSurface(probeX, bottom)
        found = surface ~= nil and math.abs(surface - bottom) <= cw / 2 + SLOPE_LEDGE_REACH
    end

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
            -- getCollideBounds returns x, y, w, h as four numbers (nothing without a collide rect)
            local bx, by, bw, bh = other:getCollideBounds()
            if bw and probeX >= bx and probeX <= bx + bw and probeY >= by and probeY <= by + bh then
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
---@class ProjectileEnemy : PatrolEnemy
---@overload fun(...): ProjectileEnemy
ProjectileEnemy = {}
class("ProjectileEnemy").extends(PatrolEnemy)

ProjectileEnemy.PROJECTILE_ENEMY_SHEET = "images/enemies/projectileEnemy/projectile-enemy-table-32-32"
-- Enemy's facing values are 1 = moving left, -1 = moving right, and the art is flipped when
-- facing ~= ART_FACING. The base enemy art faces left (ART_FACING 1); this sheet faces RIGHT,
-- so -1. If the art ever faces left, set this back to 1.
ProjectileEnemy.ART_FACING = -1

local DEFAULT_MOVE_DISTANCE <const> = 2  -- tiles backed up after each shot (LDtk maxDistance)
local DEFAULT_PAUSE_TIME <const> = 0.75  -- seconds waited before walking forward again (LDtk pauseTime)

-- Always faces one way and loops: fire -> back up -> pause -> walk forward -> fire ...
-- It never turns around. A wall or ledge just ends the current move early.
--
-- LDtk fields:
--   direction   "Left" / "Right": the way it faces and shoots (default Right)
--   xVelocity   walking speed (sign ignored)
--   maxDistance tiles to back up after each shot
--   pauseTime   seconds to wait before walking forward again
--   bulletSpeed, arc, arcHeight: passed to the shooter (see ProjectileShooter)
--
-- Uses composition: a hidden ProjectileShooter rides along and does the firing.
function ProjectileEnemy:init(x, y, entity, sheetPath)
    ProjectileEnemy.super.init(self, x, y, entity, sheetPath or ProjectileEnemy.PROJECTILE_ENEMY_SHEET)

    local fields = entity.fields
    self.fireDir = (fields.direction == "Left") and -1 or 1
    self.moveSpeed = math.abs(self.xVelocity)
    -- PatrolEnemy:init already turned maxDistance from tiles into pixels
    self.moveDistance = self.maxDistance or DEFAULT_MOVE_DISTANCE * Enemy.TILE_SIZE
    self.pauseFrames = math.floor((fields.pauseTime or DEFAULT_PAUSE_TIME) * playdate.display.getRefreshRate())

    -- Copy the fields so `hidden`/`manualFire` aren't written into entity.fields, which persists
    local shooterFields = {}
    for k, v in pairs(fields) do shooterFields[k] = v end
    shooterFields.hidden = true      -- the enemy's art is what you see
    shooterFields.manualFire = true  -- this enemy decides when to shoot, not a timer

    local w, h = self:getSize()
    self.projectileShooter = ProjectileShooter(x, y, {
        fields = shooterFields,
        size = { width = w, height = h },
    })
    self.projectileShooter.facing = { x = self.fireDir, y = 0 }
    -- Bullets ignore whoever fired them, otherwise they'd hit this enemy as they spawn
    self.projectileShooter.owner = self

    -- Start with a pause (nothing to walk back, so it fires right after) so the player gets a
    -- moment when the level loads
    self.retreatedDistance = 0
    self:startPhase("pause")
    self:updateFacing()
end

function ProjectileEnemy:startPhase(phase)
    self.phase = phase
    self.phaseDistance = 0
    self.phaseFrames = 0
    self.blocked = false

    if phase == "retreat" then
        self.xVelocity = -self.fireDir * self.moveSpeed
    elseif phase == "advance" then
        self.xVelocity = self.fireDir * self.moveSpeed
    else
        self.xVelocity = 0
    end
end

-- A wall was hit, or there's no ground ahead: the current move stops here
function ProjectileEnemy:isBlockedAhead()
    if self.blocked then
        return true
    end
    return self.affectedByGravity and self.onGround and not self:isGroundAhead()
end

function ProjectileEnemy:updatePhase()
    local phase = self.phase

    if phase == "fire" then
        self.projectileShooter:shootProjectile()
        self:startPhase("retreat")

    elseif phase == "retreat" then
        if self.phaseDistance >= self.moveDistance or self:isBlockedAhead() then
            -- remember how far it got, so walking forward returns it to the same spot
            self.retreatedDistance = self.phaseDistance
            self:startPhase("pause")
        end

    elseif phase == "pause" then
        self.phaseFrames += 1
        if self.phaseFrames >= self.pauseFrames then
            self:startPhase("advance")
        end

    elseif phase == "advance" then
        if self.phaseDistance >= self.retreatedDistance or self:isBlockedAhead() then
            self:startPhase("fire")
        end
    end
end

function ProjectileEnemy:update()
    -- While stunned, Enemy:stun has zeroed xVelocity and restores it on recovery: leave the
    -- phase where it is so the loop picks up where it left off
    if not self:isStunned() and not self.dead then
        self:updatePhase()
    end

    local prevX = self.x
    -- Skip PatrolEnemy:update on purpose: its ledge check and maxDistance patrol both turn the
    -- enemy around, which this enemy never does. Enemy:update still does gravity, collision,
    -- stun and animation.
    Enemy.update(self)
    self.phaseDistance += math.abs(self.x - prevX)

    -- nil once the enemy has died this frame (remove() takes the shooter with it)
    if self.projectileShooter then
        self.projectileShooter:moveTo(self.x, self.y)
    end
end

-- Enemy:updateFacing follows xVelocity; this enemy always faces its fire direction
-- (same 1 = left / -1 = right mapping Enemy:updateFacing uses)
function ProjectileEnemy:updateFacing()
    self:setFacing(self.fireDir < 0 and 1 or -1)
end

-- Enemy:onHitWall turns around; here a wall just ends the current move
function ProjectileEnemy:onHitWall()
    self.blocked = true
end

-- Loops every frame in the sheet (Enemy's default assumes 4 frames)
function ProjectileEnemy:setupAnimations()
    self:addState("patrol", 1, #self.imagetable, {tickStep = 4})
end

-- Also called by Enemy:destroy() on death, and on level unload
function ProjectileEnemy:remove()
    if self.projectileShooter then
        self.projectileShooter:remove()
        self.projectileShooter = nil
    end
    ProjectileEnemy.super.remove(self)
end

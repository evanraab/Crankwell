import "scripts/boss/bossHealth"
import "scripts/stateMachine/stateMachine"

local HIT_POINTS <const> = 15        -- default; override with an LDtk "hitPoints" field
local RECOVER_FRAMES <const> = 45    -- blink time after each hit
local DEATH_FRAMES <const> = 40     -- time spent flashing before removal
local SPEED_PER_HIT <const> = 0.75  -- boss walks faster after each hit
local BLINK_INTERVAL <const> = 3

--------------------------------------------------------------------------------
-- States (plain tables; each receives the boss as `boss`)
--------------------------------------------------------------------------------

local PatrolState = {}

function PatrolState:enter(boss)
    boss:setVisible(true)
    boss:setCollisionsEnabled(true)
    boss.xVelocity = boss.facing * boss.walkSpeed
end

function PatrolState:update(boss)
    -- Enemy:update already handles gravity, walking and bouncing off walls
    boss:updatePatrol()
end

-- Brief blink after losing a hit point, then back to patrol
local RecoverState = {}

function RecoverState:enter(boss)
    if boss.xVelocity ~= 0 then
        boss.savedXVelocity = boss.xVelocity
    end
    boss.xVelocity = 0
    boss.canHurtPlayer = false
    boss:changeState("hurt") -- animation state

    -- boss.facing = boss.xVelocity < 0 and -1 or 1
    -- boss.walkSpeed = boss.baseSpeed + (boss.health.max - boss.health.current) * SPEED_PER_HIT

    -- Pass-through while stunned so a side touch can't kill the player mid-hit
    boss:setCollisionsEnabled(false)
end

function RecoverState:update(boss)
    boss:updateAnimation()
    boss:setVisible(math.floor(boss.health.invulnerableTimer / BLINK_INTERVAL) % 2 == 0)

    if not boss.health:isInvulnerable() then
        boss.fsm:change("patrol")
        -- resume the way it was walking before the hit
        local dir = (boss.savedXVelocity or 1) < 0 and -1 or 1
        boss.xVelocity = dir * boss.walkSpeed
    end
end

function RecoverState:exit(boss)
    boss:setVisible(true)
    boss.canHurtPlayer = true
    boss:changeState("patrol")
end

local DyingState = {}

function DyingState:enter(boss)
    boss.xVelocity = 0
    boss.deathTimer = DEATH_FRAMES
    boss:setCollisionsEnabled(false)
end

function DyingState:update(boss)
    boss:updateAnimation()
    boss.deathTimer -= 1
    boss:setVisible(math.floor(boss.deathTimer / BLINK_INTERVAL) % 2 == 0)

    if boss.deathTimer <= 0 then
        Enemy.damageEnemy(boss) -- the normal Enemy death: disables collisions and removes the sprite
    end
end

-- An event (scripts/events/eventScripts.lua) is driving the defeated boss: it just
-- animates, can't touch anything and waits for the event to move or remove it
local ScriptedState = {}

function ScriptedState:enter(boss)
    boss.xVelocity = 0
    boss.yVelocity = 0
    boss.canHurtPlayer = false
    boss:setCollisionsEnabled(false)
    boss:setVisible(true)
    boss:setImageDrawMode(playdate.graphics.kDrawModeCopy)
end

function ScriptedState:update(boss)
    boss:updateAnimation()
end

--------------------------------------------------------------------------------
-- Boss
--------------------------------------------------------------------------------

--- @class Boss : Enemy
--- @overload fun(...): Boss
Boss = {}
class('Boss').extends(Enemy)

-- Optional: point this at a bigger sheet and pass nil for sheetPath
Boss.DEFAULT_SHEET = "images/bosses/test/mm_wheelie/big-helmet-table-64-64"
Boss.UNPROTECTED_FRAMES = 90  -- ~3s of vulnerability after a slam
Boss.DEATH_FX = DeathParticles.BOSS   -- bigger burst than a regular enemy
Boss.DROP_TABLE = "none"              -- no random drops from bosses (nil would fall back to Enemy's)

function Boss:init(x, y, entity, sheetPath)
    -- Enemy:init adds the sprite itself, so don't call :add() again
    Boss.super.init(self, x, y, entity, sheetPath or Boss.DEFAULT_SHEET)

    self:setCollideRect(0, 0, 64, 64)

    self.entityIid = entity.iid  -- lets the scene respawn this boss when the player dies

    local fields = entity.fields
    self.baseSpeed = math.abs(self.xVelocity)
    self.walkSpeed = self.baseSpeed
    self.facing = self.xVelocity < 0 and -1 or 1
    self.jumpProtected = true
    self.jumpProtectionTimer = 0

    self.health = BossHealth(fields.hitPoints or HIT_POINTS, RECOVER_FRAMES)
    self.health.onDamaged = function() self.fsm:change("recover") end
    self.health.onDeath = function() self:onDefeated() end

    -- LDtk String field: id of an event (scripts/events/eventScripts.lua) to run when this
    -- boss is beaten. The event takes over the boss instead of the normal death flash.
    self.defeatEvent = fields.defeatEvent

    self.fsm = StateMachine(self)
    self.fsm:add("patrol", PatrolState)
    self.fsm:add("recover", RecoverState)
    self.fsm:add("dying", DyingState)
    self.fsm:add("scripted", ScriptedState)
    self.fsm:change("patrol")
end

function Boss:update()
    self.health:update()
    self:updateJumpProtection()
    -- stun is ticked by Enemy:update, which PatrolState runs
    self.fsm:update()
    if self.chargeCooldown and self.chargeCooldown > 0 then
        self.chargeCooldown -= 1
    end
end

function Boss:onDefeated()
    if self.defeatEvent and Events.trigger(self.defeatEvent, { boss = self }) then
        self.fsm:change("scripted")
    else
        self.fsm:change("dying")
    end
end

-- A stomp or slam on an unprotected boss costs it one hit point. The real
-- death happens in DyingState once the health runs out.
function Boss:damageEnemy()
    if self:isStunned() then self:recoverFromStun() end
    -- self:changeState("hurt")
    self:restoreJumpProtection()
    self.health:damage(1)
end

-- Slamming only breaks the boss's jump protection for a short window
function Boss:removeJumpProtection()
    Boss.super.removeJumpProtection(self)
    self.jumpProtectionTimer = Boss.UNPROTECTED_FRAMES
end

function Boss:restoreJumpProtection()
    self.jumpProtected = true
    self.jumpProtectionTimer = 0
end

function Boss:updateJumpProtection()
    if self.jumpProtectionTimer > 0 then
        self.jumpProtectionTimer -= 1
        if self.jumpProtectionTimer == 0 then
            self:restoreJumpProtection()
        end
    end
end

function Boss:patrol(prevX, prevY)
    local x, y = self:getPosition()
    local dx, dy = x - prevX, y - prevY

    if self.patrolAxis == "x" then 
        self.distanceTraveled += math.abs(dx)
    elseif self.patrolAxis == "y" then
        self.distanceTraveled += math.abs(dy)
    else
        self.distanceTraveled += math.sqrt(dx * dx + dy * dy)
    end

    if self.patrolAxis ~= "y" then
        self.xVelocity = -self.xVelocity
    end
    if self.patrolAxis ~= "x" then
        self.yVelocity = -self.yVelocity
    end 
end

function Boss:updatePatrol()
    Enemy.update(self)  -- stun, animation, movement hooks
end

function Boss:setupAnimations()
    self:addState("patrol", 1, 4, {tickStep = 4})
    self:addState("hurt", 5, 5)
    self:addState("vulnerable", 11, 11)
end

function Boss:removeJumpProtectionAnimation()
    self:changeState("hurt")
end

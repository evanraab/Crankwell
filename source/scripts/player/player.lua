import "scripts/player/playerFlutter"

local pd <const> = playdate
local gfx <const> = playdate.graphics

--- @class Player : AnimatedSprite
--- @overload fun(...): Player
Player = {}
class('Player').extends(AnimatedSprite)

-- Constants
local CRANK_SPEED_THRESHOLD = 3

-- Fall properties
local MAX_FALL_SPEED = 12
local RISE_GRAVITY = 0.5
local FALL_GRAVITY = .9
local JUMP_VELOCITY = -7.9 -- ~66px apex with RISE_GRAVITY: clears 3 tiles of 20px (60px) but not 4
local JUMP_CUT_VELOCITY = -2.5 -- max upward speed once the jump button is released

-- Coyote properties
local COYOTE_FRAMES = 6

-- Jump buffer properties
local JUMP_BUFFER_FRAMES = 6

-- jump properties
local SLAM_SHAKE_MAGNITUDE = 4 -- pixels
local SLAM_SHAKE_FRAMES = 8
local SLAM_RECOVERY_FRAMES = 10 -- frames after a slam lands where input is ignored

-- death properties
local DEATH_RESPAWN_DELAY = 700 -- ms; long enough for the death particles to play out
local DOOR_COOLDOWN_FRAMES = 30 -- ~1s at 30fps before the player can use another door
local DEATH_SHAKE_MAGNITUDE = 3 -- pixels
local DEATH_SHAKE_FRAMES = 10

-- getting hit (without dying)
local HIT_KNOCKBACK_X = 2        -- px/frame pushed away from whatever hit the player
local HIT_KNOCKBACK_Y = -3       -- px/frame upward pop
local HIT_STUN_FRAMES = 8        -- frames of knockback where input is ignored
local HIT_STUN_DRAG = 0.25       -- horizontal slowdown per frame while stunned
local HIT_FLICKER_INTERVAL = 3   -- frames per visible/hidden toggle while invulnerable
local HIT_STOP_FRAMES = 3
local HIT_SHAKE_MAGNITUDE = 2
local HIT_SHAKE_FRAMES = 6

-- dust puffs
local LAND_DUST_MIN_FALL_SPEED = 2 -- px/frame; tiny drops (step-downs) don't kick up dust
local FEET_OFFSET_Y = 15 -- sprite centre to the bottom of the 32px frame

-- ladders
local CLIMB_SPEED = 1.5           -- px/frame up or down
local CLIMB_CENTER_SPEED = 2      -- px/frame max while sliding onto the ladder's centre
local LADDER_GRAB_MARGIN = 4      -- px either side of a ladder column that still grabs it
local LADDER_LET_GO_PUSH = 1.5    -- sideways speed when stepping off a ladder mid-climb
local LADDER_TOP_STEP = 4         -- px below a ladder's top that still steps off onto the ledge
local LADDER_REGRAB_FRAMES = 12   -- after letting go, held Up can't grab straight back on
local BODY_TOP_OFFSET = 5         -- sprite centre to the top of the collide rect

local DEBUG = false

-- cranking logic
-- pd.getCrankChange() returns the change since it was LAST CALLED, so reading it more than
-- once per frame starves later readers. Sample once per frame and share the value.
local crankChangeThisFrame = 0
local crankFastGrace = 0

-- Crank speed is jittery frame to frame, so a single slow frame shouldn't drop a flutter.
local CRANK_FAST_GRACE_FRAMES = 2

local function sampleCrank()
   crankChangeThisFrame = pd.getCrankChange()
   if crankChangeThisFrame > CRANK_SPEED_THRESHOLD then
      crankFastGrace = CRANK_FAST_GRACE_FRAMES
   elseif crankChangeThisFrame < 0 then
      crankFastGrace = 0
   elseif crankFastGrace > 0 then
      crankFastGrace -= 1
   end
end

function IsCrankingFast()
   return crankFastGrace > 0
end

-- degrees the crank moved this frame (negative = backwards), sampled once per frame
function CrankChangeThisFrame()
   return crankChangeThisFrame
end

-- idle frame-1 hold before each blink, in steps of 4 ticks (30 * 4 = 120 ticks, ~4s at 30fps)
local IDLE_BLINK_HOLD_STEPS <const> = 30

HEART_PIECES_PER_CONTAINER = 3 -- global: the pause screen draws the piece meter from it

function Player:init(x, y, gameManager)
    self.gameManager = gameManager
    self.inventory = Inventory()
    self.heartPieces = 0 -- 0..HEART_PIECES_PER_CONTAINER-1 toward the next heart container
    self.haypile = 0 -- currency total (see scripts/items/haypile.lua), shown on the pause screen

    -- state machine
    local playerImageTable = gfx.imagetable.new("images/Pika/player-table-32-32")
    Player.super.init(self, playerImageTable)

    -- idle: hold frame 1, then blink (frames 2-5) once the player has stood still long enough.
    -- changeState("idle") restarts at the hold, so the blink only comes after a full wait.
    local idleFrames = {}
    for i = 1, IDLE_BLINK_HOLD_STEPS do idleFrames[i] = 1 end
    for f = 2, 5 do idleFrames[#idleFrames + 1] = f end
    self:addState("idle", 1, 5, {tickStep = 4, frames = idleFrames})
    self:addState("run", 6, 8, {tickStep = 4})
    self:addState("jump", 9, 10, {tickStep = 4})
    self:addState("fall", 10, 10)
    self:addState("land", 11, 12, {tickStep = 2, nextAnimation = "idle"}) -- plays once, then hands off to idle
    self:addState("flutter", 14, 17, {tickStep = 4})
    self:addState("climb", 18, 21, {tickStep = 4})
    self:addState("climbIdle", 18, 18) -- on a ladder but not moving: hold climb's first frame
    self:addState("roll", 22, 22) -- roll ball; PlayerRoll draws this frame rotated
    self:playAnimation()

    -- sprite stuff
    self:moveTo(x, y)
    self:setZIndex(Z_INDEXES.Player)
    self:setTag(TAGS.Player)
    -- Tight box around the drawn Pika art (which is inset inside the 32x32 frame cell),
    -- not the full cell -- a rect matching the cell size made the hitbox much larger than
    -- the visible character.
    -- 20px tall (the art is 23) so the player fits under a single tile. It sits on the
    -- feet (bottom of the frame), so the ear tips overhang the top instead of the feet
    -- sinking into the floor.
    self:setCollideRect(6, 11, 19, 20)
    self.collision = PlayerCollision(self)
    self.flutter = PlayerFlutter(self)
    self.slam = PlayerSlam(self, self.flutter)
    self.movement = PlayerMovement(self)
    self.apexGlide = PlayerApexGlide()
    self.roll = PlayerRoll(self)
   
    -- physics propderties
    self.x = x
    self.y = y
    self.xVelocity = 0
    self.yVelocity = 0

    -- jump physics
    self.jumpVelocity = JUMP_VELOCITY
    self.drag = 0.1
    self.minimumAirSpeed = 0.5
    self.jumpBufferTimer = 0

    -- player state
    self.touchingGround = false
    self.touchingCeiling = false
    self.touchingWall = false
    self.grounded = false
    self.dead = false
    self.airState = "fall"

    -- health
    self.health = PlayerHealth()
    self.hitStunTimer = 0
    self.slamRecoveryTimer = 0

    -- cutscenes (scripts/events/events.lua) take control away with lockControls()
    self.controlsLocked = false

    -- doors
    self.inDoor = false
    self.doorCooldown = 0   -- frames until the player can use a door again

    -- tunnels (scripts/environment/tunnel.lua)
    self.inTunnel = nil     -- the trip in progress while the ball is inside one
    self.tunnelExit = nil   -- the tunnel just come out of: ignored until the ball leaves it
    self.tunnelCooldown = 0 -- frames until a tunnel can take the ball again (set by Tunnel)

    -- coyote time
    self.coyoteTimer = 0

    -- ladders
    self.climbing = false
    self.ladderRegrabTimer = 0

    -- Abilities
    self.doubleJumpAbility = false
    self.slamAbility = DEBUG_START_WITH_SLAM == true
    self.rollAbility = DEBUG_START_WITH_ROLL == true
    self:addSlamDebugMenuItem()
    self:addRollDebugMenuItem()
    self:addNoDamageDebugMenuItem()

    -- Double Jump
    self.doubleJumpAvailable = true
end

-- Pause-menu checkmark to unlock/lock slam while testing. It stays in sync with pickups.
function Player:addSlamDebugMenuItem()
    local menu = pd.getSystemMenu()
    if self.slamMenuItem then
        menu:removeMenuItem(self.slamMenuItem)
    end
    self.slamMenuItem = menu:addCheckmarkMenuItem("slam", self.slamAbility, function(value)
        self.slamAbility = value
    end)
end

-- Pause-menu checkmark to unlock/lock the roll ball while testing. Stays in sync with pickups.
function Player:addRollDebugMenuItem()
    local menu = pd.getSystemMenu()
    if self.rollMenuItem then
        menu:removeMenuItem(self.rollMenuItem)
    end
    self.rollMenuItem = menu:addCheckmarkMenuItem("roll ball", self.rollAbility, function(value)
        self.rollAbility = value
        if not value and self.roll:isRolling() then
            self.roll:finish(self)
        end
    end)
end

-- Pause-menu checkmark for testing: while on, hits from enemies and hazards cost no hearts
-- (no knockback either). Instant kills (spikes, fire, getting crushed) still kill.
function Player:addNoDamageDebugMenuItem()
    local menu = pd.getSystemMenu()
    if self.noDamageMenuItem then
        menu:removeMenuItem(self.noDamageMenuItem)
    end
    self.noDamageMenuItem = menu:addCheckmarkMenuItem("no damage", DEBUG_NO_DAMAGE == true, function(value)
        DEBUG_NO_DAMAGE = value
    end)
end

-- Grants an ability by its LDtk "Abilities" enum name (used by Ability pickups and chests).
function Player:grantAbility(name)
    if name == "DoubleJump" then
        self.doubleJumpAbility = true
    elseif name == "Slam" then
        self:unlockSlam()
    elseif name == "RollBall" then
        self.rollAbility = true
        if self.rollMenuItem then
            self.rollMenuItem:setValue(true)
        end
    end
end

function Player:unlockSlam()
    self.slamAbility = true
    if self.slamMenuItem then
        self.slamMenuItem:setValue(true)
    end
end

function Player:collisionResponse(other)
    return self.collision:getResponse(other)
end

function Player:update()
    sampleCrank()

    if self.dead then
        return
    end

    -- inside a tunnel: hidden, gliding to the exit (before the flicker, which would show us)
    if self.inTunnel then
        Tunnel.updateTrip(self, self.inTunnel)
        return
    end
    self:updateTunnelExit()
    if self.tunnelCooldown > 0 then
        self.tunnelCooldown -= 1
    end

    self:updateInvulnerability()

    -- going through a door: stand still until the scene moves us
    if self.inDoor then
        self:updateAnimation()
        return
    end
    if self.doorCooldown > 0 then
        self.doorCooldown -= 1
    end

    local wasGrounded = self.grounded
    local prevVy = self.yVelocity

    self:updateAnimation()

    if self.controlsLocked then
        self:updateLocked(wasGrounded, prevVy)
        return
    end

    if self.hitStunTimer > 0 then
        self:updateHitStun()
        return
    end

    if self.slamRecoveryTimer > 0 then
        self:updateSlamRecovery(wasGrounded, prevVy)
        return
    end

    if self.ladderRegrabTimer > 0 then
        self.ladderRegrabTimer -= 1
    end
    if self.climbing then
        self:updateClimb()
        return
    end

    -- roll ball: cranking on the ground curls up and rolls (scripts/player/playerRoll.lua)
    if self.roll:update(self, wasGrounded, prevVy) then
        return
    end

    self:handleState()
    if self.climbing then return end -- grabbed a ladder this frame; climbing starts next frame
    self.roll:updateCrankLock(self)
    self.slam:updateSlam(self, self.flutter)

    local p = self.slam:getSpinProgress()
    if p then
        local steps = 8
        local step = math.min(steps, math.floor(p * steps) + 1) -- 1..8
        self:setRotation((step / steps) * 360 * self.slam.spinDir)
    else
        self:setRotation(0)
    end

    self.collision:moveAndCollide()
    if not self.slam.slamPhase then
        self.flutter:updateFlutterState(prevVy, self)
    end
    self:onLanding(wasGrounded, prevVy)
    self.flutter:updateFlutterFuel()
    self:handlePlayerFall()
    self:handleCoyoteTime()
    self:updateJumpBuffer()
    self:checkForConsumeJump()
    self:updateFlutterAnimation()
end

-- States that play once and then hold their last frame. AnimatedSprite's own `loop = false`
-- can't do this: with no nextAnimation it stops the sprite and clears currentState.
-- changeState() calls playAnimation(), so the next state change resumes animating.
local HOLD_LAST_FRAME_STATES <const> = { jump = true }

function Player:updateAnimation()
    Player.super.updateAnimation(self)
    local state = self:getCurrentState()
    if state and HOLD_LAST_FRAME_STATES[self.currentState]
        and self:getCurrentFrameLocalIndex() >= state.framesCount then
        self:pauseAnimation()
    end
end

-- "flutter" is a visual-only state layered over the jump/fall physics state.
function Player:updateFlutterAnimation()
    local state = self.currentState
    if self.flutter.fluttering and (state == "jump" or state == "fall") then
        self.airState = state
        self:changeState("flutter")
    elseif state == "flutter" and not self.flutter.fluttering then
        self:changeState(self.yVelocity < 0 and "jump" or "fall")
    end
end

function Player:handleState()
    local state = self.currentState
    if state == "flutter" then
        state = self.airState
    end

    if state == "idle" or state == "run" or state == "land" then
        self:applyGravity()
        self.movement:handleGroundInput(self)
        if (not self.touchingGround) and self.coyoteTimer <= 0 then
            self:changeToFallState()
        end
    elseif state == "jump" then
    if self.touchingGround then
        self:changeToIdleState()
    elseif self.yVelocity >= 0 then
        self:changeToFallState()
    end

    if not pd.buttonIsPressed(pd.kButtonUp) and self.yVelocity < JUMP_CUT_VELOCITY then
        self.yVelocity = JUMP_CUT_VELOCITY
    end
    self.movement:handleAirInput(self)
    elseif state == "fall" then
        if self.touchingGround then
            self:changeToLandState()
        end
        self.movement:handleAirInput(self)
        if self:tryGrabLadderInAir() then return end
        self:handleAirJumpInput()
    end

    if state == "jump" then
        self:tryGrabLadderInAir()
    end
end

-- LADDERS
-- Up on a ladder grabs it (on the ground, instead of jumping). While climbing, Up/Down move
-- along it and Left/Right step off. Reaching the top stops the player with their feet level
-- with the ladder's top, so they can walk off onto the ledge beside it.

function Player:feetY()
    return self.y + FEET_OFFSET_Y
end

-- The ladder the player is in front of, if any
function Player:findLadder(margin)
    return Ladder.findAt(self.x, self.y - BODY_TOP_OFFSET, self:feetY(), margin or 0)
end

-- A ladder with some of it still above the player's feet (so there's somewhere to climb)
function Player:findLadderToClimbUp()
    local ladder = self:findLadder(LADDER_GRAB_MARGIN)
    if ladder and self:feetY() > ladder.top + 1 then
        return ladder
    end
    return nil
end

-- Down while standing at the top of a ladder (feet level with its top) climbs down it
function Player:findLadderToClimbDown()
    local feet = self:feetY()
    local ladder = Ladder.findAt(self.x, feet, feet + 2, LADDER_GRAB_MARGIN)
    if ladder and math.abs(feet - ladder.top) <= 2 then
        return ladder
    end
    return nil
end

-- Called by PlayerMovement on the ground. Returns true if the player grabbed a ladder.
function Player:tryGrabLadderOnGround()
    if pd.buttonJustPressed(pd.kButtonUp) and self:findLadderToClimbUp() then
        self:startClimbing()
        return true
    end
    if pd.buttonJustPressed(pd.kButtonDown) and self:findLadderToClimbDown() then
        self:startClimbing()
        return true
    end
    return false
end

-- In the air, holding Up over a ladder grabs it (unless the player just stepped off one)
function Player:tryGrabLadderInAir()
    if self.climbing or self.ladderRegrabTimer > 0 or self.slam.slamPhase then return false end
    if pd.buttonIsPressed(pd.kButtonUp) and self:findLadderToClimbUp() then
        self:startClimbing()
        return true
    end
    return false
end

function Player:startClimbing()
    self.roll:cancel()
    self.climbing = true
    self.xVelocity = 0
    self.yVelocity = 0
    self.jumpBufferTimer = 0
    self.coyoteTimer = 0
    self.doubleJumpAvailable = true
    self.flutter:cancelFlutterAndGlide()
    self.flutter:refillFlutterFuel()
    self.apexGlide:resetApexGlide()
    self:setRotation(0)
    self:changeState("climbIdle")
end

-- Ends the climb without picking a new state: callers set the state they want
function Player:stopClimbing()
    self.climbing = false
end

function Player:updateClimb()
    local ladder = self:findLadder(LADDER_GRAB_MARGIN)
    if not ladder then
        -- climbed off the bottom of a ladder that ends in mid-air
        self:stopClimbing()
        self:changeToFallState()
        return
    end

    -- Left/Right steps off the ladder
    local dir = 0
    if pd.buttonIsPressed(pd.kButtonLeft) then dir = -1
    elseif pd.buttonIsPressed(pd.kButtonRight) then dir = 1 end
    if dir ~= 0 then
        self.globalFlip = (dir < 0) and 1 or 0
        self:stopClimbing()
        self.yVelocity = 0
        local atTop = math.abs(self:feetY() - ladder.top) <= LADDER_TOP_STEP
            and not self.collision:headBlockedAt(ladder.top)
        if self.grounded or atTop then
            -- standing at the bottom, or at the top: walk straight off. At the top, being
            -- grounded and level with it lets PlayerCollision:standOnLadderTop hold us up.
            if atTop then
                self:moveTo(self.x, ladder.top - FEET_OFFSET_Y)
            end
            self.grounded = true
            self.touchingGround = true
            self.coyoteTimer = COYOTE_FRAMES
            self:changeToIdleState()
        else
            self.xVelocity = dir * LADDER_LET_GO_PUSH
            self.ladderRegrabTimer = LADDER_REGRAB_FRAMES
            self:changeToFallState()
        end
        return
    end

    local dy = 0
    if pd.buttonIsPressed(pd.kButtonUp) then
        dy = -CLIMB_SPEED
    elseif pd.buttonIsPressed(pd.kButtonDown) then
        dy = CLIMB_SPEED
    end
    -- don't climb past the top: stop with the feet level with it
    local feet = self:feetY()
    if feet + dy < ladder.top then
        dy = math.min(0, ladder.top - feet)
    end

    -- slide onto the ladder's centre
    local dx = ladder.centerX - self.x
    self.xVelocity = math.max(-CLIMB_CENTER_SPEED, math.min(CLIMB_CENTER_SPEED, dx))
    self.yVelocity = dy

    local yBefore = self.y
    self.collision:moveAndCollide()
    if self.dead or not self.climbing then return end -- hazards can kill or knock off
    self.xVelocity = 0

    -- climbed down onto the floor. Not at the ladder's top: starting down from there, the
    -- player can still be touching the ledge's edge while sliding onto the ladder's centre.
    if dy > 0 and self.grounded and self.y == yBefore and math.abs(dx) < 1
        and self:feetY() > ladder.top + 1 then
        self:stopClimbing()
        self.yVelocity = 0
        self:changeToIdleState()
        return
    end

    local moving = self.y ~= yBefore
    self:changeState(moving and "climb" or "climbIdle")
end

function Player:handleAirJumpInput()
    if pd.buttonJustPressed(pd.kButtonUp) and self.doubleJumpAvailable and self.doubleJumpAbility then
        self.doubleJumpAvailable = false
        self.coyoteTimer = 0
        self:changeToJumpState()
    end
end

function Player:handleCoyoteTime()
    if self.grounded then
      self.coyoteTimer = COYOTE_FRAMES
  elseif self.coyoteTimer > 0 then
      self.coyoteTimer -= 1
  end
end

function Player:changeToJumpState()
    if self.grounded then
        self:kickUpDust(DustParticles.JUMP)
    end
    self.yVelocity = self.jumpVelocity
    self.flutter:resetForJump()
    self.apexGlide:resetApexGlide()
    self:changeState("jump")
end

function Player:changeToFallState()
    self:changeState("fall")
end

function Player:changeStateToRun()
    self:changeState("run")
end


-- Remembers an Up press made just before landing so the jump fires on touchdown.
-- Presses that already do something (ground jump, coyote jump, double jump) aren't buffered.
function Player:updateJumpBuffer()
    if self.jumpBufferTimer > 0 then
        self.jumpBufferTimer -= 1
    end
    local pressUsed = self.grounded or self.coyoteTimer > 0
        or (self.doubleJumpAvailable and self.doubleJumpAbility)
    if pd.buttonJustPressed(pd.kButtonUp) and not pressUsed then
        self.jumpBufferTimer = JUMP_BUFFER_FRAMES
    end
end

function Player:checkForConsumeJump()
    if self.jumpBufferTimer > 0 and (self.grounded or self.coyoteTimer > 0) then
        if self.grounded then
            self:kickUpDust(DustParticles.JUMP)
        end
        self.yVelocity = JUMP_VELOCITY
        self.grounded = false
        self.jumpBufferTimer = 0
        self.coyoteTimer = 0
        self.flutter:handleLanding()
        self.apexGlide:resetApexGlide()
        self:changeState("jump")
    end
end

-- Costs `amount` hearts (default 1). `source` (a sprite, optional) is what hit the player:
-- the knockback pushes away from it. Ignored while invulnerable; the last heart kills.
-- Returns true if the hit landed.
function Player:takeDamage(amount, source)
    if self.dead or self.inDoor or self.inTunnel or self.controlsLocked or DEBUG_NO_DAMAGE
        or not self.health:damage(amount or 1) then
        return false
    end
    if self.health:isDead() then
        self:die()
        return true
    end

    -- cancel anything that drives velocity on its own, so the knockback isn't overwritten
    self:stopClimbing()
    self.roll:cancel()
    self.slam.slamPhase = nil
    self.slam.powered = false
    self.flutter:cancelFlutterAndGlide()
    self:setRotation(0)

    -- away from the source; straight back from the facing direction if there's no source
    local dir
    if source and source.x ~= self.x then
        dir = self.x < source.x and -1 or 1
    else
        dir = self.globalFlip == 1 and 1 or -1
    end
    self.xVelocity = dir * HIT_KNOCKBACK_X
    self.yVelocity = HIT_KNOCKBACK_Y
    self.grounded = false
    self.coyoteTimer = 0
    self.jumpBufferTimer = 0
    self.hitStunTimer = HIT_STUN_FRAMES
    self.slamRecoveryTimer = 0
    self:changeState("fall")

    HitStop.start(HIT_STOP_FRAMES)
    self.gameManager.camera:shake(HIT_SHAKE_MAGNITUDE, HIT_SHAKE_FRAMES)
    return true
end

-- Knockback: no input, just gravity and the push from the hit
function Player:updateHitStun()
    self.hitStunTimer -= 1
    self:applyGravity()
    if self.yVelocity > MAX_FALL_SPEED then
        self.yVelocity = MAX_FALL_SPEED
    end
    self.collision:moveAndCollide()
    if self.dead then return end
    if self.grounded then
        self:applyDrag(HIT_STUN_DRAG)
        if self.yVelocity > 0 then self.yVelocity = 0 end
    end
    if self.hitStunTimer <= 0 then
        self.doubleJumpAvailable = true
        if self.grounded then
            self:changeToIdleState()
        else
            self:changeToFallState()
        end
    end
end

-- Flickers the sprite while the post-hit immunity runs
function Player:updateInvulnerability()
    local health = self.health
    health:update()
    if health:isInvulnerable() then
        self:setVisible(math.floor(health.invulnerableTimer / HIT_FLICKER_INTERVAL) % 2 == 0)
    elseif not self:isVisible() then
        self:setVisible(true)
    end
end

-- Restores `amount` hearts (default 1). Returns how many were actually restored.
function Player:heal(amount)
    return self.health:heal(amount)
end

-- Heart-container upgrade: `amount` more max hearts (default 1), arriving full.
-- refill = true also tops up every other heart. Returns how many were added.
function Player:addMaxHealth(amount, refill)
    return self.health:increaseMax(amount, refill)
end

-- Collects one heart piece. Every HEART_PIECES_PER_CONTAINER of them adds a heart container.
-- Returns true when this piece completed a container.
function Player:addHeartPiece()
    self.heartPieces += 1
    if self.heartPieces < HEART_PIECES_PER_CONTAINER then
        return false
    end
    self.heartPieces = 0
    self:addMaxHealth(1)
    return true
end

-- Adds Haypile currency and pops a "+amount" above the player.
function Player:addHaypile(amount)
    self.haypile += amount
    FloatingAmount.show(self, amount)
end

function Player:die()
    if self.dead then
        return
    end
    self.health:empty() -- instant deaths (crushing) skip the hearts
    self:stopClimbing()
    self.roll:cancel()
    self.hitStunTimer = 0
    self.slamRecoveryTimer = 0
    self.slam.slamPhase = nil
    self.xVelocity = 0
    self.yVelocity = 0
    self.slam.powered = false
    self.dead = true
    self:setCollisionsEnabled(false)
    self:setVisible(false)
    DeathParticles.burst(self.x, self.y)
    self.gameManager.camera:shake(DEATH_SHAKE_MAGNITUDE, DEATH_SHAKE_FRAMES)
    pd.timer.performAfterDelay(DEATH_RESPAWN_DELAY, function()
        self.gameManager:respawnPlayer()
    end)
end

-- Goes through a door the player is standing in front of, if there is one
function Player:tryEnterDoor()
    if self.doorCooldown > 0 then return false end
    for _, s in ipairs(self:overlappingSprites()) do
        if s:isa(WarpDoor) and s:enter(self) then
            return true
        end
    end
    return false
end

-- Whether Up right now would try a door (used by the roll ball to let doors win over jumping)
function Player:isAtDoor()
    if self.doorCooldown > 0 then return false end
    for _, s in ipairs(self:overlappingSprites()) do
        if s:isa(WarpDoor) then
            return true
        end
    end
    return false
end

-- Freezes the player while a door opens and the screen fades
function Player:beginDoorEntry()
    self.inDoor = true
    self:stopClimbing()
    self.roll:cancel()
    self.xVelocity = 0
    self.yVelocity = 0
    self:changeToIdleState()
end

-- Cutscenes: input is ignored and the player can't be hurt, but they still slow to a stop,
-- fall and land, so locking mid-jump doesn't leave them hanging in the air.
function Player:lockControls()
    self.controlsLocked = true
    self:stopClimbing()
    self.roll:cancel()
    self.jumpBufferTimer = 0
    self.slamRecoveryTimer = 0
    self.slam.slamPhase = nil
    self.slam.powered = false
    self.flutter:cancelFlutterAndGlide()
    self:setRotation(0)
end

function Player:unlockControls()
    self.controlsLocked = false
end

function Player:updateLocked(wasGrounded, prevVy)
    self:applyDrag(0.4)
    self:applyGravity()
    self:handlePlayerFall()
    self.collision:moveAndCollide()
    self:onLanding(wasGrounded, prevVy)

    local state = self.currentState
    if self.grounded then
        if state ~= "idle" and state ~= "land" then
            if wasGrounded then self:changeToIdleState() else self:changeToLandState() end
        end
    elseif state ~= "fall" and self.yVelocity >= 0 then
        self:changeToFallState()
    end
end

-- After a slam lands: no input, and the sprite holds the frame it landed on until the lock
-- ends. Physics still runs so a moving or vanishing floor doesn't leave the player floating.
function Player:updateSlamRecovery(wasGrounded, prevVy)
    self.slamRecoveryTimer -= 1
    self:pauseAnimation()
    self:applyDrag(0.4)
    self:applyGravity()
    self:handlePlayerFall()
    self.collision:moveAndCollide()
    if self.dead then return end
    self:onLanding(wasGrounded, prevVy)

    if self.slamRecoveryTimer <= 0 then
        -- changeState() restarts the animation
        if self.grounded then
            self:changeToLandState()
        else
            self:changeToFallState()
        end
    end
end

-- The ball goes into a tunnel: hidden and out of reach until exitTunnel. It stays a
-- rolling ball the whole way, so it comes out still rolling.
function Player:enterTunnel(trip)
    self.inTunnel = trip
    self.xVelocity = 0
    self.yVelocity = 0
    self:setVisible(false)
    self:setCollisionsEnabled(false)
end

-- Out of the `exit` tunnel sprite (nil if its room isn't loaded), rolling at `xVelocity`.
-- `dy` is the way the mouth faces up or down: -1 pops the ball up as high as a jump,
-- 1 drops it out of a ceiling, 0 rolls it out along the floor. `entryDir`: 1 or -1, the
-- way the ball was rolling when it went in.
function Player:exitTunnel(exit, xVelocity, dy, entryDir)
    dy = dy or 0
    self.inTunnel = nil
    self.tunnelExit = exit
    self.xVelocity = xVelocity
    self.yVelocity = (dy < 0) and self.jumpVelocity or 0
    if xVelocity ~= 0 then
        self.globalFlip = (xVelocity < 0) and 1 or 0
    end
    self.roll:emergeFromTunnel(self, dy ~= 0, entryDir)
    self:setVisible(true)
    self:setCollisionsEnabled(true)
    self:kickUpDust(DustParticles.JUMP)
end

-- Forgets the tunnel just come out of once the ball is clear of it, so a two-way
-- tunnel doesn't swallow the ball straight back up
function Player:updateTunnelExit()
    local exit = self.tunnelExit
    if not exit then return end
    for _, s in ipairs(self:overlappingSprites()) do
        if s == exit then return end
    end
    self.tunnelExit = nil
end

function Player:endDoorEntry()
    self.inDoor = false
    self.doorCooldown = DOOR_COOLDOWN_FRAMES
end

-- Called by the scene while the screen is black during the respawn fade
function Player:revive()
    self.health:refill()
    self.hitStunTimer = 0
    self.slamRecoveryTimer = 0
    self:setVisible(true)
    self:setCollisionsEnabled(true)
    self.dead = false
end

function Player:changeToIdleState()
    self.flutter:refillFlutterFuel()
    self:changeState("idle")
end

function Player:changeToLandState()
    self.flutter:refillFlutterFuel()
    self:changeState("land")
end

-- physics helper functions
function Player:currentGravity()
    return self.yVelocity < 0 and RISE_GRAVITY or FALL_GRAVITY
end

function Player:applyGravity()
    self.yVelocity += self:currentGravity()
end

function Player:addGravityForce()
    self.yVelocity += self:currentGravity()
end

function Player:applyDrag(amount)
    if math.abs(self.xVelocity) <= amount or self.touchingWall then
        self.xVelocity = 0
        return
    end
    self.xVelocity -= amount * (self.xVelocity > 0 and 1 or -1)
end

-- Player fall logic
function Player:handlePlayerFall()
    if self.slam.slamPhase then
        return
    end
    if self.yVelocity > MAX_FALL_SPEED then
        self.yVelocity = MAX_FALL_SPEED
    end
end

-- Coyote timefal
function Player:checkForCoyoteTime()
    if self.grounded then
        self.coyoteTimer = COYOTE_FRAMES
    elseif self.coyoteTimer > 0 then
        self.coyoteTimer -= 1
    end
end

function Player:kickUpDust(style)
    DustParticles.puff(self.x, self.y + FEET_OFFSET_Y, style)
end

function Player:onLanding(wasGrounded, prevVy)
    if self.grounded and not wasGrounded and (prevVy or 0) >= LAND_DUST_MIN_FALL_SPEED then
        self:kickUpDust(DustParticles.LAND)
    end
    if self.grounded then
        if self.slam:isPowerSlamming() and self.gameManager then
            self.gameManager.camera:shake(SLAM_SHAKE_MAGNITUDE, SLAM_SHAKE_FRAMES)
        end
        if self.slam.slamPhase then
            self.slamRecoveryTimer = SLAM_RECOVERY_FRAMES
            self.jumpBufferTimer = 0 -- a jump pressed mid-slam shouldn't fire when the lock ends
        end
        self.slam.slamPhase = nil
        self.slam.powered = false
        self.flutter:handleLanding(wasGrounded)
        self.apexGliding = false
        self.apexGliderTimer = 0
    end
end
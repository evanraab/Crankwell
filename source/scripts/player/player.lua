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

-- jump properties
local SLAM_SHAKE_MAGNITUDE = 4 -- pixels
local SLAM_SHAKE_FRAMES = 8

-- death properties
local DEATH_RESPAWN_DELAY = 700 -- ms; long enough for the death particles to play out
local DOOR_COOLDOWN_FRAMES = 30 -- ~1s at 30fps before the player can use another door
local DEATH_SHAKE_MAGNITUDE = 3 -- pixels
local DEATH_SHAKE_FRAMES = 10

-- dust puffs
local LAND_DUST_MIN_FALL_SPEED = 2 -- px/frame; tiny drops (step-downs) don't kick up dust
local FEET_OFFSET_Y = 15 -- sprite centre to the bottom of the 32px frame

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

function Player:init(x, y, gameManager)
    self.gameManager = gameManager
    self.inventory = Inventory()

    -- state machine
    local playerImageTable = gfx.imagetable.new("images/Pika/player-table-32-32")
    Player.super.init(self, playerImageTable)

    self:addState("idle", 1, 1)
    self:addState("run", 2, 4, {tickStep = 4})
    self:addState("jump", 5, 6, {tickStep = 4})
    self:addState("fall", 6, 6)
    self:addState("land", 7, 8, {tickStep = 2, nextAnimation = "idle"}) -- plays once, then hands off to idle
    self:addState("flutter", 9, 12, {tickStep = 4})
    self:playAnimation()

    -- sprite stuff
    self:moveTo(x, y)
    self:setZIndex(Z_INDEXES.Player)
    self:setTag(TAGS.Player)
    -- Tight box around the drawn Pika art (which is inset inside the 32x32 frame cell),
    -- not the full cell -- a rect matching the cell size made the hitbox much larger than
    -- the visible character.
    self:setCollideRect(6, 8, 19, 23)
    self.collision = PlayerCollision(self)
    self.flutter = PlayerFlutter(self)
    self.slam = PlayerSlam(self, self.flutter)
    self.movement = PlayerMovement(self)
    self.apexGlide = PlayerApexGlide()
   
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

    -- doors
    self.inDoor = false
    self.doorCooldown = 0   -- frames until the player can use a door again

    -- coyote time
    self.coyoteTimer = 0

    -- Abilities
    self.doubleJumpAbility = false
    self.slamAbility = DEBUG_START_WITH_SLAM == false
    self:addSlamDebugMenuItem()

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

-- Grants an ability by its LDtk "Abilities" enum name (used by Ability pickups and chests).
function Player:grantAbility(name)
    if name == "DoubleJump" then
        self.doubleJumpAbility = true
    elseif name == "Slam" then
        self:unlockSlam()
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

    self:handleState()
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
        self:handleAirJumpInput()
    end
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

function Player:die()
    if self.dead then
        return
    end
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

-- Freezes the player while a door opens and the screen fades
function Player:beginDoorEntry()
    self.inDoor = true
    self.xVelocity = 0
    self.yVelocity = 0
    self:changeToIdleState()
end

function Player:endDoorEntry()
    self.inDoor = false
    self.doorCooldown = DOOR_COOLDOWN_FRAMES
end

-- Called by the scene while the screen is black during the respawn fade
function Player:revive()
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
        self.slam.slamPhase = nil
        self.slam.powered = false
        self.slam.slamPhase = nil
        self.flutter:handleLanding(wasGrounded)
        self.apexGliding = false
        self.apexGliderTimer = 0
    end
end
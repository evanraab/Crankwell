-- ROLL BALL (upgrade "RollBall")
-- On the ground, turning the crank curls the player into a ball (frame 18, the last of the sheet).
-- Clockwise always rolls right, counter-clockwise always rolls left, whichever way the
-- player was facing; the ball turns to face the way it's rolling.
-- The first half-turn or so is a wind-up: the ball spins in place, driven by the crank.
-- Once wound up it launches and keeps speeding up for as long as the crank keeps turning.
-- Reversing the crank brakes, then rolls the other way. Let go and it coasts to a stop.
-- Left/Right do nothing while in the ball. Up jumps as the ball: it keeps its speed and spin
-- through the air and lands still rolling (Up during the wind-up is a normal jump).
-- During a ball jump the crank does nothing until it has been stopped for a moment.
-- After that, cranking counter-clockwise uncurls into a slam and clockwise uncurls into a
-- flutter, the same as after a normal jump. Holding the crank steady (or cranking
-- straight through the jump) never triggers either by accident.
-- Down brakes hard and uncurls (in the air it just uncurls); the crank has to stop
-- before it can start another roll.
-- On slopes the ball speeds up downhill and slows down uphill, and with nothing cranking
-- it rolls back down. Leaving the top of a slope fast (into the air or over a peak)
-- launches it up and off, like a ramp; it stays a ball and lands still rolling.

local pd <const> = playdate
local gfx <const> = playdate.graphics

local ROLL_FRAME <const> = 22            -- sprite sheet frame used for the ball (the last one)
local ROLL_ANGLE_STEPS <const> = 16      -- pre-rotated images (22.5 degrees apart)

-- crank
local CRANK_SPEED_THRESHOLD <const> = 3  -- degrees/frame, either way, to count as cranking
local CRANK_GRACE_FRAMES <const> = 2     -- crank speed is jittery; ride out a slow frame

-- wind-up
-- Curling up takes a half turn of crank on the ground first, so a nudge of the crank
-- doesn't turn the player into a ball. That crank counts towards the wind-up below.
local CURL_ANGLE <const> = 180           -- degrees of crank (one way, net) before curling up
local CURL_RESET_FRAMES <const> = 6      -- frames with the crank still that start the count over
local WINDUP_ANGLE <const> = 300         -- degrees of crank (either way) before the ball takes off
local WINDUP_CANCEL_FRAMES <const> = 10  -- frames without cranking that cancel a wind-up
local WINDUP_SPIN_RATIO <const> = 1.0    -- visual spin per degree of crank while winding up
local WINDUP_DRAG <const> = 0.4          -- skid to a stop while winding up

-- rolling
local ROLL_START_SPEED <const> = 1.5     -- px/frame on launch
local ROLL_ACCEL_PER_DEGREE <const> = 0.025 -- speed gained per degree of crank per frame
local ROLL_MAX_ACCEL <const> = 0.4       -- cap on the above, so flailing the crank isn't instant
local ROLL_MAX_SPEED <const> = 6         -- px/frame (run is 3): the peak cranking can reach
-- Acceleration tapers off as the ball nears ROLL_MAX_SPEED: full at a standstill, down to
-- this share of it at the top, so speed builds fast early and eases into the peak.
-- Cranking hard, the peak takes ~1s from launch; a gentle crank ~2s.
local ROLL_ACCEL_TAPER_FLOOR <const> = 0.25
local ROLL_COAST_FRICTION <const> = 0.05 -- slowdown per frame while the crank is still
local ROLL_BRAKE <const> = 0.3           -- slowdown per frame while cranking against the roll
local ROLL_STOP_SPEED <const> = 0.3      -- below this, with no cranking, the roll ends
local ROLL_RADIUS <const> = 10           -- px; sets how fast the ball spins for its speed
local ROLL_DUST_SPEED <const> = 4        -- kicks up dust every few frames above this speed
local ROLL_DUST_INTERVAL <const> = 6
-- A wall only stops the ball once it has made no headway for this many frames in a row.
-- Climbing a slope onto the block at its top, the ball can touch that block's side for a
-- frame before the slope code lets it step up; stopping on that contact killed the roll.
local WALL_BLOCKED_FRAMES <const> = 2
local WALL_BLOCKED_PROGRESS <const> = 0.5 -- px moved this frame that still counts as blocked
local WALL_BONK_SPEED <const> = 4        -- hitting a wall faster than this shakes the camera
local WALL_BONK_SHAKE <const> = 2
local WALL_BONK_SHAKE_FRAMES <const> = 5
local DOWN_BRAKE_KEEP <const> = 0.3      -- share of the roll speed kept when Down uncurls it
                                         -- (normal ground deceleration stops the rest)

-- slopes (45 degrees, see scripts/environment/slopes.lua)
-- Gravity along a slope, px/frame per frame. Climbing is gentler than descending so a
-- fast ball carries its speed up a ramp: cranking hard holds ~6 up a 5-tile ramp, and
-- coasting up one from top speed still reaches the top at ~3 (just enough to launch).
local SLOPE_GRAVITY_UP <const> = 0.08    -- slowing the ball while it rolls uphill
local SLOPE_GRAVITY_DOWN <const> = 0.18  -- speeding it up downhill (and rolling it back)
local ROLL_MAX_SLOPE_SPEED <const> = 8   -- downhill can push past ROLL_MAX_SPEED up to this
local RAMP_LAUNCH_MIN_SPEED <const> = 3  -- slower than this off a slope top just drops off
local RAMP_LAUNCH_RATIO <const> = 1.0    -- upward speed on launch, as a share of the roll speed
                                         -- (1.0 = straight on along a 45 degree ramp: ~35px
                                         -- of height at top speed, ~10px at 3)

-- ball jump (same height as the normal jump: Player.jumpVelocity)
local BALL_REARM_STILL_FRAMES <const> = 5 -- frames the crank must be still in a ball jump
                                           -- before it can slam or flutter
-- A ball jump uncurls into a normal jump after this many frames (a ramp launch stays a
-- ball). If the crank hasn't stopped yet, flutter and slam stay locked until it does.
local BALL_JUMP_UNCURL_FRAMES <const> = 12
local JUMP_CUT_VELOCITY <const> = -2.5   -- max upward speed once Up is released

local MAX_FALL_SPEED <const> = 12

-- The ball image is drawn rotated around its middle, so it rolls
-- instead of wobbling. Point (16, 23) of the 32x32 frame goes to the middle of a 36x36
-- canvas, with room to spare so nothing clips. The sprite's collide rect is the normal
-- one (6, 11, 19, 20 in the 32x32 frame), moved so it stays in the same world spot.
local CANVAS <const> = 36
local PIVOT_X <const>, PIVOT_Y <const> = 16, 23
local ROLL_CENTER_Y <const> = PIVOT_Y - 16 -- pivot is this far below player.y
local NORMAL_COLLIDE <const> = { 6, 11, 19, 20 } -- must match Player:init
local ROLL_COLLIDE <const> = {
    NORMAL_COLLIDE[1] + (CANVAS / 2 - PIVOT_X),
    NORMAL_COLLIDE[2] + (CANVAS / 2 - PIVOT_Y),
    NORMAL_COLLIDE[3],
    NORMAL_COLLIDE[4],
}
-- sprite centre (normalised) that keeps player.x/y where they are for a 32x32 frame
local ROLL_ANCHOR_X <const> = 0.5
local ROLL_ANCHOR_Y <const> = (CANVAS / 2 - ROLL_CENTER_Y) / CANVAS

-- rollImages[flip][step], built once on first use
local rollImages = nil

local function buildRollImages(imagetable)
    rollImages = {}
    local frame = imagetable:getImage(ROLL_FRAME)
    for _, flip in ipairs({ gfx.kImageUnflipped, gfx.kImageFlippedX }) do
        -- flip first, then rotate, so a left-facing ball still spins the way it rolls
        local base = gfx.image.new(CANVAS, CANVAS)
        gfx.pushContext(base)
        local px = (flip == gfx.kImageFlippedX) and (32 - PIVOT_X) or PIVOT_X
        frame:draw(CANVAS / 2 - px, CANVAS / 2 - PIVOT_Y, flip)
        gfx.popContext()

        local set = {}
        for step = 0, ROLL_ANGLE_STEPS - 1 do
            local img = gfx.image.new(CANVAS, CANVAS)
            gfx.pushContext(img)
            base:drawRotated(CANVAS / 2, CANVAS / 2, step * 360 / ROLL_ANGLE_STEPS)
            gfx.popContext()
            set[step] = img
        end
        rollImages[flip] = set
    end
end

local function sign(v)
    if v > 0 then return 1 elseif v < 0 then return -1 end
    return 0
end

--- @class PlayerRoll
--- @overload fun(...): PlayerRoll
PlayerRoll = {}
class('PlayerRoll').extends()

function PlayerRoll:init(player)
    self.player = player
    self.phase = nil        -- nil, "windup" or "rolling"
    self.windupAngle = 0
    self.idleFrames = 0     -- frames in a row without cranking
    self.crankDir = 0       -- 1 clockwise, -1 counter-clockwise, 0 not cranking
    self.crankGrace = 0
    -- out of a tunnel facing against the crank: the crank direction (1/-1) that pushes the
    -- ball the way it came out. The crank stays mirrored like this until the ball comes to
    -- a stop with the crank still, or uncurls. nil otherwise.
    self.crankMirror = nil
    self.restartBlocked = false -- after a Down brake, until the crank stops turning
    self.inAir = false      -- jumped as the ball; lands still rolling
    self.stillFrames = 0    -- frames in a row the crank has been still during a ball jump
    self.armed = false      -- crank stopped mid ball jump: slam and flutter are allowed
    self.jumpCut = false    -- this airborne stretch is a ball jump (releasing Up cuts it)
    self.spinAngle = 0      -- visual rotation, degrees
    self.dustTimer = 0
    self.blockedFrames = 0  -- frames in a row a wall has stopped the ball moving
    self.curlAngle = 0      -- net crank on the ground towards curling up
    self.curlStillFrames = 0
    if not rollImages then
        buildRollImages(player.imagetable)
    end
end

function PlayerRoll:isRolling()
    return self.phase ~= nil
end

function PlayerRoll:canStart(player)
    if not player.rollAbility or not player.grounded then return false end
    local state = player.currentState
    if state ~= "idle" and state ~= "run" and state ~= "land" then return false end
    return true
end

-- Adds this frame's crank towards curling up. Returns true once it's enough.
function PlayerRoll:updateCurlCount(crank)
    if math.abs(crank) > CRANK_SPEED_THRESHOLD then
        self.curlStillFrames = 0
    else
        self.curlStillFrames += 1
        if self.curlStillFrames >= CURL_RESET_FRAMES then
            self.curlAngle = 0
        end
    end
    self.curlAngle += crank -- net, so cranking back and forth doesn't add up
    return math.abs(self.curlAngle) >= CURL_ANGLE
end

-- Which way the crank is turning (1 clockwise, -1 counter-clockwise, 0 still), holding the
-- last direction for a couple of slow frames so jitter doesn't stutter the roll
function PlayerRoll:sampleCrankDir(crank)
    if math.abs(crank) > CRANK_SPEED_THRESHOLD then
        self.crankDir = sign(crank)
        self.crankGrace = CRANK_GRACE_FRAMES
    elseif self.crankGrace > 0 and sign(crank) ~= -self.crankDir then
        self.crankGrace -= 1
    else
        self.crankDir = 0
        self.crankGrace = 0
    end
    return self.crankDir
end

-- Swap to the ball sprite: bigger rotated canvas, collide rect moved to stay put
function PlayerRoll:enterBallSprite(player)
    player:changeState("roll")
    player:pauseAnimation() -- the ball image is set by hand every frame
    player:setCenter(ROLL_ANCHOR_X, ROLL_ANCHOR_Y)
    player:setCollideRect(table.unpack(ROLL_COLLIDE))
    self:drawBall(player)
end

function PlayerRoll:exitBallSprite(player)
    player:setCenter(0.5, 0.5)
    player:setCollideRect(table.unpack(NORMAL_COLLIDE))
end

function PlayerRoll:drawBall(player)
    local step = math.floor(self.spinAngle / (360 / ROLL_ANGLE_STEPS) + 0.5) % ROLL_ANGLE_STEPS
    local flip = (player.globalFlip == 1) and gfx.kImageFlippedX or gfx.kImageUnflipped
    player:setImage(rollImages[flip][step])
end

-- Coming out of a tunnel: a rolling ball, whatever it was doing going in (the crank
-- doesn't need winding up again). `airborne`: out of an up- or down-facing tunnel, so the
-- ball is in the air (still curled up, like after a ball jump) instead of on the floor.
-- `entryDir`: 1 or -1, the way the ball was rolling when it went in.
function PlayerRoll:emergeFromTunnel(player, airborne, entryDir)
    self.phase = "rolling"
    self.inAir = false
    self.jumpCut = false
    self.blockedFrames = 0
    self.idleFrames = 0
    player.grounded = not airborne
    player.touchingGround = not airborne
    -- the crank was driving the ball into the entrance (clockwise for rightwards); if the
    -- exit sends it back the other way, mirror the crank so the same cranking keeps it
    -- going out instead of rolling it straight back in
    local outDir = sign(player.xVelocity)
    self.crankMirror = nil
    if not airborne and entryDir and outDir ~= 0 and outDir ~= entryDir then
        self.crankMirror = entryDir
    end
    -- always leaves as an airborne ball, so with no floor under the exit it flies out
    -- still curled up instead of uncurling inside the tunnel tile (where the uncurled
    -- player would be inside a solid and get shoved out, maybe through the wall behind).
    -- With floor under it, it lands on the next frame and rolls on.
    player.coyoteTimer = 0
    self:startAirborne(player, false)
    self:drawBall(player)
end

-- Ends the roll without picking a new state: callers set the state they want.
-- Safe to call when not rolling.
function PlayerRoll:cancel()
    if not self.phase then return end
    self.phase = nil
    self.inAir = false
    self.crankMirror = nil
    self:exitBallSprite(self.player)
end

-- Ends the roll and hands back to the normal states
function PlayerRoll:finish(player)
    self:cancel()
    if player.grounded then
        if player.xVelocity ~= 0 then
            player:changeStateToRun()
        else
            player:changeToIdleState()
        end
    else
        player:changeToFallState()
    end
end

-- The ball leaves the ground and stays curled up (a ball jump or a ramp launch).
-- `jumpCut`: releasing Up cuts the rise short, as with a normal jump.
function PlayerRoll:startAirborne(player, jumpCut)
    self.inAir = true
    self.jumpCut = jumpCut
    self.stillFrames = 0
    self.airFrames = 0
    self.armed = false
    player.slam.slamFlutterGraceTimer = 0 -- a flutter from before the roll isn't recent
end

-- After a ball jump uncurls, flutter and slam stay locked (player.crankLocked) until the
-- crank has been still for a moment, or the player lands. Called every frame by Player.
function PlayerRoll:updateCrankLock(player)
    if not player.crankLocked then return end
    if player.grounded then
        player.crankLocked = false
        return
    end
    if math.abs(CrankChangeThisFrame()) <= CRANK_SPEED_THRESHOLD then
        self.stillFrames += 1
    else
        self.stillFrames = 0
    end
    if self.stillFrames >= BALL_REARM_STILL_FRAMES then
        player.crankLocked = false
        player.slam:resetCrankWindow() -- only cranking from here on counts
    end
end

-- Which way the slope under the player rises: 1 right, -1 left, 0 flat (or in the air)
function PlayerRoll:slopeRiseDir(player)
    if not player.collision.onSlope then return 0 end
    local _, kind = Slopes.surfaceBelow(player.x, player:feetY())
    if kind == "SlopeUR" then return 1 end
    if kind == "SlopeUL" then return -1 end
    return 0
end

-- Runs in place of the normal state handling. Returns true if it handled this frame.
function PlayerRoll:update(player, wasGrounded, prevVy)
    if not self.phase then
        -- braking out with Down while still cranking shouldn't curl straight back up
        if self.restartBlocked then
            if math.abs(CrankChangeThisFrame()) > CRANK_SPEED_THRESHOLD then return false end
            self.restartBlocked = false
        end
        if not self:canStart(player) then
            self.curlAngle = 0
            self.curlStillFrames = 0
            return false
        end
        local crank = CrankChangeThisFrame()
        if not self:updateCurlCount(crank) then return false end
        self.phase = "windup"
        -- the crank so far counts towards the wind-up (which adds this frame's crank itself)
        self.windupAngle = self.curlAngle - crank
        self.curlAngle = 0
        self.curlStillFrames = 0
        self.idleFrames = 0
        self.spinAngle = 0
        self.crankDir = 0
        self.crankGrace = 0
        self.blockedFrames = 0
        self:enterBallSprite(player)
    end

    -- Down brakes hard and uncurls. The ground handling runs this frame too, so Down at
    -- the top of a ladder still climbs down it. In the air it uncurls into a fall, keeping
    -- the speed, so flutter, slam and double jump are available again.
    if pd.buttonJustPressed(pd.kButtonDown) then
        if self.inAir then
            self:cancel()
            self.restartBlocked = true
            player:changeToFallState()
            return true
        end
        self:cancel()
        self.restartBlocked = true
        player.xVelocity *= DOWN_BRAKE_KEEP
        if math.abs(player.xVelocity) >= 1 then
            player:kickUpDust(DustParticles.LAND)
        end
        player:changeStateToRun()
        return false
    end

    -- Up: doors and ladders win (uncurl into "run" and let the ground handling take the
    -- press this frame). Otherwise a rolling ball jumps and stays a ball; during the
    -- wind-up it's a normal jump.
    local jumped = false
    if pd.buttonJustPressed(pd.kButtonUp) and not self.inAir then
        if self.phase == "windup" or player:isAtDoor() or player:findLadderToClimbUp() then
            self:cancel()
            player:changeStateToRun()
            return false
        end
        self:startAirborne(player, true)
        jumped = true
        player.yVelocity = player.jumpVelocity
        player.coyoteTimer = 0
        player:kickUpDust(DustParticles.JUMP)
    end

    local crank = CrankChangeThisFrame()
    local crankDir = self:sampleCrankDir(crank)
    local cranking = crankDir ~= 0
    -- the way the crank pushes the ball: clockwise right, unless mirrored after a tunnel
    local pushDir = self.crankMirror and -crankDir or crankDir
    if cranking then
        self.idleFrames = 0
    else
        self.idleFrames += 1
    end

    -- slam or flutter out of a ball jump, once the crank has been stopped for a moment
    if self.inAir and not jumped then
        if not self.armed then
            if math.abs(crank) <= CRANK_SPEED_THRESHOLD then
                self.stillFrames += 1
            else
                self.stillFrames = 0
            end
            if self.stillFrames >= BALL_REARM_STILL_FRAMES then
                self.armed = true
                player.slam:resetCrankWindow() -- only cranking from here on counts
            end
        else
            -- counter-clockwise: the normal slam (same crank check as from a regular jump)
            if player.slamAbility and player.slam:crankWantsSlam(true) then
                self:cancel()
                player.slam:start(player, player.flutter)
                return true
            end
            -- clockwise: uncurl and let the normal air handling flutter this frame. Like a
            -- normal jump, the flutter itself starts at the apex or once falling.
            if crank > CRANK_SPEED_THRESHOLD then
                self:cancel()
                player.flutter:resetForJump()
                player:changeState(player.yVelocity < 0 and "jump" or "fall")
                return false 
            end
        end

        -- a ball jump uncurls into a normal jump after a moment
        self.airFrames += 1
        if self.jumpCut and self.airFrames >= BALL_JUMP_UNCURL_FRAMES then
            local stillFrames = self.stillFrames
            local armed = self.armed
            self:cancel()
            player.flutter:resetForJump()
            player:changeState(player.yVelocity < 0 and "jump" or "fall")
            if not armed then
                -- still cranking from the roll: no flutter or slam until the crank stops
                player.crankLocked = true
                self.stillFrames = stillFrames
            end
            return false
        end
    end

    if self.phase == "windup" then
        player:applyDrag(WINDUP_DRAG)
        -- net crank, so winding one way then the other doesn't add up
        self.windupAngle += crank
        self.spinAngle += crank * WINDUP_SPIN_RATIO
        if self.idleFrames > WINDUP_CANCEL_FRAMES then
            self:finish(player)
            return true
        end
        if math.abs(self.windupAngle) >= WINDUP_ANGLE then
            self.phase = "rolling"
            player.xVelocity = sign(self.windupAngle) * ROLL_START_SPEED
            player:kickUpDust(DustParticles.JUMP)
        end
    elseif not self.inAir then
        -- clockwise (+) pushes right, counter-clockwise (-) pushes left
        self:updateRollingSpeed(player, crank, pushDir, self:slopeRiseDir(player))
        if player.xVelocity == 0 and crankDir == 0 then
            -- stopped and not cranking: back to clockwise = right. (Cranking the other way
            -- also passes through 0 as it brakes and turns the ball round; that keeps the
            -- mirror, so reversing the crank reverses the ball.)
            self.crankMirror = nil
        end
    end
    -- in the air the ball keeps its speed: the crank doesn't change it

    -- face the way the ball is going (while winding up, the way it's about to go)
    local dir = sign(player.xVelocity)
    if self.phase == "windup" then dir = sign(self.windupAngle) end
    if dir ~= 0 then
        player.globalFlip = (dir < 0) and 1 or 0
    end

    -- variable jump height, like the normal jump (a ramp launch can't be cut short)
    if self.inAir and self.jumpCut and not pd.buttonIsPressed(pd.kButtonUp)
        and player.yVelocity < JUMP_CUT_VELOCITY then
        player.yVelocity = JUMP_CUT_VELOCITY
    end

    -- rolling up a slope fast enough to launch off its top (checked after the move)
    local climbing = self.phase == "rolling" and not self.inAir
        and self:slopeRiseDir(player) == sign(player.xVelocity)
        and math.abs(player.xVelocity) >= RAMP_LAUNCH_MIN_SPEED
    local launchVy = climbing and -math.abs(player.xVelocity) * RAMP_LAUNCH_RATIO or nil

    -- physics (the jump frame skips gravity, like the normal jump)
    if not jumped then player:applyGravity() end
    if player.yVelocity > MAX_FALL_SPEED then
        player.yVelocity = MAX_FALL_SPEED
    end
    local speedBefore = math.abs(player.xVelocity)
    local xBefore = player.x
    player.collision:moveAndCollide()
    if player.dead or not self.phase then return true end -- hit a hazard
    if player.inTunnel then return true end -- rolled into a tunnel: it moves us from here
    player:onLanding(wasGrounded, prevVy)

    -- a real wall: touching it and getting nowhere for a few frames. Until then the ball
    -- keeps its speed, so a one-frame snag (like a slope's top step) doesn't stop it.
    if player.touchingWall and self.phase == "rolling"
        and math.abs(player.x - xBefore) < WALL_BLOCKED_PROGRESS then
        self.blockedFrames += 1
    else
        self.blockedFrames = 0
    end
    if self.blockedFrames >= WALL_BLOCKED_FRAMES then
        if speedBefore >= WALL_BONK_SPEED and player.gameManager then
            player.gameManager.camera:shake(WALL_BONK_SHAKE, WALL_BONK_SHAKE_FRAMES)
        end
        player.xVelocity = 0
        self.blockedFrames = 0
    end

    -- went over a peak: the slope now falls away the way the ball was climbing
    if launchVy and player.grounded and self:slopeRiseDir(player) == -sign(player.xVelocity) then
        player.grounded = false
        player.touchingGround = false
    end

    if self.inAir and player.touchingCeiling and player.yVelocity < 0 then
        player.yVelocity = 0
    end

    if player.grounded then
        if player.yVelocity > 0 then player.yVelocity = 0 end
        self.inAir = false -- a ball jump landed: keep rolling
    elseif not self.inAir then
        if launchVy then
            -- off the top of a slope: launch, staying a ball like a ball jump, so the crank
            -- has to stop before it can flutter or slam, and it lands still rolling
            player.yVelocity = launchVy
            player.coyoteTimer = 0
            player:kickUpDust(DustParticles.JUMP)
            self:startAirborne(player, false)
        else
            -- rolled off a ledge: uncurl and fall, carrying the speed
            self:finish(player)
            return true
        end
    end

    -- stopped and not cranking on flat ground: uncurl (on a slope it rolls back down)
    if self.phase == "rolling" and player.grounded and not cranking and player.xVelocity == 0
        and self:slopeRiseDir(player) == 0 then
        self:finish(player)
        return true
    end

    -- spin with the distance actually travelled
    if self.phase == "rolling" then
        self.spinAngle += math.deg(player.xVelocity / ROLL_RADIUS)
        if not self.inAir then self:kickUpRollDust(player) end
    end
    self.spinAngle %= 360
    self:drawBall(player)
    return true
end

-- `target` is the direction the crank is pushing the ball: 1 right, -1 left, 0 none.
-- `rise` is the way the slope underneath rises (0 on flat ground).
function PlayerRoll:updateRollingSpeed(player, crank, target, rise)
    local vx = player.xVelocity
    local movingDir = sign(vx)

    if target == 0 then
        -- crank still: coast
        vx = movingDir * math.max(0, math.abs(vx) - ROLL_COAST_FRICTION)
    elseif movingDir ~= 0 and movingDir ~= target then
        -- cranking against the roll: brake before rolling the other way
        vx = movingDir * math.max(0, math.abs(vx) - ROLL_BRAKE)
    else
        local accel = math.min(ROLL_MAX_ACCEL, math.abs(crank) * ROLL_ACCEL_PER_DEGREE)
        accel *= math.max(ROLL_ACCEL_TAPER_FLOOR, 1 - math.abs(vx) / ROLL_MAX_SPEED)
        local speed = math.max(math.abs(vx), ROLL_START_SPEED * 0.5)
        if speed < ROLL_MAX_SPEED then
            speed = math.min(ROLL_MAX_SPEED, speed + accel)
        else
            -- faster than cranking can go (from a downhill): ease back, don't snap to the cap
            speed = math.max(ROLL_MAX_SPEED, speed - ROLL_COAST_FRICTION)
        end
        vx = target * speed
    end

    if rise ~= 0 then
        -- gravity pulls the ball down the slope, crank or no crank
        local uphill = sign(vx) == rise
        vx -= rise * (uphill and SLOPE_GRAVITY_UP or SLOPE_GRAVITY_DOWN)
        vx = math.max(-ROLL_MAX_SLOPE_SPEED, math.min(ROLL_MAX_SLOPE_SPEED, vx))
    elseif math.abs(vx) < ROLL_STOP_SPEED and target == 0 then
        vx = 0
    end
    player.xVelocity = vx
end

function PlayerRoll:kickUpRollDust(player)
    if math.abs(player.xVelocity) < ROLL_DUST_SPEED then
        self.dustTimer = 0
        return
    end
    self.dustTimer -= 1
    if self.dustTimer <= 0 then
        self.dustTimer = ROLL_DUST_INTERVAL
        player:kickUpDust(DustParticles.LAND)
    end
end

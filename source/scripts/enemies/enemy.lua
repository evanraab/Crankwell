local gfx <const> = playdate.graphics
local ldtk <const> = LDtk
local enemyImage <const> = gfx.image.new("images/enemies/enemy")


--- @class Enemy : AnimatedSprite
--- @overload fun(...): Enemy
Enemy = {}
class("Enemy").extends(AnimatedSprite)

Enemy.DEFAULT_SHEET = "images/enemies/enemy-table-32-32"
Enemy.STUN_FRAMES = 45  -- ~1.5s at Playdate's default 30 fps
Enemy.ART_FACING = 1   -- 1 = art faces right, -1 = art faces left
Enemy.TILE_SIZE = 20
Enemy.WALKS_SLOPES = false -- subclasses can default this on; the LDtk `walksSlopes` field overrides it
-- x, y, w, h relative to the sprite's top-left; subclasses with different art override this
Enemy.COLLIDE_RECT = { 6, 12, 20, 18 }
Enemy.DEATH_FX = DeathParticles.ENEMY  -- particle style for the death burst; subclasses can override

-- Set by GameScene: called with (enemy, itemSprite) when a death drop is spawned, so the
-- scene can track the item with the enemy's level and remove it when the level unloads.
Enemy.onItemDropped = nil

-- Random drop table rolled on death (scripts/items/drops.lua). Subclasses turn it off with
-- "none": setting nil would just fall back to this value.
Enemy.DROP_TABLE = "common"


function Enemy:init(x, y, entity, sheetPath)
    self:setZIndex(Z_INDEXES.Enemy)
    local imageTable = gfx.imagetable.new(sheetPath or Enemy.DEFAULT_SHEET)
    Enemy.super.init(self, imageTable)

    self:setupAnimations()
    self:playAnimation()

    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:add()
    -- Collision Config
    self:setTag(TAGS.Enemy)
    self:setCollideRect(table.unpack(self.COLLIDE_RECT))

    self.canHurtPlayer = true
    self.stunFrames = 0

    self.x = x
    self.y = y
    local fields = entity.fields
    -- entity.fields persists for the session: `killed` and `drop` are stored here so they survive level reloads
    self.entityFields = fields
    self.jumpProtected = false; -- check this true if this enemy can only be hurt by slam

    self.xVelocity = fields.xVelocity or 1.5
    self.yVelocity = fields.yVelocity or 0
    self.affectedByGravity = self.yVelocity == 0
    self.fallSpeed = 0

    -- Slope walking (see scripts/environment/slopes.lua). Off unless the LDtk Bool field
    -- `walksSlopes` is set, or a subclass sets WALKS_SLOPES. Only ground walkers can use it.
    local walksSlopes = fields.walksSlopes
    if walksSlopes == nil then walksSlopes = self.WALKS_SLOPES end
    self.walksSlopes = walksSlopes and self.affectedByGravity or false
    self.onSlope = false
    self.feetBeforeMove = 0

    self.maxDistance = fields.maxDistance
    self:resetDistanceTraveled()
    self.isLedgeEnemy = fields.isLedgeEnemy
    self.recovering = false

    self.patrolAxis = patrolAxis or "x"   -- "x", "y", or "both"

    self.triggerId = fields.triggerId ~= "" and fields.triggerId or nil
    if fields.hidden and not fields.revealed then
        self:enterHiding()
    end
end

-- Hidden enemies (ambushes) -------------------------------------------------------------
-- LDtk fields on any enemy:
--   hidden        (Bool)    starts invisible and harmless until revealed
--   triggerId     (String)  empty: reveals when the player enters the room.
--                           otherwise: reveals when an AmbushTrigger with the same id fires
--                           (in the same room)
--   revealStyle   (String)  "rise" (default): comes up out of the floor
--                           "drop": falls in from above
--   revealDistance (Float)  tiles it travels while appearing; default 2 (rise) / 5 (drop)
-- Once revealed it stays revealed (entity.fields.revealed), even after the room reloads.
Enemy.RISE_SPEED = 1.5
Enemy.DROP_GRAVITY = 0.6
Enemy.DROP_MAX_SPEED = 8
-- below the tile layers (z >= 0) and above the Background layer (-1000), so the floor or
-- ceiling the enemy appears from covers it
Enemy.REVEAL_Z = -500

-- Set by GameScene.setActiveLevel; room-triggered enemies reveal when theirs matches
Enemy.activeLevel = nil

function Enemy:enterHiding()
    self.hiddenState = "hidden"
    self:setVisible(false)
    self:setCollisionsEnabled(false)
    -- an instance `update` replaces the class one, so the subclass logic (patrol, shooting,
    -- ledge checks...) is skipped entirely until the enemy is revealed
    self.update = Enemy.updateHidden
end

function Enemy:updateHidden()
    if self.hiddenState == "hidden" then
        -- no triggerId: the room itself is the trigger
        if not self.triggerId and self.levelName == Enemy.activeLevel then
            self:reveal()
        end
        return
    end

    self:updateAnimation()
    local x, y = self:getPosition()
    if self.revealStyle == "drop" then
        self.revealSpeed = math.min(self.revealSpeed + Enemy.DROP_GRAVITY, Enemy.DROP_MAX_SPEED)
        y = math.min(y + self.revealSpeed, self.homeY)
    else
        y = math.max(y - Enemy.RISE_SPEED, self.homeY)
    end
    self:moveTo(x, y)
    if y == self.homeY then
        self:finishReveal()
    end
end

function Enemy:reveal()
    if self.hiddenState ~= "hidden" then return end
    self.hiddenState = "revealing"
    self.entityFields.revealed = true

    local x, y = self:getPosition()
    self.homeX, self.homeY = x, y
    local fields = self.entityFields
    self.revealStyle = fields.revealStyle == "drop" and "drop" or "rise"
    if self.revealStyle == "drop" then
        self.revealSpeed = 0
        y -= (fields.revealDistance or 5) * Enemy.TILE_SIZE
    else
        local _, height = self:getSize()
        y += math.min(height, (fields.revealDistance or 2) * Enemy.TILE_SIZE)
    end
    self:setZIndex(Enemy.REVEAL_Z)
    self:moveTo(x, y)
    self:setVisible(true)
end

function Enemy:finishReveal()
    self.hiddenState = nil
    self.update = nil -- back to the class update
    self:setZIndex(Z_INDEXES.Enemy)
    self:setCollisionsEnabled(true)
end

-- Reveals every hidden enemy in the active room that listens for `triggerId`
function Enemy.revealGroup(triggerId)
    for _, s in ipairs(gfx.sprite.getAllSprites()) do
        if s.hiddenState == "hidden" and s.triggerId == triggerId
        and s.levelName == Enemy.activeLevel then
            s:reveal()
        end
    end
end

function Enemy:getPlayer()
    if not self.player then
        for _, s in ipairs(gfx.sprite.getAllSprites()) do
            if s:getTag() == TAGS.Player then
                self.player = s
                break
            end
        end
    end
    return self.player
end

function Enemy:update()
    self:updateStun()
    self:updateMovement()
    self:updateFacing()
    self:updateAnimation()
end

function Enemy:applyGravity()
    if self.affectedByGravity then
        self.fallSpeed = math.min(self.fallSpeed + 0.5, 6)
        self.yVelocity = self.fallSpeed
    end
end

function Enemy:updateMovement()
    local prevX, prevY = self:getPosition()
    self:applyGravity()
    local hitWall = self:moveAndCollide(prevX, prevY)
    if hitWall then
        self:onHitWall()
        return
    end
    self:afterMove(prevX, prevY) -- called if enemy subclass needs for additional functionality
end

function Enemy:updateFacing()
    -- keep the old facing while stopped (stunned, hurt) so the sprite doesn't snap back
    if self.xVelocity == 0 then return end
    self:setFacing(self.xVelocity < 0 and 1 or -1)
end

function Enemy:setFacing(dir)
    if dir == self.facing then return end
    self.facing = dir

    local flip = (dir ~= self.ART_FACING) and gfx.kImageFlippedX or gfx.kImageUnflipped
    for _, state in pairs(self.states) do
        state.flip = flip
    end
    self:setImageFlip(flip)
end

function Enemy:onHitWall()
    self.xVelocity *= -1
    if not self.affectedByGravity then self.yVelocity *= -1 end
    self:resetDistanceTraveled()
end

-- No-op by default; subclasses use it for patrol limits, ledge checks, etc.
function Enemy:afterMove(prevX, prevY) end

-- Enemies never leave the room they spawned in (set as self.levelName by GameScene). Pulls a
-- goal position back so the collide rect stays inside the room; the third return is true
-- if it had to, which the caller treats like hitting a wall so the enemy turns around.
-- A future enemy that may cross rooms can set `canLeaveRoom = true`.
function Enemy:clampToRoom(goalX, goalY)
    if self.canLeaveRoom or not self.levelName then return goalX, goalY, false end
    local room = ldtk.get_rect(self.levelName)
    if not room then return goalX, goalY, false end

    local rx, ry, rw, rh = self:getCollideBounds()
    local minX, maxX = room.x - rx, room.x + room.width - rx - rw
    local minY, maxY = room.y - ry, room.y + room.height - ry - rh
    local x = math.max(minX, math.min(maxX, goalX))
    local y = math.max(minY, math.min(maxY, goalY))
    return x, y, (x ~= goalX) or (y ~= goalY)
end

-- Moves the sprite, resolves collisions, returns true if a wall was hit
function Enemy:moveAndCollide(prevX, prevY)
    local wasGrounded = self.onGround
    self.feetBeforeMove = self:feetY()
    local goalX, goalY, hitBorder = self:clampToRoom(prevX + self.xVelocity, prevY + self.yVelocity)
    local _, _, collisions, length = self:moveWithCollisions(goalX, goalY)
    local hitWall = hitBorder
    self.onGround = false

    for i = 1, length do
        local collision = collisions[i]
        local tag = collision.other:getTag()
        -- own bullets (ProjectileEnemy) are overlaps, not walls to turn around at
        if tag ~= TAGS.Player and tag ~= TAGS.Pickup and collision.other.owner ~= self then
            if collision.normal.y ~= 0 and self.affectedByGravity then
                self.fallSpeed = 0
                self.yVelocity = 0
                if collision.normal.y == -1 then
                    self.onGround = true
                    if collision.other:getTag() == TAGS.Platform then
                        collision.other:addRider(self)
                    end
                end
            elseif collision.normal.x ~= 0 or not self.affectedByGravity then
                hitWall = true
            end
        end
    end
    if self.walksSlopes then self:snapToSlopes(wasGrounded) end
    return hitWall
end

-- y of the bottom edge of the collide rect
function Enemy:feetY()
    local _, y = self:getPosition()
    local rect = self:getCollideRect()
    return y + rect.y + rect.height
end

-- Walking up a slope, the hitbox's uphill side reaches the block at the top of the slope
-- while the feet are still lower than that block's top. Let the enemy pass into a wall whose
-- top is just above its feet; snapToSlopes then lifts it onto it (same trick as the player,
-- see PlayerCollision:isSlopeStep). Taller walls still block.
function Enemy:isSlopeStep(other)
    -- level walls are the untagged sprites. `other.isWall` can't be used here: the field set
    -- in GameScene isn't there on the sprite handed to a collision callback (see IsSolidSprite)
    if not (self.onSlope and other:getTag() == 0) then return false end
    local _, spriteY = other:getBounds()
    local rect = other:getCollideRect() -- relative to the sprite, like self's rect elsewhere
    if not rect then return false end
    local top = spriteY + rect.y
    local step = self:getCollideRect().width / 2 + 2
    return top < self.feetBeforeMove and top >= self.feetBeforeMove - step
end

-- Slope tiles have no wall sprite, so after moving, put the feet on the diagonal: lift
-- them when they've sunk into a slope (walking uphill) and pull them down when they were
-- grounded and the slope drops away (walking downhill). Mirrors PlayerCollision:snapToSlopes.
function Enemy:snapToSlopes(wasGrounded)
    local wasOnSlope = self.onSlope
    self.onSlope = false
    if self.yVelocity < 0 then return end

    local x, y = self:getPosition()
    local rect = self:getCollideRect()
    local feet = y + rect.y + rect.height
    local surface, kind = Slopes.surfaceBelow(x + rect.x + rect.width / 2, feet)
    if not surface then return end

    local onSlopeCell = Slopes.isSlope(kind)
    if not (onSlopeCell or wasOnSlope) then return end

    local gap = surface - feet -- > 0: ground is below the feet, < 0: feet are inside it
    local speedX = math.abs(self.xVelocity)
    if gap < 0 then
        if -gap > self.yVelocity + speedX + 2 then return end
    elseif gap > 0 then
        if not wasGrounded or gap > speedX + 2 then return end
    end

    self:moveTo(x, y + gap)
    self.yVelocity = 0
    self.fallSpeed = 0
    self.onGround = true
    self.onSlope = onSlopeCell
end

function Enemy:resetDistanceTraveled()
    self.distanceTraveled = 0
end

-- Called by the player when landing on this enemy with a normal jump.
-- Returns true if the player should bounce.
function Enemy:onStomped()
    if self.jumpProtected then
        self:stun(nil, false)
    else
        self:damageEnemy()
    end
    return true
end

-- Called by the player when power slamming onto this enemy.
-- Returns true if the player should bounce.
function Enemy:onSlammed()
    if self.jumpProtected then
        self:removeJumpProtection()
        self:stun(nil, true)
    else
        self:damageEnemy()
    end
    return true
end

function Enemy:removeJumpProtection()
    self.jumpProtected = false
end

function Enemy:isStunned()
    return self.stunFrames > 0
end

function Enemy:stun(frames, wasSlam)
    if not self:isStunned() and not self.recovering then
        self.savedXVelocity = self.xVelocity
        self.xVelocity = 0
    end
    self.canHurtPlayer = false
    self.stunFrames = frames or self.STUN_FRAMES
end

function Enemy:updateStun()
    if self.stunFrames > 0 then
        self.stunFrames -= 1
        if self.stunFrames == 0 then
            self:recoverFromStun()
        end
    end
end

function Enemy:recoverFromStun()
    self.stunFrames = 0
    self.xVelocity = self.savedXVelocity or self.xVelocity
    self:changeState("patrol")
    self.canHurtPlayer = true
end

function Enemy:damageEnemy()
    if self.dead then
        return
    end
    self.xVelocity = 0
    self.yVelocity = 0
    self.dead = true
    self.entityFields.killed = true -- GameScene won't respawn it until reviveEnemies clears this
    self:setCollisionsEnabled(false)
    DeathParticles.burst(self.x, self.y, self.DEATH_FX)
    self:dropItem()
    self:destroy()
end

-- Death drop, decided in this order:
--   1. LDtk field `dropKeyId` (Keys enum): always drops that key. A collected key never drops again.
--   2. Otherwise a roll on a random drop table (see scripts/items/drops.lua): the LDtk String
--      field `dropTable` if set ("none" = no drop), else the class's DROP_TABLE.
-- The drop's state lives in entity.fields.drop, so an uncollected item is still there when
-- the level reloads.
function Enemy:dropItem()
    local fields = self.entityFields
    local record

    if fields.dropKeyId then
        local old = fields.drop
        if old and old.pickedUp and (old.item or "Key") == "Key" then return end
        record = Drops.newRecord("Key", { keyId = fields.dropKeyId })
    else
        local tableName = fields.dropTable or self.DROP_TABLE
        if tableName == "none" then return end
        local entry = Drops.roll(tableName)
        if not entry then return end
        record = Drops.newRecord(entry.item, entry.fields)
    end

    fields.drop = record
    local item = Drops.spawn(record, 0, 0)

    -- centred on the enemy's hitbox, bottom aligned with its feet. moveBy (not moveTo) keeps
    -- any offset the item applied to itself in init, e.g. the heart's art padding.
    local rect = self:getCollideRect()
    local w, h = item:getSize()
    record.x = math.floor(self.x + rect.x + (rect.width - w) / 2)
    record.y = math.floor(self.y + rect.y + rect.height - h)
    item:moveBy(record.x, record.y)

    if Enemy.onItemDropped then
        Enemy.onItemDropped(self, item)
    end
end

function Enemy:destroy()
    self:remove()
end

function Enemy:collisionResponse(other)
    local tag = other:getTag()
    if tag == TAGS.Player or tag == TAGS.Pickup then -- walk through keys and other pickups
        return gfx.sprite.kCollisionTypeOverlap
    end
    if other.owner == self then -- walk through bullets this enemy fired
        return gfx.sprite.kCollisionTypeOverlap
    end
    if JumpThroughPlatform.passesThrough(self, other) then
        return gfx.sprite.kCollisionTypeOverlap
    end
    if self.walksSlopes and self:isSlopeStep(other) then
        return gfx.sprite.kCollisionTypeOverlap
    end
    return gfx.sprite.kCollisionTypeSlide
end

-- leave blank for jumpProtected enemies to switch to this when they are slammed
function Enemy:removeJumpProtectionAnimation()
end

function Enemy:setupAnimations()
      self:addState("patrol", 1, 4, {tickStep = 4})
end

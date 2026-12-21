local pd <const> = playdate
local gfx <const> = pd.graphics
local rollGateImage <const> = gfx.image.new("images/terrain/bramble-gate")

local TILE <const> = 20

-- Rustle: the branches bend up/down like a damped spring when the player touches the gate.
-- The bend grows with distance from the wall, so the root stays put and the tips swing.
local MAX_BEND <const> = 4          -- px the free tips can move; also the frame range
local PAD <const> = MAX_BEND        -- extra rows above and below so a bent tip isn't clipped
local SPRING <const> = 0.25         -- pull back towards rest, per frame
local DAMPING <const> = 0.82        -- share of the velocity kept each frame (lower = settles sooner)
local BUMP_KICK <const> = 1.5       -- walking or jumping into the gate
local ROLL_KICK <const> = 3         -- rolling through it
local REST <const> = 0.05           -- below this (bend and speed) the gate is still

-- bentFrames[flip][bend], bend from -MAX_BEND to MAX_BEND px. Built once on first use.
local bentFrames = nil

-- The base image drawn column by column, each column shifted down by `bend` scaled by how
-- far that column is from the wall (squared, so it curves like a branch).
local function makeBentFrame(base, wallOnLeft, bend)
    local w, h = base:getSize()
    local image = gfx.image.new(w, h + PAD * 2)
    gfx.pushContext(image)
    for col = 0, w - 1 do
        local dist = wallOnLeft and (col + 0.5) or (w - col - 0.5)
        local t = dist / w
        local dy = math.floor(bend * t * t + 0.5)
        base:draw(col, PAD + dy, gfx.kImageUnflipped, pd.geometry.rect.new(col, 0, 1, h))
    end
    gfx.popContext()
    return image
end

local function buildBentFrames()
    bentFrames = {}
    for _, flip in ipairs({ gfx.kImageUnflipped, gfx.kImageFlippedX }) do
        local w, h = rollGateImage:getSize()
        local base = gfx.image.new(w, h)
        gfx.pushContext(base)
        rollGateImage:draw(0, 0, flip)
        gfx.popContext()

        local frames = {}
        for bend = -MAX_BEND, MAX_BEND do
            frames[bend] = makeBentFrame(base, flip == gfx.kImageFlippedX, bend)
        end
        bentFrames[flip] = frames
    end
end

local function isWallAt(x, y)
    for _, s in ipairs(gfx.sprite.querySpritesAtPoint(x, y)) do
        if s.isWall then return true end
    end
    return false
end

-- The art grows out of a wall on its right. Flip it when the wall is on the left instead.
-- A wall on just one side decides it. Otherwise (e.g. a gate in the level's outermost
-- column, with nothing past the level edge) it goes by which half of the level it's in.
-- Needs the level's walls to exist already (GameScene adds tiles before entities).
local function wallIsOnLeft(x, y, levelRect)
    local cx, cy = x + TILE / 2, y + TILE / 2
    local left, right = isWallAt(cx - TILE, cy), isWallAt(cx + TILE, cy)
    if left ~= right then return left end
    if levelRect then return cx < levelRect.x + levelRect.width / 2 end
    return false
end

--- @class RollGate : playdate.graphics.sprite
--- @overload fun(...): RollGate
RollGate = {}
class("RollGate").extends(playdate.graphics.sprite)

--- `levelRect`: the LDtk level's world rect (x, y, width, height)
function RollGate:init(x, y, entity, levelRect)
    RollGate.super.init(self)

    if not bentFrames then buildBentFrames() end
    self.frames = bentFrames[wallIsOnLeft(x, y, levelRect) and gfx.kImageFlippedX or gfx.kImageUnflipped]

    self.bend = 0           -- px the tips are bent (+ down, - up)
    self.bendVelocity = 0
    self.shownBend = 0      -- frame currently on screen
    self.touched = false    -- the player touched it this frame
    self.wasTouched = false
    self.kick = 0           -- strongest kick asked for this frame
    self.kickDir = 1

    -- the image has PAD spare rows above and below the tile; the collide rect is the tile
    self:setImage(self.frames[0])
    self:setCenter(0, 0)
    self:moveTo(x, y - PAD)
    self:setCollideRect(0, PAD, TILE, TILE)
    self:setTag(TAGS.RollGate)
    self:add()
end

function RollGate:update()
    RollGate.super.update(self)

    -- kick only when a touch starts, so leaning on the gate doesn't pin it bent
    if self.touched and not self.wasTouched then
        self.bendVelocity += self.kick * self.kickDir
    end
    self.wasTouched = self.touched
    self.touched = false
    self.kick = 0

    if self.bend == 0 and self.bendVelocity == 0 then return end

    self.bendVelocity = (self.bendVelocity - self.bend * SPRING) * DAMPING
    self.bend += self.bendVelocity
    if math.abs(self.bend) < REST and math.abs(self.bendVelocity) < REST then
        self.bend, self.bendVelocity = 0, 0
    end
    self.bend = math.max(-MAX_BEND, math.min(MAX_BEND, self.bend))

    local shown = math.floor(self.bend + 0.5)
    if shown ~= self.shownBend then
        self.shownBend = shown
        self:setImage(self.frames[shown])
    end
end

-- Called by PlayerCollision every frame the player touches the gate: bumping it (solid)
-- or rolling through it. The branches get pushed away from the player's middle.
function RollGate:touchedBy(player, rolling)
    self.touched = true
    local _, y = self:getBounds()
    local middle = y + PAD + TILE / 2
    self.kickDir = (player.y > middle + 2) and -1 or 1
    self.kick = math.max(self.kick, rolling and ROLL_KICK or BUMP_KICK)
end

local gfx <const> = playdate.graphics

-- How far (px) below the platform's top a mover's feet can be and still land on it.
-- Covers float rounding: a mover resting on the platform has its feet exactly at the top.
local LAND_TOLERANCE <const> = 0.5
-- Where the platform's line is drawn in its 20x20 tile (jump-through-platform-table-20-20):
-- the collider covers only these rows, so the player stands on the line itself.
local SURFACE_Y <const> = 8   -- px from the tile's top to the top of the line
local THICKNESS <const> = 2   -- px, the line's height

-- A one-way platform, built from the LDtk "Platforms" tile layer (see
-- GameScene:addJumpThroughPlatforms): each horizontal run of platform tiles becomes one
-- JumpThroughPlatform. The tile layer draws it, so this sprite is invisible; it only
-- collides. Movers pass through it from below and the sides, and land on it from above:
-- their collisionResponse asks `isSolidFor` (player, enemies, NPCs, push blocks, spikeballs).
--- @class JumpThroughPlatform : playdate.graphics.sprite
--- @overload fun(...): JumpThroughPlatform
JumpThroughPlatform = {}
class("JumpThroughPlatform").extends(gfx.sprite)

-- x, y: world-space top-left of the run's tiles; width, height: the tiles' size in pixels
function JumpThroughPlatform:init(x, y, width, height)
    JumpThroughPlatform.super.init(self)
    self.top = y + SURFACE_Y

    self:setCenter(0, 0)
    self:setSize(width, height)
    self:moveTo(x, y)
    self:setCollideRect(0, SURFACE_Y, width, THICKNESS)
    self:setTag(TAGS.JumpThrough)
    self:setVisible(false)
    self:add()
end

-- True if `mover` should stand on this platform rather than pass through it: its feet
-- (the bottom of its collide rect) are at or above the platform's top. Call it from a
-- collisionResponse, where the mover hasn't moved yet, so this is where its feet were
-- before this frame's move.
function JumpThroughPlatform:isSolidFor(mover)
    local _, spriteY = mover:getBounds()
    local _, rectY, _, rectH = mover:getCollideBounds()
    return spriteY + rectY + rectH <= self.top + LAND_TOLERANCE
end

-- For a collisionResponse: true if `other` is a jump-through platform that `mover`
-- should pass through this move.
function JumpThroughPlatform.passesThrough(mover, other)
    return other:getTag() == TAGS.JumpThrough and not other:isSolidFor(mover)
end

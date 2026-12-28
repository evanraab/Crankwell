local pd <const> = playdate
local gfx <const> = pd.graphics
local ldtk <const> = LDtk

-- TUNNEL: a 20x20 burrow mouth the roll ball can go into. Roll into one and the ball
-- vanishes, travels unseen for a moment (the camera glides along with it), and pops
-- out of the tunnel it's linked to, still rolling, heading the way that tunnel faces.
-- Anything that isn't a rolling ball finds it solid, like a wall.
--
-- LDtk fields:
--   target  Entity ref - the tunnel to come out of. Leave it empty for an exit-only mouth.
--           Two-way: point each tunnel at the other. One-way: only the entrance points at
--           the exit, so the exit can't be rolled into.
--   delay   Float - seconds spent inside before popping out (default 0.5). Only used
--           when both ends are in the same room; to another room it fades like a door.
--   facing  Enum TunnelFacing (Left / Right / Up / Down) - the way the mouth opens, which
--           is the way the ball comes out of it. Left/Right roll out along the floor, Up
--           pops the ball up like a ball jump, Down drops it out of the ceiling.
--           Leave it empty to face away from the wall beside it (left or right), or, with
--           no wall to go by, the way the ball was rolling when it went in.

local sourceImage <const> = gfx.image.new("images/terrain/tunnel")
assert(sourceImage, "missing images/terrain/tunnel.png")
-- the art is mirrored on load; every facing below is built from this flipped copy
local tunnelImage <const> = gfx.image.new(sourceImage:getSize())
gfx.pushContext(tunnelImage)
sourceImage:draw(0, 0, gfx.kImageFlippedX)
gfx.popContext()

local TILE <const> = 20
local DEFAULT_DELAY <const> = 0.5   -- seconds
local EXIT_MIN_SPEED <const> = 3    -- px/frame the ball comes out at, at least
local REENTRY_DELAY <const> = 0.5   -- seconds after coming out before any tunnel takes the ball
-- player.y for a ball lying in the tile: its collide rect (6,11,19,20 of the 32x32 frame,
-- centred) then fills the tile's height with the feet on its bottom edge
local BALL_Y_IN_TILE <const> = 5

local function isWallAt(x, y)
    for _, s in ipairs(gfx.sprite.querySpritesAtPoint(x, y)) do
        if s.isWall then return true end
    end
    return false
end

-- Which way the mouth opens for a tile at (x, y): 1 right, -1 left, or nil when there's a
-- wall on both sides or neither. Needs the room's walls to exist already.
local function openDirAt(x, y)
    local cx, cy = x + TILE / 2, y + TILE / 2
    local left, right = isWallAt(cx - TILE, cy), isWallAt(cx + TILE, cy)
    if left == right then return nil end
    return left and 1 or -1
end

-- Unit vector out of the mouth, and the art for it (the drawn mouth opens to the left)
local FACINGS <const> = {
    Left  = { dx = -1, dy = 0 },
    Right = { dx = 1,  dy = 0 },
    Up    = { dx = 0,  dy = -1 },
    Down  = { dx = 0,  dy = 1 },
}
local facingImages <const> = {
    Left  = tunnelImage,
    Right = gfx.image.new(TILE, TILE, gfx.kColorClear),
    Up    = tunnelImage:rotatedImage(90),   -- clockwise: the left-hand mouth turns to the top
    Down  = tunnelImage:rotatedImage(270),
}
do -- Right: a mirrored copy, so every facing is just an image
    gfx.pushContext(facingImages.Right)
    tunnelImage:draw(0, 0, gfx.kImageFlippedX)
    gfx.popContext()
end

-- The facing set in LDtk, else the one the walls beside the tile give (nil if they can't tell)
local function facingFor(fields, x, y)
    if fields and FACINGS[fields.facing] then return fields.facing end
    local dir = openDirAt(x, y)
    if dir == 1 then return "Right" elseif dir == -1 then return "Left" end
    return nil
end

local function smoothstep(t)
    return t * t * (3 - 2 * t)
end

--- @class Tunnel : playdate.graphics.sprite
--- @overload fun(...): Tunnel
Tunnel = {}
class("Tunnel").extends(gfx.sprite)

function Tunnel:init(x, y, entity)
    Tunnel.super.init(self)
    self.iid = entity.iid
    self.target = entity.fields.target -- { entityIid, levelIid, ... } or nil
    self.delay = entity.fields.delay or DEFAULT_DELAY
    self.tileX, self.tileY = x, y
    self.facing = facingFor(entity.fields, x, y) -- nil: no wall to go by

    -- centred on the tile, so a rotated image that comes out a pixel bigger still lines up
    local image = facingImages[self.facing or "Left"]
    local w, h = image:getSize()
    self:setImage(image)
    self:moveTo(x + TILE / 2, y + TILE / 2)
    self:setCollideRect((w - TILE) / 2, (h - TILE) / 2, TILE, TILE)
    self:setTag(TAGS.Tunnel)
    self:add()
end

-- Exit-only tunnels have no target
function Tunnel:canEnter()
    return self.target ~= nil
end

-- Is the ball heading into the mouth (towards the tunnel's back), not out of it?
function Tunnel:isHeadingIn(player)
    local f = FACINGS[self.facing]
    if not f then return true end -- no facing to go by: any way in
    if f.dx ~= 0 then return player.xVelocity * f.dx < 0 end
    if f.dy < 0 then return player.yVelocity >= 0 end -- a floor hole: rolled or dropped onto
    return player.yVelocity < 0 -- a ceiling hole: jumped up into
end

-- Called by PlayerCollision every frame a rolling ball overlaps the tunnel. The ball goes
-- in once its middle is inside the mouth, so it visibly rolls into the hole first, and
-- only while heading in, so one it has just come out of can't swallow it straight back.
function Tunnel:touchedBy(player)
    if not self:canEnter() or player.inTunnel or player.tunnelExit == self then return end
    if (player.tunnelCooldown or 0) > 0 then return end
    if not self:isHeadingIn(player) then return end
    local x = self.tileX
    if player.x < x or player.x > x + TILE then return end
    Tunnel.travel(player, self)
end

-- The world position of the tunnel entity `ref` points to, its level's name and its fields
local function findTarget(ref)
    local level_name = ldtk.get_level_name(ref.levelIid)
    assert(level_name, "tunnel target is in an unknown level")
    local rect = ldtk.get_rect(level_name)
    for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
        if entity.iid == ref.entityIid then
            return rect.x + entity.position.x, rect.y + entity.position.y, level_name, entity.fields
        end
    end
    error("tunnel target entity " .. tostring(ref.entityIid) .. " not found in " .. level_name)
end

-- The loaded Tunnel sprite for an entity iid, if its room is loaded
local function findTunnelSprite(scene, level_name, iid)
    for _, s in ipairs(scene.loadedLevels[level_name] or {}) do
        if s.iid == iid and s:isa(Tunnel) then return s end
    end
    return nil
end

-- Takes the ball in at `entrance` and sends it to the entrance's target.
function Tunnel.travel(player, entrance)
    local scene = player.gameManager
    local toX, toY, toLevel, toFields = findTarget(entrance.target)
    local trip = {
        fromX = player.x, fromY = player.y,
        toX = toX + TILE / 2, toY = toY + BALL_Y_IN_TILE,
        tileX = toX, tileY = toY,
        level = toLevel,
        exitIid = entrance.target.entityIid,
        exitFields = toFields,
        speed = math.max(EXIT_MIN_SPEED, math.abs(player.xVelocity)),
        dir = (player.xVelocity < 0) and -1 or 1, -- used if the exit has no facing
        frame = 0,
    }
    player:enterTunnel(trip)

    if toLevel ~= scene.level_name then
        -- another room: fade like a door; the ball pops out as the screen clears
        scene.camera:startRespawnFade(function()
            scene:setActiveLevel(toLevel, true)
            scene:ensureEnemies(toLevel)
            Tunnel.emerge(player, trip)
        end)
        trip.fading = true
    else
        trip.frames = math.max(1, math.floor(entrance.delay * pd.display.getRefreshRate() + 0.5))
    end
end

-- Called by Player:update every frame while the ball is inside a tunnel (same room only:
-- a fade does its own thing). Glides the hidden player, and so the camera, to the exit.
function Tunnel.updateTrip(player, trip)
    if trip.fading then return end
    trip.frame += 1
    local k = smoothstep(math.min(trip.frame / trip.frames, 1))
    player:moveTo(trip.fromX + (trip.toX - trip.fromX) * k, trip.fromY + (trip.toY - trip.fromY) * k)
    if trip.frame >= trip.frames then
        Tunnel.emerge(player, trip)
    end
end

-- Pops the ball out of the exit tunnel, the way it faces
function Tunnel.emerge(player, trip)
    local exit = findTunnelSprite(player.gameManager, trip.level, trip.exitIid)
    local facing = (exit and exit.facing) or facingFor(trip.exitFields, trip.tileX, trip.tileY)
    local f = FACINGS[facing] or { dx = trip.dir, dy = 0 }
    player:moveTo(trip.toX, trip.toY)
    player:exitTunnel(exit, f.dx * trip.speed, f.dy, trip.dir)
    player.tunnelCooldown = math.floor(REENTRY_DELAY * pd.display.getRefreshRate() + 0.5)
end

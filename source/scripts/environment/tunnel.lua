local pd <const> = playdate
local gfx <const> = pd.graphics
local ldtk <const> = LDtk

-- TUNNEL: a 20x20 burrow mouth the roll ball can go into. Roll into one and the ball
-- vanishes, travels unseen for a moment (the camera glides along with it), and pops
-- out of the tunnel it's linked to, still rolling, heading away from that tunnel's wall.
-- Anything that isn't a rolling ball finds it solid, like a wall.
--
-- LDtk fields:
--   target  Entity ref - the tunnel to come out of. Leave it empty for an exit-only mouth.
--           Two-way: point each tunnel at the other. One-way: only the entrance points at
--           the exit, so the exit can't be rolled into.
--   delay   Float - seconds spent inside before popping out (default 0.5). Only used
--           when both ends are in the same room; to another room it fades like a door.
--
-- The art faces open on one side: it flips so its back is against the wall next to it.

local tunnelImage <const> = gfx.image.new("images/terrain/tunnel")
assert(tunnelImage, "missing images/terrain/tunnel.png")

local TILE <const> = 20
local DEFAULT_DELAY <const> = 0.5   -- seconds
local EXIT_MIN_SPEED <const> = 3    -- px/frame the ball comes out at, at least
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

    -- the art opens to the left; flip it when the wall is on the left instead
    local dir = openDirAt(x, y)
    self:setImage(tunnelImage, dir == 1 and gfx.kImageFlippedX or gfx.kImageUnflipped)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setCollideRect(0, 0, TILE, TILE)
    self:setTag(TAGS.Tunnel)
    self:add()
end

-- Exit-only tunnels have no target
function Tunnel:canEnter()
    return self.target ~= nil
end

-- Called by PlayerCollision every frame a rolling ball overlaps the tunnel. The ball goes
-- in once its middle is inside the mouth, so it visibly rolls into the hole first.
function Tunnel:touchedBy(player)
    if not self:canEnter() or player.inTunnel or player.tunnelExit == self then return end
    local x = self:getBounds()
    if player.x < x or player.x > x + TILE then return end
    Tunnel.travel(player, self)
end

-- The world rect { x, y } of the tunnel entity `ref` points to, and its level's name
local function findTarget(ref)
    local level_name = ldtk.get_level_name(ref.levelIid)
    assert(level_name, "tunnel target is in an unknown level")
    local rect = ldtk.get_rect(level_name)
    for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
        if entity.iid == ref.entityIid then
            return rect.x + entity.position.x, rect.y + entity.position.y, level_name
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
    local toX, toY, toLevel = findTarget(entrance.target)
    local trip = {
        fromX = player.x, fromY = player.y,
        toX = toX + TILE / 2, toY = toY + BALL_Y_IN_TILE,
        tileX = toX, tileY = toY,
        level = toLevel,
        exitIid = entrance.target.entityIid,
        speed = math.max(EXIT_MIN_SPEED, math.abs(player.xVelocity)),
        dir = (player.xVelocity < 0) and -1 or 1, -- used if the exit's wall can't tell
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

-- Pops the ball out of the exit tunnel, rolling away from its wall
function Tunnel.emerge(player, trip)
    local dir = openDirAt(trip.tileX, trip.tileY) or trip.dir
    local exit = findTunnelSprite(player.gameManager, trip.level, trip.exitIid)
    player:moveTo(trip.toX, trip.toY)
    player:exitTunnel(exit, dir * trip.speed)
end

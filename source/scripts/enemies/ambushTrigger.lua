local gfx <const> = playdate.graphics

-- Invisible area placed in LDtk that reveals hidden enemies (see "Hidden enemies" in
-- enemy.lua). Resize the entity in LDtk to set the area.
--
-- LDtk fields:
--   triggerId         (String) reveals the hidden enemies in this room with the same triggerId
--   backtrack         (Bool)   optional, default false: reveals as soon as the player walks in.
--                              true: walking in only arms it. It reveals once the player has
--                              turned around and walked back `backtrackDistance` the way they came.
--   backtrackDistance (Float)  optional, tiles of retreat needed, default 2

--- @class AmbushTrigger : playdate.graphics.sprite
--- @overload fun(...): AmbushTrigger
AmbushTrigger = {}
class("AmbushTrigger").extends(gfx.sprite)

AmbushTrigger.DEFAULT_BACKTRACK_TILES = 2

function AmbushTrigger:init(x, y, entity)
    AmbushTrigger.super.init(self)
    local fields = entity.fields or {}
    self.triggerId = fields.triggerId ~= "" and fields.triggerId or nil
    self.backtrack = fields.backtrack == true
    self.backtrackDistance = (fields.backtrackDistance or AmbushTrigger.DEFAULT_BACKTRACK_TILES)
        * Enemy.TILE_SIZE

    local w = (entity.size and entity.size.width) or 20
    local h = (entity.size and entity.size.height) or 20
    self.areaX, self.areaY, self.areaW, self.areaH = x, y, w, h

    self.armed = false
    self.direction = nil   -- +1 / -1: the way the player was walking when they entered
    self.extreme = 0       -- furthest the player got along `direction`
    self.prevX = nil

    -- no image, collisions off: update() checks the area for the player instead
    self:setCenter(0, 0)
    self:setSize(w, h)
    self:moveTo(x, y)
    self:setCollisionsEnabled(false)
    self:add()
end

function AmbushTrigger:findPlayerInside()
    for _, s in ipairs(gfx.sprite.querySpritesInRect(self.areaX, self.areaY, self.areaW, self.areaH)) do
        if s:getTag() == TAGS.Player and not s.dead then
            return s
        end
    end
    return nil
end

function AmbushTrigger:update()
    local inside = self:findPlayerInside()

    if not self.backtrack then
        if inside then self:fire() end
        return
    end

    -- backtrack mode: arm on entering, then watch the player's x
    local player = inside or (self.armed and self:getPlayer())
    if not player then
        self.prevX = nil
        return
    end
    local px = player.x
    local prevX = self.prevX or px
    self.prevX = px

    if not self.armed then
        self.armed = true
        self.extreme = nil
    end

    -- the way they were walking when they came in; wait for horizontal movement if they
    -- dropped in from above
    if not self.direction and px ~= prevX then
        self.direction = px > prevX and 1 or -1
    end
    if not self.direction then return end

    local progress = px * self.direction
    self.extreme = math.max(self.extreme or progress, progress)
    if self.extreme - progress >= self.backtrackDistance then
        self:fire()
    end
end

function AmbushTrigger:getPlayer()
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

function AmbushTrigger:fire()
    if self.triggerId then
        Enemy.revealGroup(self.triggerId)
    end
    self:remove()
end

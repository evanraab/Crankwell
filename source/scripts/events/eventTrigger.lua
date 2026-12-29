local gfx <const> = playdate.graphics

-- Invisible area placed in LDtk. When the player walks into it, it runs the event named by
-- its `eventId` field. Resize the entity in LDtk to set the area.
--
-- LDtk fields:
--   eventId  (String)  key into EventScripts (scripts/events/eventScripts.lua)
--   once     (Bool)    optional, default true: the event only ever runs once per session
--                      (unless its own code re-arms it, like the avalanche does on death).
--                      false: runs every time the player enters the area.
--   duration (Float)   optional seconds, for events that use it (e.g. "avalanche")
--
-- The event script receives this context:
--   { level = level name, rect = its world rect, duration = the field above or nil,
--     area = the trigger's own world rect { x, y, width, height } }

--- @class EventTrigger : playdate.graphics.sprite
--- @overload fun(...): EventTrigger
EventTrigger = {}
class("EventTrigger").extends(gfx.sprite)

function EventTrigger:init(x, y, entity)
    EventTrigger.super.init(self)
    local fields = entity.fields or {}
    self.eventId = fields.eventId
    self.once = fields.once ~= false
    self.duration = fields.duration
    self.playerInside = false

    local w = (entity.size and entity.size.width) or 20
    local h = (entity.size and entity.size.height) or 20
    self.areaX, self.areaY, self.areaW, self.areaH = x, y, w, h

    -- no image, collisions off: update() checks the area for the player instead
    self:setCenter(0, 0)
    self:setSize(w, h)
    self:moveTo(x, y)
    self:setCollisionsEnabled(false)
    self:add()
end

function EventTrigger:update()
    local inside = false
    for _, s in ipairs(gfx.sprite.querySpritesInRect(self.areaX, self.areaY, self.areaW, self.areaH)) do
        if s:getTag() == TAGS.Player and not s.dead then
            inside = true
            break
        end
    end

    -- fire on entering, not every frame spent inside
    if inside and not self.playerInside then
        local scene = Events.scene
        Events.trigger(self.eventId, {
            level = scene.level_name,
            rect = scene.levelRect,
            duration = self.duration,
            area = { x = self.areaX, y = self.areaY, width = self.areaW, height = self.areaH },
        }, not self.once)
    end
    self.playerInside = inside
end

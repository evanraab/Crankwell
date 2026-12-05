local gfx <const> = playdate.graphics

-- Invisible area placed in LDtk. When the player walks into it, it opens the
-- dialogue named by its `dialogueId` field. Resize the entity in LDtk to set the area.
--
-- LDtk fields:
--   dialogueId (String)  key into Dialogues (scripts/dialogue/dialogues.lua)
--   once       (Bool)    optional, default true: only ever fires once.
--                        false: fires every time the player enters the area.
--   helperImage (String) optional: picture shown in the box, a name in images/helpers/
--                        (e.g. "crank", "crank_ccw"). Overrides the dialogue's own.

--- @class DialogueTrigger: playdate.graphics.sprite
--- @overload fun(...): DialogueTrigger
DialogueTrigger = {}
class("DialogueTrigger").extends(gfx.sprite)

function DialogueTrigger:init(x, y, entity)
    DialogueTrigger.super.init(self)
    -- entity.fields persists while the game runs, so a "once" trigger stays
    -- used even after its level is unloaded and reloaded (same as Switch)
    self.fields = entity.fields or {}
    if self.fields.triggered then return end

    self.dialogueId = self.fields.dialogueId
    self.once = self.fields.once ~= false
    self.playerInside = false

    local w = (entity.size and entity.size.width) or 20
    local h = (entity.size and entity.size.height) or 20

    -- no image so it's never drawn, and collisions off so it never blocks
    -- anything; update() checks its area for the player instead
    self.areaX, self.areaY, self.areaW, self.areaH = x, y, w, h
    self:setCenter(0, 0)
    self:setSize(w, h)
    self:moveTo(x, y)
    self:setCollisionsEnabled(false)
    self:add()
end

function DialogueTrigger:update()
    local inside = false
    for _, s in ipairs(gfx.sprite.querySpritesInRect(self.areaX, self.areaY, self.areaW, self.areaH)) do
        if s:getTag() == TAGS.Player and not s.dead then
            inside = true
            break
        end
    end

    -- fire on entering, not every frame spent inside
    if inside and not self.playerInside and not DialogueBox.isOpen() then
        if DialogueBox.show(self.dialogueId, nil, self.fields.helperImage) and self.once then
            self.fields.triggered = true
            self:remove()
            return
        end
    end
    self.playerInside = inside
end

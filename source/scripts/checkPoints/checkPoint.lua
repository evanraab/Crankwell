-- scripts/checkpoint.lua
local gfx <const> = playdate.graphics

class("Checkpoint").extends(gfx.sprite)

-- GameScene assigns this so the checkpoint doesn't need to know about the scene
Checkpoint.onActivated = nil
-- GameScene assigns this: true if this checkpoint is the saved one (e.g. its level reloaded)
Checkpoint.isSaved = nil

function Checkpoint:init(x, y, entity)
    Checkpoint.super.init(self)
    local w = (entity.size and entity.size.width) or 19
    local h = (entity.size and entity.size.height) or 23

    self.levelRespawnX = x + w / 2
    self.levelRespawnY = y + h / 2   -- adjust to match your player's origin
    self.active = false

    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setSize(w, h)
    self:setCollideRect(0, 0, w, h)
    self:setTag(TAGS.Checkpoint)
    self:setZIndex(Z_INDEXES.Pickup)
    self:setImage(self:makeImage(w, h, false))
    self:add()

    self.prompt = gfx.sprite.new(Checkpoint.makePromptImage())
    self.prompt:setZIndex(Z_INDEXES.Player + 1)
    self.prompt:moveTo(x + w / 2, y - 14)
    self.promptShown = false

    if Checkpoint.isSaved and Checkpoint.isSaved(self) then
        self.active = true
        self:setImage(self:makeImage(w, h, true))
    end
end

-- Little bubble: down arrow + "Save", shown while the player stands at an unsaved checkpoint
function Checkpoint.makePromptImage()
    if Checkpoint.promptImage then return Checkpoint.promptImage end
    local img = gfx.image.new(46, 22)
    gfx.pushContext(img)
        gfx.setColor(gfx.kColorWhite)
        gfx.fillRoundRect(0, 0, 46, 22, 4)
        gfx.setColor(gfx.kColorBlack)
        gfx.drawRoundRect(0, 0, 46, 22, 4)
        gfx.fillTriangle(5, 7, 15, 7, 10, 15) -- down arrow
        gfx.setImageDrawMode(gfx.kDrawModeFillBlack)
        gfx.drawText("Save", 19, 3)
    gfx.popContext()
    Checkpoint.promptImage = img
    return img
end

function Checkpoint:setPromptVisible(visible)
    if visible and not self.promptShown then
        self.prompt:add()
    elseif not visible and self.promptShown then
        self.prompt:remove()
    end
    self.promptShown = visible
end

-- the prompt is its own sprite, so take it with the checkpoint when the level unloads
function Checkpoint:remove()
    self:setPromptVisible(false)
    Checkpoint.super.remove(self)
end

function Checkpoint:makeImage(w, h, active)
    local img = gfx.image.new(w, h)
    gfx.pushContext(img)
        gfx.setColor(gfx.kColorWhite)
        gfx.drawLine(2, 0, 2, h)                  -- pole
        -- save icon: empty circle until saved, filled once saved
        local cx, r = 2 + 2 + 5, 5
        if active then
            gfx.fillCircleAtPoint(cx, r + 1, r)
        else
            gfx.drawCircleAtPoint(cx, r + 1, r)
        end
    gfx.popContext()
    return img
end

function Checkpoint:activate()
    self.active = true
    self:setPromptVisible(false)
    local w, h = self:getSize()
    self:setImage(self:makeImage(w, h, true))
    self:playSaveEffect()
end

-- A ring that expands out of the icon and fades away (dithered) over a few frames
local EFFECT_FRAMES <const> = 14
function Checkpoint:playSaveEffect()
    local fx = gfx.sprite.new()
    local size = 48
    fx:setSize(size, size)
    fx:setCenter(0.5, 0.5)
    fx:moveTo(self.x + 9, self.y + 6) -- icon centre (checkpoint origin is top-left)
    fx:setZIndex(Z_INDEXES.Player + 1)
    local frame = 0
    function fx:update()
        frame += 1
        if frame > EFFECT_FRAMES then self:remove() return end
        self:markDirty()
    end
    function fx:draw()
        local t = frame / EFFECT_FRAMES
        gfx.setColor(gfx.kColorWhite)
        gfx.setDitherPattern(t, gfx.image.kDitherTypeBayer4x4)
        gfx.setLineWidth(2)
        gfx.drawCircleAtPoint(size / 2, size / 2, 5 + t * 18)
        gfx.setLineWidth(1)
        gfx.setDitherPattern(0)
    end
    fx:add()
end

function Checkpoint:deactivate()
    self.active = false
    local w, h = self:getSize()
    self:setImage(self:makeImage(w, h, false))
end

-- Saving is deliberate: stand at the checkpoint and press Down on the D-pad
function Checkpoint:update()
    local player
    for _, s in ipairs(self:overlappingSprites()) do
        if s:getTag() == TAGS.Player and not s.dead then
            player = s
            break
        end
    end

    self:setPromptVisible(player ~= nil and not self.active)

    if player and playdate.buttonJustPressed(playdate.kButtonDown) then
        if Checkpoint.onActivated then
            Checkpoint.onActivated(self)
        end
    end
end

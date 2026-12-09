local pd <const> = playdate
local gfx <const> = pd.graphics

-- A character the player can talk to: walk up to them, an "A" bubble appears, press A to
-- open their dialogue. Spawned by events (Events.spawnNpc / ev:spawnNpc), which remember
-- them so they come back whenever their level reloads.
--
-- Add a new character to NpcTypes:
--   image      path of a still PNG (no extension)
--   dialogueId key into Dialogues (scripts/dialogue/dialogues.lua)

NpcTypes = {
    hubGuide = {
        image = "images/characters/hubGuide/hub-guide",
        dialogueId = "hubGuideIntro",
    },
}

local GRAVITY <const> = 0.4
local MAX_FALL_SPEED <const> = 6
local POP_OUT_VELOCITY <const> = -6   -- upward hop when popping out of something
local POP_OUT_X_VELOCITY <const> = -1 -- drifts toward the middle of the room as it hops
local TALK_RANGE_X <const> = 22       -- how close the player has to be (centre to centre)
local TALK_RANGE_Y <const> = 24
local PROMPT_GAP <const> = 10         -- "A" bubble height above the NPC's head

local imageCache = {}
local function loadImage(path)
    if imageCache[path] == nil then
        imageCache[path] = gfx.image.new(path) or false
        if not imageCache[path] then print("Npc: missing image '" .. path .. "'") end
    end
    return imageCache[path] or nil
end

--- @class Npc : playdate.graphics.sprite
--- @overload fun(...): Npc
Npc = {}
class("Npc").extends(gfx.sprite)

--- @param kind string key into NpcTypes
--- @param x number world x of the NPC's feet centre
--- @param y number world y of the NPC's feet
--- @param opts? table { popOut = true } hops up and falls to the floor
--- @param record? table Events' saved { x, y }: updated once the NPC lands
function Npc:init(kind, x, y, opts, record)
    Npc.super.init(self)
    local def = NpcTypes[kind]
    assert(def, "unknown NPC kind '" .. tostring(kind) .. "'")
    self.kind = kind
    self.dialogueId = def.dialogueId
    self.record = record

    local image = loadImage(def.image) or gfx.image.new(16, 16, gfx.kColorBlack)
    local w, h = image:getSize()
    self:setImage(image)
    self:setCenter(0.5, 1) -- position = feet, so it stands on whatever y it is given
    self:moveTo(x, y)
    self:setCollideRect(0, 0, w, h)
    self:setZIndex(Z_INDEXES.Pickup) -- behind the player
    self:setTag(TAGS.Interactable)    -- the player walks through it
    self:add()

    self.yVelocity = 0
    self.xVelocity = 0
    self.grounded = false
    if opts and opts.popOut then
        self.yVelocity = POP_OUT_VELOCITY
        self.xVelocity = POP_OUT_X_VELOCITY
    end

    self.prompt = gfx.sprite.new(A_PROMPT_IMAGE)
    self.prompt:setZIndex(Z_INDEXES.Player + 1)
end

-- Stands on level walls and platforms, passes through everything else
function Npc:collisionResponse(other)
    if other.isWall or other:getTag() == TAGS.Platform then
        return gfx.sprite.kCollisionTypeSlide
    end
    return gfx.sprite.kCollisionTypeOverlap
end

function Npc:update()
    if not self.grounded then
        self:fall()
    end

    local canTalk = self.grounded and self:isPlayerNear() and not Events.isRunning()
    self:setPromptVisible(canTalk)
    if canTalk then
        local x, y = self:getPosition()
        self.prompt:moveTo(x, y - self.height - PROMPT_GAP)
        -- the game pauses while dialogue is open, so this only runs when the box is closed
        if self.dialogueId and pd.buttonJustPressed(pd.kButtonA) then
            DialogueBox.show(self.dialogueId)
        end
    end
end

function Npc:fall()
    self.yVelocity = math.min(self.yVelocity + GRAVITY, MAX_FALL_SPEED)
    local x, y = self:getPosition()
    local _, _, collisions, length = self:moveWithCollisions(x + self.xVelocity, y + self.yVelocity)
    for i = 1, length do
        local c = collisions[i]
        if c.type == gfx.sprite.kCollisionTypeSlide then
            if c.normal.y == -1 then
                self:land()
                return
            elseif c.normal.x ~= 0 then
                self.xVelocity = 0
            elseif c.normal.y == 1 then
                self.yVelocity = 0 -- bonked a ceiling
            end
        end
    end
end

function Npc:land()
    local wasPopping = self.yVelocity > 1
    self.grounded = true
    self.yVelocity = 0
    self.xVelocity = 0
    local x, y = self:getPosition()
    if wasPopping then
        DustParticles.puff(x, y, DustParticles.LAND)
    end
    -- remember where it settled, so a level reload puts it back right here
    if self.record then
        self.record.x, self.record.y = x, y
    end
end

function Npc:isPlayerNear()
    local player = Events.scene and Events.scene.player
    if not player or player.dead then return false end
    local x, y = self:getPosition()
    local dx = player.x - x
    local dy = player.y - (y - self.height / 2)
    return math.abs(dx) <= TALK_RANGE_X and math.abs(dy) <= TALK_RANGE_Y
end

function Npc:setPromptVisible(visible)
    if visible and not self.promptShown then
        self.prompt:add()
    elseif not visible and self.promptShown then
        self.prompt:remove()
    end
    self.promptShown = visible
end

-- the prompt is its own sprite, so take it with the NPC when the level unloads
function Npc:remove()
    self:setPromptVisible(false)
    Npc.super.remove(self)
end

local pd <const> = playdate
local gfx <const> = pd.graphics

-- A character the player can talk to: walk up to them, an "A" bubble appears, press A to
-- open their dialogue. Spawned by events (Events.spawnNpc / ev:spawnNpc), which remember
-- them so they come back whenever their level reloads.
--
-- Add a new character to NpcTypes:
--   image          path of a still PNG (no extension)
--   sheet          instead of image: a "-table-W-H" sprite sheet, looped as an idle animation
--                  (path with the -table-W-H part, no extension, like the enemy sheets)
--   collideRect    optional { x, y, w, h } inside the image, for art with empty margins (the
--                  default is the whole image, which can snag on walls beside a narrow sprite)
--   dialogueWhenHas optional { item, dialogueId, from }: while their current dialogue is `from`,
--                  a player holding inventory item `item` hears `dialogueId` instead.
--   frameTicks     optional, with sheet: game frames each sheet frame shows (default 8)
--   dialogueId     key into Dialogues (scripts/dialogue/dialogues.lua): what they say at first.
--                  Events can change it later with npc:setDialogue(id).
--   afterTalkEvent optional event id (scripts/events/eventScripts.lua) started when a
--                  conversation with them closes. Events only fire once, so later talks don't.

NpcTypes = {
    hubGuide = {
        sheet = "images/characters/hubGuide/hub-guide-table-32-32",
        dialogueId = "hubGuideIntro",
        afterTalkEvent = "hubGuideFloorCollapse",
    },
    badBunny = {
        image = "images/characters/badBunny/bad-bunny",
        collideRect = { 18, 4, 30, 60 },
        -- once he has made the deal, a player carrying the key gets the "you got it" talk
        dialogueWhenHas = { item = "key_DoorKey", dialogueId = "badBunnyKeyReturn", from = "badBunnyAfterDeal" },
        dialogueId = "badBunnyIntro",
    },
    shopNPC = {
        image = "images/characters/badBunny/bad-bunny",
        collideRect = { 18, 4, 30, 60 },
        
    }
}

local GRAVITY <const> = 0.6
local MAX_FALL_SPEED <const> = 11 -- close to the player's, so they land together
local POP_OUT_VELOCITY <const> = -7   -- upward hop when popping out of something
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

local DEFAULT_FRAME_TICKS <const> = 8

local sheetCache = {}
local function loadSheet(path)
    if sheetCache[path] == nil then
        sheetCache[path] = gfx.imagetable.new(path) or false
        if not sheetCache[path] then print("Npc: missing sheet '" .. path .. "'") end
    end
    return sheetCache[path] or nil
end

-- Stand-in when an NPC's image can't be found: a white box with an X, so it can't
-- disappear against the black background
local function missingImage()
    local image = gfx.image.new(16, 16, gfx.kColorWhite)
    gfx.pushContext(image)
    gfx.setColor(gfx.kColorBlack)
    gfx.drawRect(0, 0, 16, 16)
    gfx.drawLine(0, 0, 15, 15)
    gfx.drawLine(15, 0, 0, 15)
    gfx.popContext()
    return image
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
    self.def = def
    self.record = record
    -- an event may have changed what they say; that is kept in the record
    self.dialogueId = (record and record.dialogueId) or def.dialogueId

    local image
    self.frames = def.sheet and loadSheet(def.sheet)
    if self.frames then
        self.frameIndex = 1
        self.frameTick = 0
        self.frameTicks = def.frameTicks or DEFAULT_FRAME_TICKS
        image = self.frames:getImage(1)
    else
        image = (def.image and loadImage(def.image)) or missingImage()
    end
    local w, h = image:getSize()
    self:setImage(image)
    self:setCenter(0.5, 1) -- position = feet, so it stands on whatever y it is given
    self:moveTo(x, y)
    local cr = def.collideRect
    if cr then self:setCollideRect(cr[1], cr[2], cr[3], cr[4]) else self:setCollideRect(0, 0, w, h) end
    self:setZIndex(Z_INDEXES.Pickup) -- behind the player
    self:setTag(TAGS.Interactable)    -- the player walks through it
    self:add()
    self:nudgeOutOfSolids()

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

-- True for sprites a walking character should treat as solid: level walls, platforms,
-- blocks. Same idea as the player's collision (anything not known to be pass-through).
-- Checking `other.isWall` doesn't work: wall sprites don't carry that field into
-- collision callbacks, so the NPC used to fall through floors.
local passThroughTags = nil -- built on first use: TAGS is defined after this file loads
function IsSolidSprite(other)
    if not passThroughTags then
        passThroughTags = {
            [TAGS.Player] = true, [TAGS.Enemy] = true, [TAGS.Pickup] = true,
            [TAGS.Hazzard] = true, [TAGS.Checkpoint] = true, [TAGS.Interactable] = true,
        }
    end
    return other:collisionsEnabled() and not passThroughTags[other:getTag()]
end

-- True if the world rect overlaps anything solid (ignoring `self`)
function IsRectBlocked(x, y, w, h, self)
    for _, s in ipairs(gfx.sprite.querySpritesInRect(x, y, w, h)) do
        if s ~= self and IsSolidSprite(s) then return true end
    end
    return false
end

function Npc:collisionResponse(other)
    if JumpThroughPlatform.passesThrough(self, other) then
        return gfx.sprite.kCollisionTypeOverlap
    end
    if IsSolidSprite(other) then
        return gfx.sprite.kCollisionTypeSlide
    end
    return gfx.sprite.kCollisionTypeOverlap
end

-- Spawned overlapping a wall (e.g. popping out of something pressed against one): step
-- sideways until clear. Otherwise the collision system shoves it out the short way, which
-- can be straight down through the floor.
function Npc:nudgeOutOfSolids()
    local bx, by, bw, bh = self:getCollideBounds()
    local sx, sy = self:getBounds()
    local x, y = sx + bx, sy + by
    if not IsRectBlocked(x, y, bw, bh, self) then return end
    for offset = 2, 80, 2 do
        for _, dir in ipairs({ -1, 1 }) do
            if not IsRectBlocked(x + dir * offset, y, bw, bh, self) then
                self:moveBy(dir * offset, 0)
                return
            end
        end
    end
end

-- Steps through the sheet's frames on a loop (all frames are the same size, so the
-- collide rect and the "A" bubble position don't change)
function Npc:animate()
    if not self.frames then return end
    self.frameTick += 1
    if self.frameTick >= self.frameTicks then
        self.frameTick = 0
        self.frameIndex = self.frameIndex % #self.frames + 1
        self:setImage(self.frames:getImage(self.frameIndex))
    end
end

function Npc:update()
    self:animate()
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
            self:talk()
        end
    end
end

function Npc:talk()
    local event = self.def.afterTalkEvent
    local id = self.dialogueId
    local when = self.def.dialogueWhenHas
    local player = Events.scene and Events.scene.player
    if when and id == when.from and player and player.inventory:has(when.item) then
        id = when.dialogueId
    end
    DialogueBox.show(id, function()
        -- a dialogue can change what they say next time (npcDialogue = "<id>" on its entry)
        local entry = Dialogues[id]
        if type(entry) == "table" and entry.npcDialogue then self:setDialogue(entry.npcDialogue) end
        -- a choice can change what they say next time (e.g. declining an offer)
        local picked = DialogueBox.lastChoiceDef
        if picked and picked.npcDialogue then self:setDialogue(picked.npcDialogue) end
        if event then Events.trigger(event, { npc = self }) end
    end)
end

-- Changes what they say from now on (remembered across level reloads)
function Npc:setDialogue(dialogueId)
    self.dialogueId = dialogueId
    if self.record then self.record.dialogueId = dialogueId end
end

-- Lets go of the ground they're standing on, e.g. when the floor under them crumbles
function Npc:startFalling()
    self.grounded = false
    self.yVelocity = 0
    self.xVelocity = 0
    self:setPromptVisible(false)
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

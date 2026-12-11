local pd <const> = playdate
local gfx <const> = pd.graphics

local CHEST_WIDTH <const> = 32
local CHEST_HEIGHT <const> = 20 -- matches the LDtk entity and chest_closed.png
local REWARD_SHOW_MS <const> = 1000 -- how long the ability icon floats above an opened chest

--- @class Chest : playdate.graphics.sprite
--- @overload fun(...): Chest
Chest = {}
class("Chest").extends(gfx.sprite)

-- Plain PNGs, so gfx.image (gfx.imagetable only loads "-table-w-h" sheets or folders)
local closedImage <const> = gfx.image.new("images/chests/chest_closed")
local openImage <const> = gfx.image.new("images/chests/chest_opened") -- taller: the lid sticks up
assert(closedImage and openImage, "missing images/chests/chest_closed.png or chest_opened.png")
function Chest:init(x, y, entity)
    Chest.super.init(self)

    -- entity.fields persists for the session, so a chest stays open after its level reloads
    self.fields = (entity and entity.fields) or {}
    self.opened = self.fields.opened == true

    -- anchor at the bottom-left so the taller open image grows upward, not into the floor
    self:setCenter(0, 1)
    self:moveTo(x, y + CHEST_HEIGHT)
    self:setChestImage(self.opened and openImage or closedImage)
    self:setZIndex(Z_INDEXES.Pickup)
    self:setTag(TAGS.Interactable)
    self:add()

    self.prompt = gfx.sprite.new(A_PROMPT_IMAGE) -- "A" bubble, from scripts/ui/promptBubble
    self.prompt:setZIndex(Z_INDEXES.Player + 1)
    self.prompt:moveTo(x + CHEST_WIDTH / 2, y - 10)
end

-- Swaps the image and keeps the hitbox on the chest body (the bottom 20x20), whatever the image height.
function Chest:setChestImage(image)
    self:setImage(image)
    local _, h = image:getSize()
    self:setCollideRect(0, h - CHEST_HEIGHT, CHEST_WIDTH, CHEST_HEIGHT)
end

function Chest:update()
    Chest.super.update(self)
    if self.opened then return end

    local player = self:getOverlappingPlayer()
    self:setPromptVisible(player ~= nil)

    if player and pd.buttonJustPressed(pd.kButtonA) then
        self:open(player)
    end
end

function Chest:getOverlappingPlayer()
    for _, s in ipairs(self:overlappingSprites()) do
        if s:getTag() == TAGS.Player and not s.dead then
            return s
        end
    end
    return nil
end

function Chest:setPromptVisible(visible)
    if visible and not self.promptShown then
        self.prompt:add()
    elseif not visible and self.promptShown then
        self.prompt:remove()
    end
    self.promptShown = visible
end

function Chest:open(player)
    self.opened = true
    self.fields.opened = true
    self:setChestImage(openImage)
    self:setPromptVisible(false)
    self:onOpened(player)
    -- optional LDtk field: dialogue shown after opening (the reward stays visible under it)
    if self.fields.dialogueId then
        DialogueBox.show(self.fields.dialogueId, nil, self.fields.helperImage)
    end
end

-- Gives the player whatever the LDtk entity's fields say the chest holds:
--   ability (String) power-up name, icon from images/PowerUps/<name>
--   item    (String) a pickup name from Drops.ITEMS (e.g. "Heart", or "Key" with a keyId field).
--                    It's collected straight away, exactly as if the player had touched it.
function Chest:onOpened(player)
    local fields = self.fields
    local ability = fields.ability
    if ability then
        player:grantAbility(ability)
        self:showReward(gfx.image.new("images/PowerUps/" .. ability))
    end

    if fields.item then
        local record = Drops.newRecord(fields.item, { keyId = fields.keyId })
        local pickup = Drops.spawn(record, 0, 0)
        self:showReward(pickup:getImage(), player) -- items float over the player's head
        pickup:pickUp(player) -- runs its onPickUp, then removes the sprite
    end
end

-- Shows the reward image floating above the open chest, then clears it.
-- Pass `follow` (a sprite) to show it above that sprite's hitbox instead, tracking it as it moves.
function Chest:showReward(image, follow)
    if not image then return end
    self:hideReward()

    self.reward = gfx.sprite.new(image)
    self.reward:setZIndex(Z_INDEXES.Player + 1)
    self.reward:setCenter(0.5, 1)

    if follow then
        local function stayAbove(reward)
            local x, y = follow:getBounds() -- top-left, whatever the sprite's center
            local rect = follow:getCollideRect()
            reward:moveTo(x + rect.x + rect.width / 2, y + rect.y - 2)
        end
        stayAbove(self.reward)
        self.reward.update = stayAbove
    else
        local x, y = self:getPosition() -- bottom-left of the chest
        local _, h = openImage:getSize()
        self.reward:moveTo(x + CHEST_WIDTH / 2, y - h - 2)
    end
    self.reward:add()

    self.rewardTimer = pd.timer.performAfterDelay(REWARD_SHOW_MS, function()
        self:hideReward()
    end)
end

function Chest:hideReward()
    if self.rewardTimer then
        self.rewardTimer:remove()
        self.rewardTimer = nil
    end
    if self.reward then
        self.reward:remove()
        self.reward = nil
    end
end

-- the prompt and reward are their own sprites, so take them with the chest when the level unloads
function Chest:remove()
    self:setPromptVisible(false)
    self:hideReward()
    Chest.super.remove(self)
end

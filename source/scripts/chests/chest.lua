local pd <const> = playdate
local gfx <const> = pd.graphics

local CHEST_WIDTH <const> = 20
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

-- little "A" bubble shown above the chest while the player can open it
-- The letter is drawn pixel by pixel: the system font's "A" is taller than the bubble and got clipped.
local PROMPT_GLYPH <const> = {
    "..###..",
    ".##.##.",
    "##...##",
    "##...##",
    "#######",
    "#######",
    "##...##",
    "##...##",
    "##...##",
}
local promptImage <const> = gfx.image.new(15, 15)
gfx.pushContext(promptImage)
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRoundRect(0, 0, 15, 15, 4)
    gfx.setColor(gfx.kColorBlack)
    gfx.drawRoundRect(0, 0, 15, 15, 4)
    for row, line in ipairs(PROMPT_GLYPH) do
        for col = 1, #line do
            if line:sub(col, col) == "#" then
                gfx.fillRect(3 + col, 2 + row, 1, 1)
            end
        end
    end
gfx.popContext()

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

    self.prompt = gfx.sprite.new(promptImage)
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
        DialogueBox.show(self.fields.dialogueId)
    end
end

-- Gives the player whatever the LDtk entity's fields say the chest holds.
function Chest:onOpened(player)
    local ability = self.fields.ability
    if ability then
        player:grantAbility(ability)
        self:showReward(gfx.image.new("images/PowerUps/" .. ability))
    end
end

-- Shows the reward image floating above the open chest, then clears it.
function Chest:showReward(image)
    if not image then return end
    self:hideReward()

    local x, y = self:getPosition() -- bottom-left of the chest
    local _, h = openImage:getSize()
    self.reward = gfx.sprite.new(image)
    self.reward:setZIndex(Z_INDEXES.Player + 1)
    self.reward:setCenter(0.5, 1)
    self.reward:moveTo(x + CHEST_WIDTH / 2, y - h - 2)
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

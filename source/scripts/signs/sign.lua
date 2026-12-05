local pd <const> = playdate
local gfx <const> = pd.graphics

-- A sign the player can read: stand in front of it, an "A" bubble appears, press A to
-- open its dialogue. It can be read again any number of times.
--
-- LDtk entity "Sign" (32x32, pivot top-left), fields:
--   dialogueId (String)  key into Dialogues (scripts/dialogue/dialogues.lua)
--   helperImage (String) optional: picture shown in the box, a name in images/helpers/

local SIGN_SIZE <const> = 20

--- @class Sign : playdate.graphics.sprite
--- @overload fun(...): Sign
Sign = {}
class("Sign").extends(gfx.sprite)

local signImage <const> = gfx.image.new("images/signs/sign_symbol")
assert(signImage, "missing images/signs/sign_symbol.png")

function Sign:init(x, y, entity)
    Sign.super.init(self)
    self.fields = (entity and entity.fields) or {}
    self.dialogueId = self.fields.dialogueId

    self:setImage(signImage)
    self:setCenter(0, 0)
    self:moveTo(x, y)
    self:setCollideRect(0, 0, SIGN_SIZE, SIGN_SIZE)
    self:setZIndex(Z_INDEXES.Pickup) -- behind the player
    self:setTag(TAGS.Interactable)    -- the player overlaps it instead of being blocked
    self:add()

    self.prompt = gfx.sprite.new(A_PROMPT_IMAGE)
    self.prompt:setZIndex(Z_INDEXES.Player + 1)
    self.prompt:moveTo(x + SIGN_SIZE / 2, y - 10)
end

function Sign:update()
    Sign.super.update(self)

    local playerHere = self:isPlayerOverlapping()
    self:setPromptVisible(playerHere)

    -- the game pauses while dialogue is open, so this only runs when the box is closed
    if playerHere and self.dialogueId and pd.buttonJustPressed(pd.kButtonA) then
        DialogueBox.show(self.dialogueId, nil, self.fields.helperImage)
    end
end

function Sign:isPlayerOverlapping()
    for _, s in ipairs(self:overlappingSprites()) do
        if s:getTag() == TAGS.Player and not s.dead then
            return true
        end
    end
    return false
end

function Sign:setPromptVisible(visible)
    if visible and not self.promptShown then
        self.prompt:add()
    elseif not visible and self.promptShown then
        self.prompt:remove()
    end
    self.promptShown = visible
end

-- the prompt is its own sprite, so take it with the sign when the level unloads
function Sign:remove()
    self:setPromptVisible(false)
    Sign.super.remove(self)
end

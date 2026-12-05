local pd <const> = playdate
local gfx <const> = playdate.graphics

-- One on-screen dialogue box shared by the whole game. Show it with
-- DialogueBox.show("someId") (ids live in scripts/dialogue/dialogues.lua).
-- While it is open main.lua pauses the game; A or B finishes typing / advances a page.
--
-- Helper images: a dialogue can show a picture centered above the box (e.g. a turning
-- crank). Give it by name, which is a file in images/helpers/:
--   animated: images/helpers/<name>-table-<w>-<h>.png  (a sprite sheet, frames left to right)
--   still:    images/helpers/<name>.png
-- Pick one in dialogues.lua (helperImage = "crank" on the entry) or per trigger with the
-- LDtk field helperImage, which wins over the dialogue's own.
DialogueBox = {
    pages = nil,
    page = 1,
    shownChars = 0,
    onClosed = nil,
    helper = nil, -- { frames = imagetable or nil, image = image or nil }
    queue = {},   -- dialogues asked for while one was already open
}

local BOX_X <const> = 8
local BOX_H <const> = 64
local BOX_Y <const> = 240 - BOX_H - 8
local BOX_W <const> = 400 - BOX_X * 2
local PADDING <const> = 8
local CHARS_PER_FRAME <const> = 1
local HELPER_FRAME_MS <const> = 80 -- animated helpers: time per frame
local HELPER_PANEL_PAD <const> = 6 -- white border around the helper image
local HELPER_GAP <const> = 4       -- space between the helper panel and the box

local helperCache = {}

-- Loads images/helpers/<name> once, as a sprite sheet if there is one, otherwise a still image.
local function loadHelper(name)
    if not name or name == "" then return nil end
    local cached = helperCache[name]
    if cached ~= nil then return cached or nil end

    local path = "images/helpers/" .. name
    local frames = gfx.imagetable.new(path)
    local helper
    if frames and #frames > 0 then
        helper = { frames = frames }
    else
        local image = gfx.image.new(path)
        if image then helper = { image = image } end
    end
    if not helper then
        print("DialogueBox: no helper image '" .. path .. "'")
    end
    helperCache[name] = helper or false
    return helper
end

function DialogueBox.isOpen()
    return DialogueBox.pages ~= nil
end

-- Returns false if the id doesn't exist (so a typo in LDtk doesn't freeze the game).
-- If a dialogue is already open, this one plays right after it closes.
-- helperImage (optional) overrides the dialogue's own helperImage.
function DialogueBox.show(id, onClosed, helperImage)
    local pages = Dialogues[id]
    if not pages then
        print("DialogueBox: no dialogue with id '" .. tostring(id) .. "'")
        return false
    end
    if type(pages) == "string" then pages = { pages } end

    if DialogueBox.isOpen() then
        table.insert(DialogueBox.queue, { id = id, onClosed = onClosed, helperImage = helperImage })
        return true
    end

    DialogueBox.pages = pages
    DialogueBox.page = 1
    DialogueBox.shownChars = 0
    DialogueBox.onClosed = onClosed
    DialogueBox.helper = loadHelper(helperImage or pages.helperImage)
    return true
end

function DialogueBox.close()
    local cb = DialogueBox.onClosed
    DialogueBox.pages = nil
    DialogueBox.onClosed = nil
    DialogueBox.helper = nil
    -- the sprite system only redraws dirty areas, so make it paint over the box
    gfx.sprite.addDirtyRect(0, 0, 400, 240)
    if cb then cb() end

    local nextUp = table.remove(DialogueBox.queue, 1)
    if nextUp and not DialogueBox.isOpen() then
        DialogueBox.show(nextUp.id, nextUp.onClosed, nextUp.helperImage)
    end
end

-- Called by main.lua every frame while the box is open
function DialogueBox.update()
    if not DialogueBox.isOpen() then return end

    local text = DialogueBox.pages[DialogueBox.page]
    local pressed = pd.buttonJustPressed(pd.kButtonA) or pd.buttonJustPressed(pd.kButtonB)

    if DialogueBox.shownChars < #text then
        if pressed then
            DialogueBox.shownChars = #text -- skip the typing
        else
            DialogueBox.shownChars = math.min(#text, DialogueBox.shownChars + CHARS_PER_FRAME)
        end
    elseif pressed then
        if DialogueBox.page < #DialogueBox.pages then
            DialogueBox.page += 1
            DialogueBox.shownChars = 0
        else
            DialogueBox.close()
        end
    end
end

-- Draws over whatever is on screen, ignoring the camera's draw offset
function DialogueBox.draw()
    if not DialogueBox.isOpen() then return end

    local text = DialogueBox.pages[DialogueBox.page]

    gfx.pushContext()
    gfx.setDrawOffset(0, 0)
    gfx.setColor(gfx.kColorWhite)
    gfx.fillRoundRect(BOX_X, BOX_Y, BOX_W, BOX_H, 4)
    gfx.setColor(gfx.kColorBlack)
    gfx.setLineWidth(2)
    gfx.drawRoundRect(BOX_X + 2, BOX_Y + 2, BOX_W - 4, BOX_H - 4, 4)

    -- helper image, centered just above the box on a white panel (the game behind can be
    -- black, which would hide black line art)
    local helper = DialogueBox.helper
    if helper then
        local image = helper.image
        if helper.frames then
            local i = (pd.getCurrentTimeMilliseconds() // HELPER_FRAME_MS) % #helper.frames + 1
            image = helper.frames:getImage(i)
        end
        local w, h = image:getSize()
        local panelW, panelH = w + HELPER_PANEL_PAD * 2, h + HELPER_PANEL_PAD * 2
        local panelX = (400 - panelW) // 2
        local panelY = BOX_Y - HELPER_GAP - panelH
        gfx.setColor(gfx.kColorWhite)
        gfx.fillRoundRect(panelX, panelY, panelW, panelH, 4)
        gfx.setColor(gfx.kColorBlack)
        gfx.drawRoundRect(panelX + 2, panelY + 2, panelW - 4, panelH - 4, 4)
        image:draw(panelX + HELPER_PANEL_PAD, panelY + HELPER_PANEL_PAD)
    end

    gfx.setImageDrawMode(gfx.kDrawModeFillBlack)
    gfx.drawTextInRect(
        string.sub(text, 1, DialogueBox.shownChars),
        BOX_X + PADDING, BOX_Y + PADDING,
        BOX_W - PADDING * 2, BOX_H - PADDING * 2
    )

    -- blinking "more" arrow once the page is fully typed
    if DialogueBox.shownChars >= #text and (pd.getCurrentTimeMilliseconds() // 400) % 2 == 0 then
        local ax, ay = BOX_X + BOX_W - 16, BOX_Y + BOX_H - 14
        gfx.fillTriangle(ax, ay, ax + 8, ay, ax + 4, ay + 5)
    end
    gfx.popContext()
end

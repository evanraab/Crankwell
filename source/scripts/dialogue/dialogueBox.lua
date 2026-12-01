local pd <const> = playdate
local gfx <const> = playdate.graphics

-- One on-screen dialogue box shared by the whole game. Show it with
-- DialogueBox.show("someId") (ids live in scripts/dialogue/dialogues.lua).
-- While it is open main.lua pauses the game; A or B finishes typing / advances a page.
DialogueBox = {
    pages = nil,
    page = 1,
    shownChars = 0,
    onClosed = nil,
    queue = {},   -- dialogues asked for while one was already open
}

local BOX_X <const> = 8
local BOX_H <const> = 64
local BOX_Y <const> = 240 - BOX_H - 8
local BOX_W <const> = 400 - BOX_X * 2
local PADDING <const> = 8
local CHARS_PER_FRAME <const> = 1

function DialogueBox.isOpen()
    return DialogueBox.pages ~= nil
end

-- Returns false if the id doesn't exist (so a typo in LDtk doesn't freeze the game).
-- If a dialogue is already open, this one plays right after it closes.
function DialogueBox.show(id, onClosed)
    local pages = Dialogues[id]
    if not pages then
        print("DialogueBox: no dialogue with id '" .. tostring(id) .. "'")
        return false
    end
    if type(pages) == "string" then pages = { pages } end

    if DialogueBox.isOpen() then
        table.insert(DialogueBox.queue, { id = id, onClosed = onClosed })
        return true
    end

    DialogueBox.pages = pages
    DialogueBox.page = 1
    DialogueBox.shownChars = 0
    DialogueBox.onClosed = onClosed
    return true
end

function DialogueBox.close()
    local cb = DialogueBox.onClosed
    DialogueBox.pages = nil
    DialogueBox.onClosed = nil
    -- the sprite system only redraws dirty areas, so make it paint over the box
    gfx.sprite.addDirtyRect(0, 0, 400, 240)
    if cb then cb() end

    local nextUp = table.remove(DialogueBox.queue, 1)
    if nextUp and not DialogueBox.isOpen() then
        DialogueBox.show(nextUp.id, nextUp.onClosed)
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

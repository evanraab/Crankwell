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
-- Choices: a page can be a table instead of a string, to ask the player a question:
--   { text = "Want to help?", choices = { { label = "Yes", next = "helpYes" },
--                                          { label = "No",  next = "helpNo"  } } }
-- The options show as stacked bubbles above the box on the right; Up/Down moves the arrow, A picks. `next` is another id in dialogues.lua
-- that then plays (and can ask more questions); with no `next` the dialogue just closes.
-- A choice can also open doors: switchId = "EventSwitch" opens the SwitchDoors in the current
-- room whose LDtk switchId field matches (other rooms are not affected, so every room can use
-- the same id). event = "someEvent"
-- starts an EventScripts entry instead, for anything fancier (it runs after the box closes).
-- An optional `id` on a choice is passed to onClosed(choiceId) of the dialogue, along with
-- DialogueBox.lastChoice, so game code can react to what was picked.
-- Pick one in dialogues.lua (helperImage = "crank" on the entry) or per trigger with the
-- LDtk field helperImage, which wins over the dialogue's own.
DialogueBox = {
    pages = nil,
    page = 1,
    shownChars = 0,
    onClosed = nil,
    helper = nil, -- { frames = imagetable or nil, image = image or nil }
    queue = {},   -- dialogues asked for while one was already open
    backdrop = nil, -- screenshot of the game taken when the box opened; redrawn under the UI
    cursor = 1,   -- selected choice while a choice page is showing
    lastChoice = nil, -- id (or label) of the last choice picked in this dialogue
    lastChoiceDef = nil, -- the whole choice table, only valid inside onClosed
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

local CHOICE_BUBBLE_H <const> = 24
local CHOICE_BUBBLE_GAP <const> = 4
local CHOICE_BUBBLE_PAD <const> = 8
local CHOICE_ARROW_W <const> = 12

local function pageText(page)
    if type(page) == "table" then return page.text or "" end
    return page
end

local function pageChoices(page)
    if type(page) == "table" and page.choices and #page.choices > 0 then return page.choices end
    return nil
end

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
function DialogueBox.show(id, onClosed, helperImage, keepBackdrop)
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

    -- the game is frozen while the box is open, so keep a picture of it to repaint under
    -- the box each frame (the options above the box change, and would leave trails)
    if not keepBackdrop then DialogueBox.backdrop = gfx.getDisplayImage() end
    DialogueBox.pages = pages
    DialogueBox.page = 1
    DialogueBox.shownChars = 0
    DialogueBox.cursor = 1
    DialogueBox.lastChoice = nil
    DialogueBox.lastChoiceDef = nil
    DialogueBox.onClosed = onClosed
    DialogueBox.helper = loadHelper(helperImage or pages.helperImage)
    return true
end

function DialogueBox.close()
    local cb = DialogueBox.onClosed
    local choice = DialogueBox.lastChoice
    DialogueBox.pages = nil
    DialogueBox.lastChoice = nil
    DialogueBox.onClosed = nil
    DialogueBox.helper = nil
    -- the sprite system only redraws dirty areas, so make it paint over the box
    gfx.sprite.addDirtyRect(0, 0, 400, 240)
    if cb then cb(choice) end
    DialogueBox.lastChoiceDef = nil

    local nextUp = table.remove(DialogueBox.queue, 1)
    if nextUp and not DialogueBox.isOpen() then
        DialogueBox.show(nextUp.id, nextUp.onClosed, nextUp.helperImage, true)
    else
        DialogueBox.backdrop = nil
    end
end

-- Called by main.lua every frame while the box is open
function DialogueBox.update()
    if not DialogueBox.isOpen() then return end

    local page = DialogueBox.pages[DialogueBox.page]
    local text = pageText(page)
    local choices = pageChoices(page)
    local pressed = pd.buttonJustPressed(pd.kButtonA) or pd.buttonJustPressed(pd.kButtonB)

    if DialogueBox.shownChars < #text then
        if pressed then
            DialogueBox.shownChars = #text -- skip the typing
        else
            DialogueBox.shownChars = math.min(#text, DialogueBox.shownChars + CHARS_PER_FRAME)
        end
    elseif choices then
        -- question fully typed: move the cursor, A picks (B does nothing so it can't skip a choice)
        if pd.buttonJustPressed(pd.kButtonUp) then
            DialogueBox.cursor = (DialogueBox.cursor - 2) % #choices + 1
        elseif pd.buttonJustPressed(pd.kButtonDown) then
            DialogueBox.cursor = DialogueBox.cursor % #choices + 1
        elseif pd.buttonJustPressed(pd.kButtonA) then
            local choice = choices[DialogueBox.cursor]
            DialogueBox.lastChoice = choice.id or choice.label
            DialogueBox.lastChoiceDef = choice
            -- optional effects of picking this option
            if choice.switchId then Switch.fireInCurrentRoom(choice.switchId) end -- opens this room's SwitchDoors with that id
            if choice.event then Events.trigger(choice.event) end    -- EventScripts key; runs once the box closes
            local nextPages = choice.next and Dialogues[choice.next]
            if choice.next and not nextPages then
                print("DialogueBox: no dialogue with id '" .. tostring(choice.next) .. "'")
            end
            if type(nextPages) == "string" then nextPages = { nextPages } end
            if nextPages then
                DialogueBox.pages = nextPages
                DialogueBox.page = 1
                DialogueBox.shownChars = 0
                DialogueBox.cursor = 1
                if nextPages.helperImage then DialogueBox.helper = loadHelper(nextPages.helperImage) end
            else
                DialogueBox.close()
            end
        end
    elseif pressed then
        if DialogueBox.page < #DialogueBox.pages then
            DialogueBox.page += 1
            DialogueBox.shownChars = 0
            DialogueBox.cursor = 1
        else
            DialogueBox.close()
        end
    end
end

-- Draws over whatever is on screen, ignoring the camera's draw offset
function DialogueBox.draw()
    if not DialogueBox.isOpen() then return end

    local page = DialogueBox.pages[DialogueBox.page]
    local text = pageText(page)
    local choices = pageChoices(page)

    gfx.pushContext()
    gfx.setDrawOffset(0, 0)
    if DialogueBox.backdrop then DialogueBox.backdrop:draw(0, 0) end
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

    -- options: stacked bubbles above the box on the right, first option on top
    if choices and DialogueBox.shownChars >= #text then
        local widest = 0
        for _, choice in ipairs(choices) do
            widest = math.max(widest, (gfx.getTextSize(choice.label or "?")))
        end
        local bw = widest + CHOICE_BUBBLE_PAD * 2 + CHOICE_ARROW_W
        local bx = BOX_X + BOX_W - bw
        local top = BOX_Y - CHOICE_BUBBLE_GAP
            - #choices * CHOICE_BUBBLE_H - (#choices - 1) * CHOICE_BUBBLE_GAP
        for i, choice in ipairs(choices) do
            local by = top + (i - 1) * (CHOICE_BUBBLE_H + CHOICE_BUBBLE_GAP)
            gfx.setColor(gfx.kColorWhite)
            gfx.fillRoundRect(bx, by, bw, CHOICE_BUBBLE_H, 4)
            gfx.setColor(gfx.kColorBlack)
            gfx.setLineWidth(2)
            gfx.drawRoundRect(bx + 1, by + 1, bw - 2, CHOICE_BUBBLE_H - 2, 4)
            if i == DialogueBox.cursor then
                local ay = by + CHOICE_BUBBLE_H // 2
                gfx.fillTriangle(bx + CHOICE_BUBBLE_PAD, ay - 5, bx + CHOICE_BUBBLE_PAD, ay + 5,
                    bx + CHOICE_BUBBLE_PAD + 6, ay)
            end
            gfx.drawText(choice.label or "?", bx + CHOICE_BUBBLE_PAD + CHOICE_ARROW_W,
                by + (CHOICE_BUBBLE_H - 14) // 2)
        end
    -- blinking "more" arrow once the page is fully typed
    elseif DialogueBox.shownChars >= #text and (pd.getCurrentTimeMilliseconds() // 400) % 2 == 0 then
        local ax, ay = BOX_X + BOX_W - 16, BOX_Y + BOX_H - 14
        gfx.fillTriangle(ax, ay, ax + 8, ay, ax + 4, ay + 5)
    end
    gfx.popContext()
end

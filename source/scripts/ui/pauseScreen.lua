local pd <const> = playdate
local gfx <const> = pd.graphics

local SCREEN_W <const> = 400
local SCREEN_H <const> = 240
local PANEL_W <const> = 200         -- the system menu covers the right half; only this shows
local ICON_SCALE <const> = 2
local TEXT_SCALE <const> = 2

local flowerImage <const> = gfx.image.new("images/haypile/flower")
assert(flowerImage, "missing images/haypile/flower.png")

-- White text on a transparent image, so it can be scaled up crisply
local function textImage(text)
    local w, h = gfx.getTextSize(text)
    local image = gfx.image.new(w, h)
    gfx.pushContext(image)
    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.drawText(text, 0, 0)
    gfx.popContext()
    return image
end

-- What shows beside the system menu when the game is paused (Menu button).
-- main.lua calls PauseScreen.show from playdate.gameWillPause.
PauseScreen = {}

function PauseScreen.show(player)
    local image = gfx.image.new(SCREEN_W, SCREEN_H, gfx.kColorBlack)
    gfx.pushContext(image)

    local title = textImage("Haypile")
    local titleW, titleH = title:getSize()
    local countImage = textImage(tostring(player.haypile or 0))
    local countW, countH = countImage:getSize()
    local iconW, iconH = flowerImage:getSize()

    local rowW = iconW * ICON_SCALE + 6 + countW * TEXT_SCALE
    local rowH = math.max(iconH * ICON_SCALE, countH * TEXT_SCALE)
    local top = math.floor((SCREEN_H - (titleH + 10 + rowH)) / 2)

    title:draw(math.floor((PANEL_W - titleW) / 2), top)

    local rowY = top + titleH + 10
    local x = math.floor((PANEL_W - rowW) / 2)
    flowerImage:drawScaled(x, rowY + math.floor((rowH - iconH * ICON_SCALE) / 2), ICON_SCALE)
    x += iconW * ICON_SCALE + 6
    countImage:drawScaled(x, rowY + math.floor((rowH - countH * TEXT_SCALE) / 2), TEXT_SCALE)

    gfx.popContext()
    pd.setMenuImage(image)
end

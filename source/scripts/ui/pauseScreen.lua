local pd <const> = playdate
local gfx <const> = pd.graphics

local SCREEN_W <const> = 400
local SCREEN_H <const> = 240
local PANEL_W <const> = 200          -- the system menu covers the right half; only this shows
local MARGIN <const> = 8

local PLAYER_SCALE <const> = 3
local ICON_SCALE <const> = 2
local TEXT_SCALE <const> = 2
local LOST_HEART_ALPHA <const> = 0.3

local GAP_AFTER_PLAYER <const> = 6
local GAP_AFTER_HEARTS <const> = 8

local playerImage <const> = gfx.imagetable.new("images/Pika/player-table-32-32"):getImage(1) -- idle
local heartImage <const> = gfx.image.new("images/items/hearts/player-heart")
local flowerImage <const> = gfx.image.new("images/haypile/flower")
assert(playerImage, "missing images/Pika/player-table-32-32.png")
assert(heartImage, "missing images/items/hearts/player-heart.png")
assert(flowerImage, "missing images/haypile/flower.png")

-- player-heart.png is 20x20 but the heart spans columns 2-17 and rows 4-15
local HEART_SCALE <const> = 2
local HEART_SIDE_PADDING <const> = 2 * HEART_SCALE
local HEART_TOP_PADDING <const> = 4 * HEART_SCALE
local HEART_DRAWN_H <const> = 12 * HEART_SCALE
local HEART_GAP <const> = 4
local HEART_ROW_GAP <const> = 4
local HEART_W <const>, HEART_H <const> = heartImage:getSize()
local HEART_STEP <const> = 16 * HEART_SCALE + HEART_GAP
local HEARTS_PER_ROW <const> = math.max(1, (PANEL_W - 2 * MARGIN + HEART_GAP) // HEART_STEP)

-- full and lost (dithered, so the max still shows) hearts at display size
local fullHeart <const> = heartImage:scaledImage(HEART_SCALE)
local lostHeart <const> = heartImage:fadedImage(LOST_HEART_ALPHA, gfx.image.kDitherTypeBayer4x4):scaledImage(HEART_SCALE)

-- Heart-piece meter: an empty white heart outline that fills in a third per piece collected,
-- starting top left, then top right, then the bottom. The art is white on transparent.
local pieceOutline <const> = gfx.image.new("images/items/hearts/heart-ui-outline"):scaledImage(HEART_SCALE)
local piecePieces <const> = {}
for i = 1, 3 do
    piecePieces[i] = gfx.image.new("images/items/hearts/heart-ui-piece" .. i):scaledImage(HEART_SCALE)
end

local function drawPieceHeart(x, y, pieces)
    pieceOutline:draw(x, y)
    for i = 1, math.min(pieces, #piecePieces) do
        piecePieces[i]:draw(x, y)
    end
end

local function heartRowsHeight(max)
    local rows = math.ceil(math.max(max, 1) / HEARTS_PER_ROW)
    return rows * (HEART_DRAWN_H + HEART_ROW_GAP) - HEART_ROW_GAP
end

-- the 32x32 idle frame has 8 empty rows above the ears
local PLAYER_TOP_PADDING <const> = 8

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

local function centeredX(w)
    return math.floor((PANEL_W - w) / 2)
end

-- Rows of hearts, centred, wrapping when the max outgrows a row. Full hearts first, then the
-- lost ones. Returns the height used.
local function drawHearts(y, current, max)
    local rows = math.ceil(max / HEARTS_PER_ROW)
    for row = 0, rows - 1 do
        local first = row * HEARTS_PER_ROW + 1
        local count = math.min(HEARTS_PER_ROW, max - first + 1)
        local x = centeredX(count * HEART_STEP - HEART_GAP) - HEART_SIDE_PADDING
        local rowY = y + row * (HEART_DRAWN_H + HEART_ROW_GAP) - HEART_TOP_PADDING
        for i = first, first + count - 1 do
            (i <= current and fullHeart or lostHeart):draw(x, rowY)
            x += HEART_STEP
        end
    end
    return heartRowsHeight(max)
end

-- Player Status: what shows beside the system menu when the game is paused (Menu button).
-- The player, their hearts (current out of max) and their Haypile total.
-- main.lua calls PauseScreen.show from playdate.gameWillPause.
PauseScreen = {}

function PauseScreen.show(player)
    local image = gfx.image.new(SCREEN_W, SCREEN_H, gfx.kColorBlack)
    gfx.pushContext(image)

    local health = player.health
    local current, max = health and health.current or 0, health and health.max or 0

    local countImage = textImage(tostring(player.haypile or 0))
    local countW, countH = countImage:getSize()
    local iconW, iconH = flowerImage:getSize()
    local playerW, playerH = playerImage:getSize()
    local playerDrawnH = (playerH - PLAYER_TOP_PADDING) * PLAYER_SCALE
    local haypileRowH = math.max(iconH * ICON_SCALE, countH * TEXT_SCALE)

    -- centre everything vertically in the panel
    local heartsH = heartRowsHeight(max)
    local pieceH = HEART_DRAWN_H
    local totalH = playerDrawnH + GAP_AFTER_PLAYER
        + heartsH + GAP_AFTER_HEARTS + pieceH + GAP_AFTER_HEARTS + haypileRowH
    local y = math.max(MARGIN, math.floor((SCREEN_H - totalH) / 2))

    playerImage:drawScaled(centeredX(playerW * PLAYER_SCALE), y - PLAYER_TOP_PADDING * PLAYER_SCALE, PLAYER_SCALE)
    y += playerDrawnH + GAP_AFTER_PLAYER

    y += drawHearts(y, current, max) + GAP_AFTER_HEARTS

    -- heart piece meter, centred on the heart itself (not its transparent padding)
    local pieceX = centeredX(16 * HEART_SCALE) - HEART_SIDE_PADDING
    drawPieceHeart(pieceX, y - HEART_TOP_PADDING, player.heartPieces or 0)
    y += pieceH + GAP_AFTER_HEARTS

    local rowW = iconW * ICON_SCALE + 6 + countW * TEXT_SCALE
    local x = centeredX(rowW)
    flowerImage:drawScaled(x, y + math.floor((haypileRowH - iconH * ICON_SCALE) / 2), ICON_SCALE)
    x += iconW * ICON_SCALE + 6
    countImage:drawScaled(x, y + math.floor((haypileRowH - countH * TEXT_SCALE) / 2), TEXT_SCALE)

    gfx.popContext()
    pd.setMenuImage(image)
end

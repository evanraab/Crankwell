local gfx <const> = playdate.graphics

-- Little "A" bubble shown above things the player can interact with (chests, signs).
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

A_PROMPT_IMAGE = gfx.image.new(15, 15)
gfx.pushContext(A_PROMPT_IMAGE)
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

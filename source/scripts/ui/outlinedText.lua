local gfx <const> = playdate.graphics

-- World-space text style: white text with a 1px black outline, no bubble behind it, so it
-- reads on both the black background and white tiles. Use this for any text drawn in the game world.
--- Returns an image of `text`, sized to fit it exactly (plus the outline).
--- `drawExtra(ox, oy)`, if given, draws an extra icon once per outline offset and once for the fill,
--- using the same offset so the icon gets the outline too. It runs with the matching draw colour set.
function OutlinedTextImage(text, drawExtra)
    local w, h = gfx.getTextSize(text)
    local iconW = drawExtra and 14 or 0 -- room to the left of the text for the icon
    local image = gfx.image.new(iconW + w + 2, h + 2)
    gfx.pushContext(image)
        gfx.setImageDrawMode(gfx.kDrawModeFillBlack)
        gfx.setColor(gfx.kColorBlack)
        for dx = 0, 2 do
            for dy = 0, 2 do
                if dx ~= 1 or dy ~= 1 then
                    gfx.drawText(text, iconW + dx, dy)
                    if drawExtra then drawExtra(dx, dy) end
                end
            end
        end
        gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
        gfx.setColor(gfx.kColorWhite)
        gfx.drawText(text, iconW + 1, 1)
        if drawExtra then drawExtra(1, 1) end
    gfx.popContext()
    return image
end

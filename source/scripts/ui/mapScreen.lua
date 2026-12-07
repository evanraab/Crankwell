local pd <const> = playdate
local gfx <const> = pd.graphics
local ldtk <const> = LDtk

-- Full-screen map, opened and closed with B. While it is open main.lua pauses the game.
--
-- The map has one page per region. A room's region is its LDtk level field "region"
-- (String); rooms without one count as DEFAULT_REGION. Each page is scaled to fit all of
-- that region's rooms, but only rooms the player has been in are drawn
-- (GameScene.visitedLevels). Left/right flips between regions the player has found, in the
-- order they were found. The only marker is a blinking dot where the player is.
MapScreen = {
    scene = nil,
    pages = {},   -- region names, in the order the player found them
    page = 1,
}

local SCREEN_W <const> = 400
local SCREEN_H <const> = 240
local HEADER_H <const> = 24           -- region title strip
local FOOTER_H <const> = 20           -- controls strip
local MARGIN <const> = 12             -- space between the rooms and the screen/strips
local MAX_SCALE <const> = 1 / 5       -- a small region isn't blown up past this (a 400x240 room -> 80x48)
local BLINK_MS <const> = 300
local DEFAULT_REGION <const> = "Cave"

-- level name -> region name, and region name -> world bounds of ALL its rooms (visited or
-- not, so a page's scale and layout stay the same as more of it is revealed)
local regionOfLevel = nil
local regionBounds = nil

local function buildRegionTables()
    regionOfLevel, regionBounds = {}, {}
    for _, name in ipairs(ldtk.get_level_names()) do
        local region = ldtk.get_custom_data(name, "region")
        if type(region) ~= "string" or region == "" then region = DEFAULT_REGION end
        regionOfLevel[name] = region

        local r = ldtk.get_rect(name)
        local b = regionBounds[region]
        if not b then
            regionBounds[region] = { minX = r.x, minY = r.y, maxX = r.x + r.width, maxY = r.y + r.height }
        else
            b.minX = math.min(b.minX, r.x)
            b.minY = math.min(b.minY, r.y)
            b.maxX = math.max(b.maxX, r.x + r.width)
            b.maxY = math.max(b.maxY, r.y + r.height)
        end
    end
end

function MapScreen.isOpen()
    return MapScreen.scene ~= nil
end

function MapScreen.open(scene)
    if not regionOfLevel then buildRegionTables() end
    MapScreen.scene = scene

    -- one page per region with at least one visited room, in order of discovery
    local pages, seen = {}, {}
    for _, name in ipairs(scene.visitOrder) do
        local region = regionOfLevel[name]
        if region and not seen[region] then
            seen[region] = true
            pages[#pages + 1] = region
        end
    end
    MapScreen.pages = pages

    -- open on the region the player is in
    MapScreen.page = 1
    local current = regionOfLevel[scene.level_name]
    for i, region in ipairs(pages) do
        if region == current then MapScreen.page = i end
    end
end

function MapScreen.close()
    MapScreen.scene = nil
    -- the sprite system only redraws dirty areas, so make it paint over the map
    gfx.sprite.addDirtyRect(0, 0, SCREEN_W, SCREEN_H)
end

-- Called by main.lua every frame while the map is open
function MapScreen.update()
    if pd.buttonJustPressed(pd.kButtonB) then
        MapScreen.close()
        return
    end

    local count = #MapScreen.pages
    if count > 1 then
        if pd.buttonJustPressed(pd.kButtonLeft) then
            MapScreen.page = (MapScreen.page - 2) % count + 1
        elseif pd.buttonJustPressed(pd.kButtonRight) then
            MapScreen.page = MapScreen.page % count + 1
        end
    end
end

function MapScreen.draw()
    local scene = MapScreen.scene
    if not scene then return end
    local region = MapScreen.pages[MapScreen.page]

    gfx.pushContext()
    gfx.setDrawOffset(0, 0)
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(0, 0, SCREEN_W, SCREEN_H)

    local b = region and regionBounds[region]
    if b then
        -- fit the whole region into the space between the strips, centered
        local areaW = SCREEN_W - MARGIN * 2
        local areaH = SCREEN_H - HEADER_H - FOOTER_H - MARGIN * 2
        local worldW, worldH = b.maxX - b.minX, b.maxY - b.minY
        local scale = math.min(areaW / worldW, areaH / worldH, MAX_SCALE)
        local originX = (SCREEN_W - worldW * scale) / 2
        local originY = HEADER_H + MARGIN + (areaH - worldH * scale) / 2

        local function toScreen(wx, wy)
            return math.floor(originX + (wx - b.minX) * scale),
                   math.floor(originY + (wy - b.minY) * scale)
        end

        -- visited rooms of this region: white blocks with a 1px black gap between neighbours
        gfx.setColor(gfx.kColorWhite)
        for name in pairs(scene.visitedLevels) do
            if regionOfLevel[name] == region then
                local r = ldtk.get_rect(name)
                local x0, y0 = toScreen(r.x, r.y)
                local x1, y1 = toScreen(r.x + r.width, r.y + r.height)
                gfx.fillRect(x0, y0, x1 - x0 - 1, y1 - y0 - 1)
            end
        end

        -- blinking player dot, only on the player's own region
        local blinkOn = (pd.getCurrentTimeMilliseconds() // BLINK_MS) % 2 == 0
        if blinkOn and regionOfLevel[scene.level_name] == region then
            local px, py = toScreen(scene.player.x, scene.player.y)
            gfx.setColor(gfx.kColorWhite)
            gfx.fillCircleAtPoint(px, py, 4)
            gfx.setColor(gfx.kColorBlack)
            gfx.fillCircleAtPoint(px, py, 2)
        end
    end

    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.drawTextAligned("*" .. (region or DEFAULT_REGION) .. "*", SCREEN_W / 2, 4, kTextAlignment.center)
    local controls = #MapScreen.pages > 1 and "Left/Right: region    B: close" or "B: close"
    gfx.drawTextAligned(controls, SCREEN_W / 2, SCREEN_H - FOOTER_H + 2, kTextAlignment.center)
    gfx.popContext()
end

-- 45° slopes painted in LDtk's wall IntGrid layers (Walls_2, or Snow in snow levels) as
-- SlopeUR (rises to the right) and SlopeUL (rises to the left). Slope tiles aren't tagged
-- Solid, so they get no wall sprite: Playdate collision only does boxes. Instead, movers
-- ask this module where the ground is and snap their feet onto the diagonal (see
-- PlayerCollision:snapToSlopes).
--
-- Only levels that contain at least one slope are stored, so levels without slopes
-- behave exactly as before.

-- Every IntGrid layer that holds walls and slopes. They must share one grid (same size
-- and position): their cells are merged into a single map per level.
local WALL_LAYERS <const> = { "Walls_2", "Snow" }
local SLOPE_KINDS <const> = { SlopeUR = true, SlopeUL = true }

Slopes = {}

-- level_name -> { x, y, width, height, size, cols, cells = { [cellIndex] = "SlopeUR" | "SlopeUL" | "Solid" } }
local levels = {}

function Slopes.addLevel(level_name)
    local base
    local cells = {}
    local hasSlope = false

    for _, layer_name in ipairs(WALL_LAYERS) do
        local layer = LDtk.get_intgrid_layer(level_name, layer_name)
        if layer then
            base = base or layer
            local names = layer.intgrid_names or {}
            for i, value in ipairs(layer.intgrid) do
                if value ~= 0 then
                    local name = names[value]
                    if SLOPE_KINDS[name] then
                        cells[i - 1] = name
                        hasSlope = true
                    elseif not cells[i - 1] then -- a slope from another layer wins
                        cells[i - 1] = "Solid"
                    end
                end
            end
        end
    end
    if not hasSlope then return end

    levels[level_name] = {
        x = base.rect.x,
        y = base.rect.y,
        width = base.rect.width,
        height = base.rect.height,
        size = base.grid_size,
        cols = base.intgrid_width,
        cells = cells,
    }
end

function Slopes.removeLevel(level_name)
    levels[level_name] = nil
end

-- Returns the cell kind at a world point (nil when empty) plus the cell's left, top and
-- size. Returns nothing at all when the point isn't inside a level that has slopes.
local function cellAt(px, py)
    for _, level in pairs(levels) do
        local lx, ly = px - level.x, py - level.y
        if lx >= 0 and ly >= 0 and lx < level.width and ly < level.height then
            local size = level.size
            local cx, cy = lx // size, ly // size
            return level.cells[cy * level.cols + cx], level.x + cx * size, level.y + cy * size, size
        end
    end
end

local function surfaceIn(kind, px, left, top, size)
    if kind == "SlopeUR" then
        return top + size - (px - left)
    elseif kind == "SlopeUL" then
        return top + (px - left)
    end
    return top -- Solid
end

-- The y of the ground under px for feet at feetY: looks at the cell the feet are in and,
-- if that is empty, the cell below. Returns surfaceY and the cell kind, or nil.
function Slopes.surfaceBelow(px, feetY)
    local kind, left, top, size = cellAt(px, feetY - 1)
    if not left then return nil end
    if not kind then
        kind, left, top, size = cellAt(px, top + size)
        if not kind then return nil end
    end
    return surfaceIn(kind, px, left, top, size), kind
end

-- The slope surface closest to feetY at px, looking at the cells one above, at and one
-- below the feet. Unlike surfaceBelow this finds a slope whose diagonal is above the feet
-- (uphill ahead), where the feet's own cell is the empty one under the diagonal. Returns
-- the surfaceY, or nil when there is no slope there. Slopes only, solid cells are ignored.
function Slopes.nearestSurface(px, feetY)
    local best, bestDist
    local _, _, _, size = cellAt(px, feetY - 1)
    if not size then return nil end
    for offset = -size, size, size do
        local kind, left, top, cellSize = cellAt(px, feetY - 1 + offset)
        if Slopes.isSlope(kind) then
            local surface = surfaceIn(kind, px, left, top, cellSize)
            local dist = math.abs(surface - feetY)
            if not bestDist or dist < bestDist then best, bestDist = surface, dist end
        end
    end
    return best
end

function Slopes.isSlope(kind)
    return SLOPE_KINDS[kind] == true
end

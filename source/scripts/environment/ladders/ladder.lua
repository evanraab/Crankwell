local pd <const> = playdate
local gfx <const> = pd.graphics

-- A climbable column, built from the LDtk "Ladders" tile layer (see GameScene:addLadders):
-- each vertical run of ladder tiles becomes one Ladder. The tile layer draws the ladder,
-- so this sprite is invisible and has no collide rect -- it only marks the climbable area
-- and is loaded/unloaded with its level like every other level sprite.
--- @class Ladder : playdate.graphics.sprite
--- @overload fun(...): Ladder
Ladder = {}
class("Ladder").extends(playdate.graphics.sprite)

-- every ladder currently in a loaded level
local active = {}

-- x, y: world-space top-left of the run; width, height in pixels
function Ladder:init(x, y, width, height)
    Ladder.super.init(self)
    self.left = x
    self.top = y
    self.width = width
    self.height = height
    self.centerX = x + width / 2

    self:setCenter(0, 0)
    self:setSize(width, height)
    self:moveTo(x, y)
    self:setVisible(false)
    self:add()
    active[self] = true
end

function Ladder:remove()
    active[self] = nil
    Ladder.super.remove(self)
end

function Ladder:update()
    Ladder.super.update(self)
end

-- The ladder whose column contains x (with `margin` px of slack on each side) and that
-- overlaps the vertical span bodyTop..feet. nil if there is none.
function Ladder.findAt(x, bodyTop, feet, margin)
    margin = margin or 0
    for ladder in pairs(active) do
        if x >= ladder.left - margin and x <= ladder.left + ladder.width + margin
            and feet >= ladder.top and bodyTop < ladder.top + ladder.height then
            return ladder
        end
    end
    return nil
end

-- The top of a ladder that can hold up a body spanning left..right with its feet within
-- `tolerance` px of that top. nil if there is none, or if another ladder carries on upwards
-- from there (e.g. into the room above), since that isn't really a top.
function Ladder.topUnder(left, right, feet, tolerance)
    for ladder in pairs(active) do
        if right > ladder.left and left < ladder.left + ladder.width
            and math.abs(feet - ladder.top) <= tolerance
            and not Ladder.findAt(ladder.centerX, ladder.top - 1, ladder.top - 1) then
            return ladder.top
        end
    end
    return nil
end

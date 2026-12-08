import "scripts/boss/bossHealth"

local DEFAULT_MAX_HEARTS <const> = 3
local MAX_HEARTS_CAP <const> = 10 -- upgrades stop here so the HUD row stays on screen
local INVULNERABLE_FRAMES <const> = 60 -- ~2s at 30fps of immunity after a hit

--- The player's hearts. BossHealth already handles damage and the post-hit immunity;
--- this adds healing and max-heart upgrades on top.
--- @class PlayerHealth : BossHealth
--- @overload fun(...): PlayerHealth
PlayerHealth = {}
class('PlayerHealth').extends(BossHealth)

PlayerHealth.MAX_HEARTS_CAP = MAX_HEARTS_CAP

function PlayerHealth:init(maxHearts)
    PlayerHealth.super.init(self, maxHearts or DEFAULT_MAX_HEARTS, INVULNERABLE_FRAMES)
end

--- Restores up to `amount` hearts (default 1), never past the max.
--- @return integer hearts actually restored
function PlayerHealth:heal(amount)
    if self:isDead() then return 0 end
    local before = self.current
    self.current = math.min(self.max, self.current + (amount or 1))
    return self.current - before
end

-- Back to full, e.g. on respawn
function PlayerHealth:refill()
    self.current = self.max
    self.invulnerableTimer = 0
end

--- Heart-container upgrade: raises the max by `amount` (default 1), capped at MAX_HEARTS_CAP.
--- The new hearts arrive full; pass refill = true to also top up every other heart.
--- @return integer hearts actually added to the max
function PlayerHealth:increaseMax(amount, refill)
    local before = self.max
    self.max = math.min(MAX_HEARTS_CAP, self.max + (amount or 1))
    local added = self.max - before
    if refill then
        self.current = self.max
    else
        self.current = math.min(self.max, self.current + added)
    end
    return added
end

--- Kills outright regardless of immunity (crushing, pits). Doesn't fire onDeath.
function PlayerHealth:empty()
    self.current = 0
    self.invulnerableTimer = 0
end

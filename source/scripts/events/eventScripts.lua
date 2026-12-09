-- The game's scripted events, keyed by id. Each one is function(ev, context), run as a
-- cutscene by scripts/events/events.lua: see the Cutscene helpers there (ev:wait,
-- ev:lockPlayer, ev:say, ev:walkEnemyTo, ev:rumble, ev:explode, ev:spawnNpc, ...).
--
-- Bosses pass { boss = <the boss sprite> } as context when their LDtk `defeatEvent` fires.

local TILE_SIZE <const> = 20

EventScripts = EventScripts or {}

-- First boss beaten: it stumbles to the right side of the room and blows up, and the
-- hub guide pops out of the explosion. The player can walk up and talk to them after.
EventScripts.firstBossDefeated = function(ev, context)
    local boss = context.boss
    ev:lockPlayer()
    ev:wait(30)

    -- right side of the room, a tile in from the edge (the wall), boss hitbox flush with it
    local rect = ev:levelRect()
    local cx, _, cw = boss:getCollideBounds()
    local targetX = rect.x + rect.width - TILE_SIZE - 8 - (cx + cw)
    ev:walkEnemyTo(boss, targetX, 1.5, "patrol")
    boss:changeState("hurt")
    ev:wait(20)

    ev:rumble(boss, 45, 3)
    local x, y = ev:explode(boss)
    ev:wait(10)

    ev:spawnNpc("hubGuide", x, y, { popOut = true })
    ev:wait(40)
    ev:unlockPlayer()
end

-- The game's scripted events, keyed by id. Each one is function(ev, context), run as a
-- cutscene by scripts/events/events.lua: see the Cutscene helpers there (ev:wait,
-- ev:lockPlayer, ev:say, ev:walkEnemyTo, ev:rumble, ev:explode, ev:spawnNpc, ...).
--
-- Bosses pass { boss = <the boss sprite> } as context when their LDtk `defeatEvent` fires.

local TILE_SIZE <const> = 20

EventScripts = EventScripts or {}

-- The avalanche (see avalanche.lua): the player freezes as the room rumbles and the snow starts
-- to come down, then they get control back and have to outrun the pile to the stop zone.
-- Started by an EventTrigger; its `duration` is how many seconds the room takes to fill.
EventScripts.avalanche = function(ev, context)
    ev:lockPlayer()
    Avalanche.begin(context.level, context.rect)
    ev:shake(4, 90)
    ev:wait(90)
    Avalanche.startFilling(context.duration)
    ev:unlockPlayer()
end

-- Reaching the safe spot ends the avalanche: the player drops clear with no control while the
-- snow fills everything above the trigger's top edge, and it's solid from then on. They also
-- respawn here from now on, since older checkpoints are on the other side of the snow.
-- Its EventTrigger has once = false.
EventScripts.avalancheStop = function(ev, context)
    local player = ev:player()
    if not Avalanche.isFilling() or player.dead then return end
    local bottomY = context.area.y

    ev:lockPlayer()
    Avalanche.pour(bottomY)
    ev:shake(5, 25)

    -- never turn solid around the player: wait until they've fallen out of the way
    local frames = 0
    local function isClear()
        local _, top = player:getCollideBounds()
        local _, spriteTop = player:getBounds()
        return spriteTop + top >= bottomY
    end
    ev:waitUntil(function()
        frames += 1
        return (isClear() and not Avalanche.isPouring()) or frames > 90
    end)
    if not isClear() then player:moveTo(player.x, bottomY + TILE_SIZE) end -- held up by something
    SnowSeal.makeSolid(context.level)

    ev:waitUntil(function() frames += 1; return player.grounded or frames > 180 end)
    ev.scene:setRespawnPoint(context.level, player.x, player.y)
    ev:unlockPlayer()
end

-- Opens the way back up: removes the snow and its collision, wherever the player is. Nothing
-- is shown.
EventScripts.clearAvalancheSnow = function()
    SnowSeal.removeAll()
end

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

-- After the first talk with the hub guide: the ground shakes and gives way under both of
-- them and they drop into the room below, the camera following the fall without a room
-- transition. The player can't move until they land. The guide has new lines after.
EventScripts.hubGuideFloorCollapse = function(ev, context)
    local npc = context.npc
    local player = ev:player()
    ev:lockPlayer()
    ev:wait(15)

    -- rumble with dust kicking up
    ev:shake(2, 45)
    for i = 1, 45 do
        if i % 6 == 0 then ev:dustUnder({ player, npc }) end
        ev:yield()
    end

    -- the NPC now lives in the room below (so it keeps updating when the room switches)
    local below = ev:levelBelow(npc.x)
    if below then Events.moveNpcToLevel(npc, below) end

    ev.scene.camera:startFallFollow()
    ev:crumbleFloorUnder({ player, npc })
    npc:startFalling()
    npc:setDialogue("hubGuideAfterFall")

    -- wait for the drop and the landing (with a safety timeout so control always comes back)
    local frames = 0
    ev:waitUntil(function() frames += 1; return not player.grounded or frames > 30 end)
    frames = 0
    ev:waitUntil(function() frames += 1; return (player.grounded and npc.grounded) or frames > 300 end)

    ev:waitUntil(function() frames += 1; return ev.scene.camera:isSettled() or frames > 360 end)
    ev.scene.camera:stopFallFollow()
    ev:wait(10)
    ev:unlockPlayer()
end

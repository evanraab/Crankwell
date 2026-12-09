local gfx <const> = playdate.graphics

-- Event system: scripted moments that run after something happens in the game
-- (a boss dies, a switch is hit, an area is entered...).
--
--   Events.trigger("someId", context)   starts EventScripts.someId (scripts/events/eventScripts.lua)
--
-- Each event script is a plain function(ev, context) that runs as a coroutine: it can wait
-- across frames with ev:wait(frames), ev:say(dialogueId), ev:walkEnemyTo(...) etc. and reads
-- top to bottom like a little cutscene. Only one event runs at a time; any triggered while
-- one is running wait their turn. An event only ever fires once per play session.
--
-- Hooking an action up to an event:
--   * Bosses: set the LDtk String field `defeatEvent` on the boss to an event id.
--   * Anything else: call Events.trigger(id, context) from the code where it happens.
Events = {
    scene = nil,   -- GameScene, set by Events.init
    fired = {},    -- event id -> true once it has started (never fires twice)
    queue = {},    -- { id, context } waiting for the running event to finish
    active = nil,  -- the running Cutscene, or nil
    npcs = {},     -- NPCs spawned by events: { level, kind, x, y } (respawned on level load)
}

EventScripts = EventScripts or {}

--------------------------------------------------------------------------------
-- Cutscene: one running event script plus the helpers it calls
--------------------------------------------------------------------------------

--- @class Cutscene
local Cutscene = {}
Cutscene.__index = Cutscene

local function newCutscene(id, script, context)
    local ev = setmetatable({ id = id, context = context, scene = Events.scene }, Cutscene)
    ev.routine = coroutine.create(function() script(ev, context) end)
    return ev
end

-- Lets one frame pass
function Cutscene:yield()
    coroutine.yield()
end

function Cutscene:wait(frames)
    for _ = 1, frames do coroutine.yield() end
end

function Cutscene:waitUntil(condition)
    while not condition() do coroutine.yield() end
end

function Cutscene:player()
    return self.scene and self.scene.player
end

-- Takes control away from the player (they still fall and land). Released automatically
-- when the event ends, even if the script forgets or errors.
function Cutscene:lockPlayer()
    local p = self:player()
    if p then p:lockControls() end
    self.lockedPlayer = true
end

function Cutscene:unlockPlayer()
    local p = self:player()
    if p then p:unlockControls() end
    self.lockedPlayer = false
end

-- Opens a dialogue (id from scripts/dialogue/dialogues.lua) and waits until it is closed
function Cutscene:say(dialogueId, helperImage)
    local closed = false
    if not DialogueBox.show(dialogueId, function() closed = true end, helperImage) then
        return
    end
    self:waitUntil(function() return closed end)
end

function Cutscene:shake(magnitude, frames)
    if self.scene and self.scene.camera then
        self.scene.camera:shake(magnitude, frames)
    end
end

-- The active level's world rect { x, y, width, height }
function Cutscene:levelRect()
    return self.scene and self.scene.levelRect
end

-- Walks an enemy horizontally to sprite x `targetX` (top-left, world space) at `speed`
-- px/frame, playing its walk animation. Collisions should be off (the scripted state does
-- that), so nothing blocks it or gets hurt by it.
function Cutscene:walkEnemyTo(enemy, targetX, speed, animation)
    speed = speed or 2
    if animation then enemy:changeState(animation) end
    while true do
        local x, y = enemy:getPosition()
        local dx = targetX - x
        if math.abs(dx) <= speed then
            enemy:moveTo(targetX, y)
            break
        end
        enemy.xVelocity = dx > 0 and speed or -speed
        enemy:updateFacing()
        enemy:moveTo(x + enemy.xVelocity, y)
        enemy.x = x + enemy.xVelocity
        coroutine.yield()
    end
    enemy.xVelocity = 0
    enemy.x = enemy:getPosition()
end

-- Shakes a sprite in place and flashes it, building up to an explosion
function Cutscene:rumble(sprite, frames, magnitude)
    magnitude = magnitude or 2
    local x, y = sprite:getPosition()
    for i = 1, frames do
        -- shake harder and flash faster as it goes on
        local t = i / frames
        local m = math.max(1, math.floor(magnitude * (0.5 + t)))
        sprite:moveTo(x + math.random(-m, m), y + math.random(-1, 1))
        local interval = t < 0.5 and 4 or 2
        sprite:setImageDrawMode((i // interval) % 2 == 0 and gfx.kDrawModeInverted or gfx.kDrawModeCopy)
        coroutine.yield()
    end
    sprite:moveTo(x, y)
    sprite:setImageDrawMode(gfx.kDrawModeCopy)
end

-- Blows an enemy up: a few staggered bursts, screen shake, then the normal enemy death
-- (marks it killed in LDtk fields so it never respawns, and removes the sprite).
-- Returns the centre of the explosion in world space.
function Cutscene:explode(enemy)
    local x, y = enemy:getPosition()
    local w, h = enemy:getSize()
    local cx, cy = x + w / 2, y + h / 2

    self:shake(8, 20)
    DeathParticles.burst(cx, cy, DeathParticles.BOSS)
    DeathParticles.burst(cx - w / 4, cy - h / 4, DeathParticles.PLAYER)
    DeathParticles.burst(cx + w / 4, cy + h / 4, DeathParticles.PLAYER)
    HitStop.start(4)

    Enemy.damageEnemy(enemy) -- the base version: Boss overrides damageEnemy to only cost a hit point
    return cx, cy
end

-- Spawns a talkable NPC (kind from NpcTypes in scripts/npcs/npc.lua) at world point x, y
-- (its feet centre). It is remembered, so it is still there whenever the level reloads.
-- opts.popOut = true makes it hop out (e.g. from an explosion) and fall to the floor.
function Cutscene:spawnNpc(kind, x, y, opts)
    return Events.spawnNpc(kind, self.scene.level_name, x, y, opts)
end

--------------------------------------------------------------------------------
-- Events API
--------------------------------------------------------------------------------

function Events.init(scene)
    Events.scene = scene
end

function Events.isRunning()
    return Events.active ~= nil
end

function Events.hasFired(id)
    return Events.fired[id] == true
end

-- Starts event `id` (a key in EventScripts). Returns false if it already fired or doesn't exist.
function Events.trigger(id, context)
    if not id or id == "" or Events.fired[id] then return false end
    local script = EventScripts[id]
    if not script then
        print("Events: no event script named '" .. tostring(id) .. "'")
        return false
    end
    Events.fired[id] = true

    if Events.active then
        table.insert(Events.queue, { id = id, script = script, context = context })
    else
        Events.active = newCutscene(id, script, context)
    end
    return true
end

local function finish(ev)
    if ev.lockedPlayer then ev:unlockPlayer() end
    Events.active = nil
    local nextUp = table.remove(Events.queue, 1)
    if nextUp then
        Events.active = newCutscene(nextUp.id, nextUp.script, nextUp.context)
    end
end

-- Called by main.lua once per frame (not while dialogue / map / hit stop pause the game)
function Events.update()
    local ev = Events.active
    if not ev then return end

    local ok, err = coroutine.resume(ev.routine)
    if not ok then
        print("Events: '" .. ev.id .. "' failed: " .. tostring(err))
        finish(ev)
    elseif coroutine.status(ev.routine) == "dead" then
        finish(ev)
    end
end

--------------------------------------------------------------------------------
-- NPCs spawned by events
--------------------------------------------------------------------------------

function Events.spawnNpc(kind, level, x, y, opts)
    local record = { kind = kind, level = level, x = x, y = y }
    Events.npcs[#Events.npcs + 1] = record

    local npc = Npc(kind, x, y, opts, record)
    -- track it with its level so it goes away when the level unloads
    local scene = Events.scene
    local sprites = scene and scene.loadedLevels[level]
    if sprites then sprites[#sprites + 1] = npc end
    return npc
end

-- Called by GameScene while loading a level: brings back NPCs events left there
function Events.spawnNpcsForLevel(level)
    for _, record in ipairs(Events.npcs) do
        if record.level == level then
            Npc(record.kind, record.x, record.y, nil, record)
        end
    end
end

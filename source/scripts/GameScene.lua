import "CoreLibs/sprites"
local Camera = import "scripts/camera/camera"

local gfx <const> = playdate.graphics
local ldtk <const> = LDtk

local TILE_SIZE = 20
-- The LDtk "Background" tile layer is drawn behind every other
-- sprite, including ones left at the default z of 0
local START_LEVEL <const> = "Level_35" -- respawn here until the player saves a checkpoint
local BACKGROUND_LAYER <const> = "Background"
local BACKGROUND_Z <const> = -1000
-- Tiles painted on the LDtk "Ladders" tile layer are climbable, never solid
local LADDER_LAYER <const> = "Ladders"
local PLATFORM_LAYER <const> = "Platforms" -- jump-through platforms (see addJumpThroughPlatforms)
-- player.y to the bottom of its collide rect (32x32 sprite, centred, rect 6,8,19,23), plus 1px clearance
local PLAYER_FEET_OFFSET <const> = 16

TAGS = {
    Player = 1,
    Hazzard = 2,
    Pickup = 3,
    Enemy = 4,
    Breakable = 5,
    Checkpoint = 6,
    Platform = 7,
    Interactable = 8,
    JumpThrough = 9,
    RollGate = 10,
    Tunnel = 11,
}

Z_INDEXES = {
    Player = 100,
    Pickup = 50,
    Enemy = 40,
    Hazzard = 35,
    Platform = 30,
}

local ENEMY_ENTITIES <const> = {
    PatrolEnemy = true,
    ProjectileEnemy = true,
    ArmoredEnemy = true,
    FlyingEnemy = true,
    Spikeball = true,
    SpikeBall_FixedDistance = true,
    BigHelmet = true,   -- bosses must be listed so resetBosses can respawn them
}

-- Bosses are never revived by reviveEnemies: a defeated boss stays defeated for the session
local BOSS_ENTITIES <const> = {
    BigHelmet = true,
}

-- Path is CASE-SENSITIVE on the device (Windows hides this): must match the folder/file exactly.
-- Simulator: parse the .ldtk JSON and export precomputed Lua levels.
-- Device: load the precomputed Lua levels (parsing the JSON there is slow and memory-hungry).
local usePrecomputedLevels = not playdate.isSimulator

ldtk.load("Levels/World.ldtk", usePrecomputedLevels)

if playdate.isSimulator then
    ldtk.export_to_lua_files()
end

-- Wrappers look up the class globals at call time, so load order doesn't matter
local entitySpawners <const> = {
    Spike = function(x, y, e, rect) Spike(x, y, e, rect) end,
    Spikeball = function(x, y, e) Spikeball(x, y, e) end,
    SpikeBall_FixedDistance = function(x, y, e) SpikeBall_FixedDistance(x, y, e) end,
    PatrolEnemy = function(x, y, e) PatrolEnemy(x, y, e) end,
    ProjectileEnemy = function(x, y, e) ProjectileEnemy(x, y, e) end,
    ArmoredEnemy = function(x, y, e) ArmoredEnemy(x, y, e) end,
    FlyingEnemy = function(x, y, e) FlyingEnemy(x, y, e) end,
    AmbushTrigger = function(x, y, e) AmbushTrigger(x, y, e) end,
    EventTrigger = function(x, y, e) EventTrigger(x, y, e) end,
    Ability = function(x, y, e) Ability(x, y, e) end,
    Key = function(x, y, e) Key(x, y, e) end,
    KeyDoor = function(x, y, e) KeyDoor(x, y, e) end,
    SwitchDoor = function(x, y, e) SwitchDoor(x, y, e) end,
    WarpDoor = function(x, y, e) WarpDoor(x, y, e) end,
    Switch = function(x, y, e) Switch(x, y, e) end,
    BigHelmet = function(x, y, e) BigHelmet(x, y, e) end,
    Checkpoint = function(x, y, e) Checkpoint(x, y, e) end,
    Breakable = function(x, y, e) BreakableBlock(x, y, e) end,
    RollGate = function(x, y, e, rect) RollGate(x, y, e, rect) end,
    Tunnel = function(x, y, e) Tunnel(x, y, e) end,
    MovingPlatform = function(x, y, e) MovingPlatform(x, y, e) end,
    TriggeredPlatform = function(x, y, e) TriggeredPlatform(x, y, e) end,
    TimedPlatform = function(x, y, e) TimedPlatform(x, y, e) end,
    CrumblingPlatform = function(x, y, e) CrumblingPlatform(x, y, e) end,
    BouncePlatform = function(x, y, e) BouncePlatform(x, y, e) end,
    SpringObject = function(x, y, e) SpringObject(x, y, e) end,
    FlutterOrb = function(x, y, e) FlutterOrb(x, y, e) end,
    ProjectileShooter = function(x, y, e) ProjectileShooter(x, y, e) end,
    FireTrap = function(x, y, e) FireTrap(x, y, e) end,
    RetractingSpike = function(x, y, e) RetractingSpike(x, y, e) end,
    Chest = function(x, y, e) Chest(x, y, e) end,
    PushBlock = function(x, y, e) PushBlock(x, y, e) end,
    SlamSwitch = function(x, y, e) SlamSwitch(x, y, e) end,
    DialogueTrigger = function(x, y, e) DialogueTrigger(x, y, e) end,
    Sign = function(x, y, e) Sign(x, y, e) end,
    -- `kind` field picks the NpcTypes entry; optional `dialogueId` field overrides what they
    -- say. Npc positions by its feet, so convert from the box's top-left (pivot 0,0).
    -- e.fields doubles as the NPC's record, so npc:setDialogue() sticks across reloads.
    Npc = function(x, y, e)
        Npc(e.fields.kind, x + e.size.width / 2, y + e.size.height, nil, e.fields)
    end,
    Heart = function(x, y, e) Heart(x, y, e) end,
    HeartPiece = function(x, y, e) HeartPiece(x, y, e) end,
    Haypile = function(x, y, e) Haypile(x, y, e) end,
    Haypile50 = function(x, y, e) Haypile50(x, y, e) end,
}

---@class GameScene
--- @overload fun(...): GameScene
---@field init fun(self: GameScene)
local GameScene = {}

-- If a DebugStart entity is placed anywhere in World.ldtk, the game starts there instead
-- of the normal spawn. Returns { level, x, y } in world space, or nil.
-- On device it's ignored unless DEBUG_START_ON_DEVICE (main.lua) is true, so a forgotten
-- marker can't change where a release build starts once that flag is off.
local function findDebugStart()
    if not playdate.isSimulator and DEBUG_START_ON_DEVICE ~= true then return nil end
    for _, level_name in ipairs(ldtk.get_level_names()) do
        for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
            if entity.name == "DebugStart" then
                local rect = ldtk.get_rect(level_name)
                return { level = level_name, x = rect.x + entity.position.x, y = rect.y + entity.position.y }
            end
        end
    end
    return nil
end

local NEIGHBOUR_DIRECTIONS <const> = { "north", "south", "east", "west" }

-- Everything lives in world coordinates: a level's content is offset by its LDtk world rect.
function GameScene:init()
    self.loadedLevels = {}   -- level name -> sprites created for that level
    -- in init, next to loadedLevels:
    self.enemySprites = {}   -- level name -> enemy sprites only

    self.tileLayers = {}     -- level name -> { tilemap, sprite, walls, ... } per tile layer
    self.removedTiles = {}   -- level name -> set of "col,row" tiles knocked out by events

    self.wantedLevels = {}   -- active level + its neighbours
    self.visitedLevels = {}  -- level name -> true once the player has been in it (map screen)
    self.pendingLoads = {}
    self.levelStarts = {}     -- level name -> {x, y} from PlayerStart entities
    self.checkpoint = nil     -- { level = "Level_2", x = ..., y = ..., sprite = cp }

    Checkpoint.onActivated = function(cp) self:setCheckpoint(cp) end
    Checkpoint.isSaved = function(cp) return self:claimCheckpoint(cp, self.spawningLevel or self.level_name) end
    Enemy.onItemDropped = function(enemy, item) self:trackDroppedItem(enemy, item) end
    Events.init(self)

    self.spawnLevel = "Level_0"
    local debugStart = findDebugStart()
    if debugStart then
        self.spawnLevel = debugStart.level
        print("DebugStart: starting in " .. debugStart.level)
    end
    gfx.setBackgroundColor(gfx.kColorBlack)
    gfx.clear()
    local spawnRect = ldtk.get_rect(self.spawnLevel)

    self:setActiveLevel(self.spawnLevel, true)
    self.camera = Camera.new(self)

    -- Prefer the level's PlayerStart entity (populated by setActiveLevel above) so the
    -- initial spawn always lands on ground the level actually has, regardless of its
    -- tile grid size. Fall back to the old fixed offset for levels without one.
    local start = debugStart or self.levelStarts[self.spawnLevel]
    if start then
        self.spawnX = start.x
        self.spawnY = start.y
    else
        self.spawnX = spawnRect.x + 2 * TILE_SIZE
        self.spawnY = spawnRect.y + 10 * TILE_SIZE
    end
    self.player = Player(self.spawnX, self.spawnY, self)
end

-- Streams in at most one pending level per frame to avoid a hitch.
function GameScene:update()
    local name = table.remove(self.pendingLoads, 1)
    if name and self.wantedLevels[name] then
        self:loadLevel(name)
    end
end

-- Clears every cell in `cells` ("col,row" keys, 0-based) to an empty tile
local function clearTiles(tilemap, cells)
    local data, width = tilemap:getTiles()
    for key in pairs(cells) do
        local col, row = string.match(key, "^(%d+),(%d+)$")
        data[tonumber(row) * width + tonumber(col) + 1] = 0
    end
    tilemap:setTiles(data, width)
end

-- Builds the collision for one tile layer (see addTileLayers). Returns the wall sprites.
local function addLayerWalls(entry)
    if not entry.emptyTiles then return {} end
    local walls = gfx.sprite.addWallSprites(entry.tilemap, entry.emptyTiles, entry.x, entry.y) or {}
    -- marked so slope code can tell level walls from other solid sprites
    for _, wall in ipairs(walls) do
        wall.isWall = true
    end
    return walls
end

function GameScene:addTileLayers(level_name, offsetX, offsetY)
    local layers = {}
    self.tileLayers[level_name] = layers
    local removed = self.removedTiles[level_name]

    for layer_name, layer in pairs(ldtk.get_layers(level_name) or {}) do
        if layer.tiles then
            local tilemap = ldtk.create_tilemap(level_name, layer_name)
            if tilemap then
                if removed then clearTiles(tilemap, removed) end -- holes made by events stay open

                local layerSprite = gfx.sprite.new()
                layerSprite:setTilemap(tilemap)
                layerSprite:setCenter(0, 0)
                layerSprite:moveTo(offsetX, offsetY)
                layerSprite:setZIndex(layer_name == BACKGROUND_LAYER and BACKGROUND_Z or layer.zIndex)
                layerSprite:add()

                local isLadders = layer_name == LADDER_LAYER
                local isPlatforms = layer_name == PLATFORM_LAYER
                local entry = {
                    tilemap = tilemap, sprite = layerSprite, x = offsetX, y = offsetY,
                    emptyTiles = not (isLadders or isPlatforms)
                        and ldtk.get_empty_tileIDs(level_name, "Solid", layer_name) or nil,
                }
                entry.walls = addLayerWalls(entry)
                layers[#layers + 1] = entry
                if isLadders then
                    self:addLadders(tilemap, offsetX, offsetY)
                elseif isPlatforms then
                    self:addJumpThroughPlatforms(tilemap, offsetX, offsetY)
                end
            end
        end
    end
    MapScreen.captureRoom(level_name, layers) -- its shape on the map screen
end

-- One Ladder per vertical run of ladder tiles, so a tall ladder is a single climbable column
function GameScene:addLadders(tilemap, offsetX, offsetY)
    local cols, rows = tilemap:getSize()
    for col = 0, cols - 1 do
        local runStart = nil
        for row = 0, rows do -- one past the last row closes a run that reaches the bottom
            local index = row < rows and tilemap:getTileAtPosition(col + 1, row + 1) or 0
            local filled = index ~= nil and index > 0
            if filled and not runStart then
                runStart = row
            elseif not filled and runStart then
                Ladder(offsetX + col * TILE_SIZE, offsetY + runStart * TILE_SIZE,
                    TILE_SIZE, (row - runStart) * TILE_SIZE)
                runStart = nil
            end
        end
    end
end

-- One JumpThroughPlatform per horizontal run of platform tiles, so a wide platform is
-- one collider (no seams for the player to catch on while walking along it)
function GameScene:addJumpThroughPlatforms(tilemap, offsetX, offsetY)
    local cols, rows = tilemap:getSize()
    for row = 0, rows - 1 do
        local runStart = nil
        for col = 0, cols do -- one past the last column closes a run that reaches the edge
            local index = col < cols and tilemap:getTileAtPosition(col + 1, row + 1) or 0
            local filled = index ~= nil and index > 0
            if filled and not runStart then
                runStart = col
            elseif not filled and runStart then
                JumpThroughPlatform(offsetX + runStart * TILE_SIZE, offsetY + row * TILE_SIZE,
                    (col - runStart) * TILE_SIZE, TILE_SIZE)
                runStart = nil
            end
        end
    end
end

-- The solid ground under world-space span x1..x2: starting at the row containing y, each
-- column's run of solid tiles going down. Returns a list of { col, row } (0-based).
function GameScene:solidCellsBelow(level_name, x1, x2, y)
    local rect = ldtk.get_rect(level_name)
    local cells = {}
    for _, entry in ipairs(self.tileLayers[level_name] or {}) do
        if entry.emptyTiles then
            local empty = {}
            for _, id in ipairs(entry.emptyTiles) do empty[id] = true end
            local _, rows = entry.tilemap:getSize()
            local firstCol = math.floor((x1 - rect.x) / TILE_SIZE)
            local lastCol = math.floor((x2 - rect.x) / TILE_SIZE)
            local startRow = math.floor((y - rect.y) / TILE_SIZE)
            for col = firstCol, lastCol do
                local row = startRow
                while row < rows do
                    local index = entry.tilemap:getTileAtPosition(col + 1, row + 1)
                    if not index or index == 0 or empty[index] then break end
                    cells[#cells + 1] = { col = col, row = row }
                    row += 1
                end
            end
        end
    end
    return cells
end

-- Knocks the given cells out of a level: their tiles vanish and stop being solid. The hole is
-- remembered, so it is still there when the level reloads. Returns a picture of each removed
-- tile with its world position { image, x, y }, for debris effects.
function GameScene:removeTiles(level_name, cells)
    local rect = ldtk.get_rect(level_name)
    local removed = self.removedTiles[level_name] or {}
    self.removedTiles[level_name] = removed

    local newCells = {}
    for _, c in ipairs(cells) do
        local key = c.col .. "," .. c.row
        if not removed[key] then newCells[key] = c end
        removed[key] = true
    end

    local pieces = {}
    local sprites = self.loadedLevels[level_name]
    for _, entry in ipairs(self.tileLayers[level_name] or {}) do
        -- snapshot each tile before it's cleared
        for _, c in pairs(newCells) do
            local index = entry.tilemap:getTileAtPosition(c.col + 1, c.row + 1)
            if index and index > 0 then
                local image = gfx.image.new(TILE_SIZE, TILE_SIZE)
                gfx.pushContext(image)
                entry.tilemap:draw(-c.col * TILE_SIZE, -c.row * TILE_SIZE)
                gfx.popContext()
                pieces[#pieces + 1] = {
                    image = image,
                    x = rect.x + c.col * TILE_SIZE,
                    y = rect.y + c.row * TILE_SIZE,
                }
            end
        end

        clearTiles(entry.tilemap, newCells)
        entry.sprite:setTilemap(entry.tilemap)
        entry.sprite:markDirty()

        -- rebuild this layer's collision without the removed tiles
        for _, wall in ipairs(entry.walls) do wall:remove() end
        entry.walls = addLayerWalls(entry)
        if sprites then
            for _, wall in ipairs(entry.walls) do sprites[#sprites + 1] = wall end
        end
    end
    return pieces
end

local function snapshotSprites()
    local set = {}
    for _, s in ipairs(gfx.sprite.getAllSprites()) do set[s] = true end
    return set
end

local function spritesCreatedSince(before)
    local list = {}
    for _, s in ipairs(gfx.sprite.getAllSprites()) do
        if not before[s] then list[#list + 1] = s end
    end
    return list
end

-- Spawns a level's tiles, walls and entities, remembering every sprite it created.
function GameScene:loadLevel(level_name)
    if self.loadedLevels[level_name] then return end
    local rect = ldtk.get_rect(level_name)
    if not rect then return end

    local before = {}
    for _, s in ipairs(gfx.sprite.getAllSprites()) do
        before[s] = true
    end

    self:addTileLayers(level_name, rect.x, rect.y)
    Slopes.addLevel(level_name)
    self:spawnEntities(level_name, rect, false)   -- non-enemies
    Events.spawnNpcsForLevel(level_name)          -- characters left here by events
    SnowSeal.onLevelLoaded(level_name)            -- snow left here by the avalanche

    local sprites = {}
    local isRunning = self.runningLevels[level_name]
    for _, s in ipairs(gfx.sprite.getAllSprites()) do
        if not before[s] then
            sprites[#sprites + 1] = s
            s:setUpdatesEnabled(isRunning)
        end
    end
    self.loadedLevels[level_name] = sprites
    self:spawnEnemies(level_name)

end

-- Puts a level's push blocks back at their spawn points, so a room's puzzle is
-- fresh every time the player comes back to it. Called when the player leaves it;
-- unloaded levels respawn their blocks anyway.
function GameScene:resetPushBlocks(level_name)
    for _, s in ipairs(self.loadedLevels[level_name] or {}) do
        if s:isa(PushBlock) then
            s:resetPosition()
        end
    end
end

function GameScene:unloadLevel(level_name)
    local sprites = self.loadedLevels[level_name]
    if not sprites then return end
    for _, s in ipairs(sprites) do
        s:remove()
    end
    self.loadedLevels[level_name] = nil
    self.tileLayers[level_name] = nil
    Slopes.removeLevel(level_name)
    self:removeEnemies(level_name)
end

-- Makes level_name current, keeps it and its neighbours loaded and unloads the rest.
-- The current level and its east/west neighbours (visible while the camera scrolls) run
-- their update(); north/south neighbours stay frozen until the player transitions into them.
function GameScene:setActiveLevel(level_name, loadNow)
      local previous = self.level_name
    if previous and previous ~= level_name then
        self:removeEnemies(previous)
        self:resetPushBlocks(previous)
    end
    self.level_name = level_name
    Enemy.activeLevel = level_name
    self.levelRect = ldtk.get_rect(level_name)
    self.visitedLevels[level_name] = true -- revealed on the map screen

    local wanted = { [level_name] = true }
    for _, dir in ipairs(NEIGHBOUR_DIRECTIONS) do
        for _, name in ipairs(ldtk.get_neighbours(level_name, dir) or {}) do
            wanted[name] = true
        end
    end
    self.wantedLevels = wanted

    local running = { [level_name] = true }
    for _, dir in ipairs({ "east", "west" }) do
        for _, name in ipairs(ldtk.get_neighbours(level_name, dir) or {}) do
            running[name] = true
        end
    end
    self.runningLevels = running

    for name in pairs(self.loadedLevels) do
        if not wanted[name] then
            self:unloadLevel(name)
        end
    end

    self:loadLevel(level_name)
    self.pendingLoads = {}
    for name in pairs(wanted) do
        if not self.loadedLevels[name] then
            if loadNow then
                self:loadLevel(name)
            else
                self.pendingLoads[#self.pendingLoads + 1] = name
            end
        end
    end

     for name, sprites in pairs(self.loadedLevels) do
        local isRunning = running[name] == true
        for _, s in ipairs(sprites) do s:setUpdatesEnabled(isRunning) end
        for _, s in ipairs(self.enemySprites[name] or {}) do
            s:setUpdatesEnabled(isRunning)
        end
    end
end

-- Saving also refills the player's hearts. Saving again at the current checkpoint is allowed.
function GameScene:setCheckpoint(cp)
    self.player:heal(self.player.health.max)
    local old = self.checkpoint
    if old and old.sprite == cp then
        cp:playSaveEffect() -- already the respawn point, so just show that it saved
        return
    end
    if old and old.sprite then
        old.sprite:deactivate() -- harmless if its level has since unloaded
    end
    cp:activate()
    self.checkpoint = {
        level = self.level_name,
        x = cp.levelRespawnX,
        y = cp.levelRespawnY,
        sprite = cp,
    }
end

-- Makes a spot the respawn point without a Checkpoint there, for events that cut off the way
-- back to the last one. The next checkpoint touched replaces it as usual.
function GameScene:setRespawnPoint(level_name, x, y)
    local old = self.checkpoint
    if old and old.sprite then old.sprite:deactivate() end
    self.checkpoint = { level = level_name, x = x, y = y }
end

-- Called by a Checkpoint as it spawns: true if it's the saved one (its level was unloaded
-- and reloaded since), so it shows as saved again and the scene tracks the new sprite.
function GameScene:claimCheckpoint(cp, level_name)
    local saved = self.checkpoint
    if saved and saved.level == level_name
        and saved.x == cp.levelRespawnX and saved.y == cp.levelRespawnY then
        saved.sprite = cp
        return true
    end
    return false
end

-- Where the player respawns: the last checkpoint saved (in whatever level it's in), or
-- the PlayerStart of the starting level if none has been saved yet.
function GameScene:getRespawnLevel()
    local cp = self.checkpoint
    return cp and cp.level or START_LEVEL
end

function GameScene:getRespawnPoint()
    local cp = self.checkpoint
    if cp then
        return cp.x, cp.y
    end

    local start = self.levelStarts[START_LEVEL]
    if start then
        return start.x, start.y
    end
    local rect = ldtk.get_rect(START_LEVEL)
    return rect.x + 2 * TILE_SIZE, rect.y + 10 * TILE_SIZE
end

-- Fade out, put the player back at the respawn point, reset any living boss, fade in.
-- Dying in an avalanche is a retry instead: same room, only its enemies come back, and the
-- snow starts over.
function GameScene:respawnPlayer()
    self.camera:startRespawnFade(function()
        local retry = Avalanche.retry
        self.player:revive()
        self:resetPlayer(retry)
        -- killed enemies come back only when the player dies (bosses excluded)
        self:reviveEnemies(retry and retry.level)
        self:resetBosses(self.level_name)
        if retry then Avalanche.restart() end
    end)
end

-- Respawns every boss in the level that is still alive, so it starts over at
-- its spawn point with full health. Defeated bosses stay gone.
function GameScene:resetBosses(level_name)
    local sprites = self.enemySprites[level_name]
    if not sprites then return end

    local kept, toReset = {}, {}
    for _, s in ipairs(sprites) do
        if s:isa(Boss) and not s.health:isDead() then
            toReset[s.entityIid] = true
            s:remove()
        else
            kept[#kept + 1] = s
        end
    end
    if next(toReset) == nil then return end

    local rect = ldtk.get_rect(level_name)
    local isRunning = self.runningLevels[level_name] == true
    for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
        local spawn = entitySpawners[entity.name]
        if toReset[entity.iid] and spawn then
            local before = snapshotSprites()
            spawn(rect.x + entity.position.x, rect.y + entity.position.y, entity, rect)
            for _, s in ipairs(spritesCreatedSince(before)) do
                s:setUpdatesEnabled(isRunning)
                s.levelName = level_name
                kept[#kept + 1] = s
            end
        end
    end
    self.enemySprites[level_name] = kept
end

-- Fades out, moves the player to the door `target` points at (an LDtk entity
-- reference: { entityIid, levelIid, ... }), closes both doors, then fades back in.
-- The player stays frozen until the fade-in has finished.
function GameScene:travelThroughDoor(fromDoor, target)
    local level_name = ldtk.get_level_name(target.levelIid)
    assert(level_name, "door target is in an unknown level")
    local player = self.player

    self.camera:startRespawnFade(function()
        self:setActiveLevel(level_name, true)
        self:ensureEnemies(level_name)

        local x, y = self:getDoorArrivalPoint(level_name, target.entityIid)
        self.doorArrival = { level = level_name, x = x, y = y }

        -- both doors are shown closed when the screen fades back in.
        -- Coming out of a locked door unlocks it, so it works from this side too.
        fromDoor:close()
        for _, s in ipairs(self.loadedLevels[level_name] or {}) do
            if s.iid == target.entityIid then
                if s.unlock then s:unlock() end
                if s.close then s:close() end
            end
        end

        player.xVelocity = 0
        player.yVelocity = 0
        player:moveTo(x, y)
    end, function()
        player:endDoorEntry()
    end)
end

-- Where the player stands when coming out of a door: centred on it, feet on its bottom edge
function GameScene:getDoorArrivalPoint(level_name, entityIid)
    local rect = ldtk.get_rect(level_name)
    for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
        if entity.iid == entityIid then
            local x = rect.x + entity.position.x + entity.size.width / 2
            local bottom = rect.y + entity.position.y + entity.size.height
            return x, bottom - PLAYER_FEET_OFFSET
        end
    end
    error("door target entity " .. tostring(entityIid) .. " not found in " .. level_name)
end

-- `retry` (optional): { level, x, y } to use instead of the checkpoint
function GameScene:resetPlayer(retry)
    local x, y
    if retry then
        self:setActiveLevel(retry.level, true)
        x, y = retry.x, retry.y
    else
        Avalanche.reset() -- clears any snow left over
        self:setActiveLevel(self:getRespawnLevel(), true)  -- may be a different room than the one the player died in
        x, y = self:getRespawnPoint()           -- after the level loads: its PlayerStart is read on load
    end
    TriggeredPlatform.resetAll()
    TimedPlatform.resetAll() -- also restores Crumbling and Bounce platforms
    RetractingSpike.resetAll()
    PushBlock.resetAll()
    self.player:moveTo(x, y)
end


-- enemies == true spawns only enemy entities, false spawns everything else.
-- Killed enemies stay dead: only their uncollected drop (if any) is spawned instead.
function GameScene:spawnEntities(level_name, rect, enemies)
    self.spawningLevel = level_name -- lets Checkpoints know which level they belong to
    for _, entity in ipairs(ldtk.get_entities(level_name) or {}) do
        if (ENEMY_ENTITIES[entity.name] == true) == enemies then
            local x = rect.x + entity.position.x
            local y = rect.y + entity.position.y
            if enemies and SnowSeal.isBuried(level_name, x, y) then
                -- under packed snow: stays away until the snow is cleared
            elseif entity.fields.killed then
                local drop = entity.fields.drop
                if drop and not drop.pickedUp then
                    Drops.spawn(drop, drop.x, drop.y)
                end
            elseif entity.name == "PlayerStart" then
                self.levelStarts[level_name] = { x = x, y = y }
            else
                local spawn = entitySpawners[entity.name]
                if spawn then spawn(x, y, entity, rect) end
            end
        end
    end
end

function GameScene:spawnEnemies(level_name)
    local rect = ldtk.get_rect(level_name)
    if not rect then return end
    local before = snapshotSprites()
    self:spawnEntities(level_name, rect, true)
    local sprites = spritesCreatedSince(before)
    local isRunning = self.runningLevels[level_name] == true
    for _, s in ipairs(sprites) do
        s:setUpdatesEnabled(isRunning)
        s.levelName = level_name -- hidden enemies reveal by room (see Enemy:enterHiding)
    end
    self.enemySprites[level_name] = sprites
end

function GameScene:removeEnemies(level_name)
    local sprites = self.enemySprites[level_name]
    if not sprites then return end
    for _, s in ipairs(sprites) do s:remove() end
    self.enemySprites[level_name] = nil
end

-- Adds an enemy's death drop to whichever sprite list holds the enemy, so it's removed
-- (and later respawned from entity.fields.drop) along with the rest of that level.
function GameScene:trackDroppedItem(enemy, item)
    for _, lists in ipairs({ self.enemySprites, self.loadedLevels }) do
        for _, sprites in pairs(lists) do
            for _, s in ipairs(sprites) do
                if s == enemy then
                    sprites[#sprites + 1] = item
                    return
                end
            end
        end
    end
end

-- Brings killed enemies back. Pass a level name to revive just that level, or nil for every
-- level the player has visited or has loaded (the only places an enemy can have died).
-- Called from respawnPlayer: changing rooms never revives anything. Defeated bosses
-- (BOSS_ENTITIES) stay dead; a living boss in a loaded level is simply respawned fresh.
-- Loaded levels respawn their enemies right away; the rest respawn them on load. An
-- uncollected drop disappears and is dropped again on the next kill; a collected one never is.
function GameScene:reviveEnemies(level_name)
    local levels = {}
    if level_name then
        levels[level_name] = true
    else
        for name in pairs(self.visitedLevels) do levels[name] = true end
        for name in pairs(self.loadedLevels) do levels[name] = true end
    end

    for name in pairs(levels) do
        for _, entity in ipairs(ldtk.get_entities(name) or {}) do
            if not BOSS_ENTITIES[entity.name] then
                entity.fields.killed = nil
            end
        end
        if self.loadedLevels[name] then
            self:removeEnemies(name) -- also removes drops lying in the level
            self:spawnEnemies(name)
        end
    end
end

-- Spawns enemies only if the level doesn't currently have any
function GameScene:ensureEnemies(level_name)
    if not self.enemySprites[level_name] then
        self:spawnEnemies(level_name)
    end
end


return GameScene
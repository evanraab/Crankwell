--- Random item drops (enemy deaths, and anything else that wants loot).
---
--- To add a new droppable item:
---   1. Register it in Drops.ITEMS below (name -> how to spawn it).
---   2. Add it to a table in Drops.TABLES with a chance.
---
--- An enemy class picks its table with `ClassName.DROP_TABLE = "name"` ("none" = no random drops).
--- A single enemy can override that in LDtk with a String field `dropTable`
--- ("none" turns drops off for that one enemy).
Drops = {}

-- Item name -> spawner. Spawners look up the class when called, so import order doesn't matter.
-- `entity` is { fields = drop }: the drop record, which also tracks pickedUp and position.
Drops.ITEMS = {
    Heart = function(x, y, entity) return Heart(x, y, entity) end,
    HeartPiece = function(x, y, entity) return HeartPiece(x, y, entity) end,
    Key = function(x, y, entity) return Key(x, y, entity) end,
    Haypile = function(x, y, entity) return Haypile(x, y, entity) end,
    Haypile50 = function(x, y, entity) return Haypile50(x, y, entity) end,
}

-- Each entry: item = a name in Drops.ITEMS, chance = 0..1, fields = optional extra
-- fields for the item (e.g. { keyId = "DoorKey" }). One roll per table, so at most one
-- item drops; keep each table's chances adding up to 1 or less.
Drops.TABLES = {
    common = {
        { item = "Haypile", chance = 0.25 },
    },
    rare = {
        { item = "Heart", chance = 0.5 },
    },
}

--- Picks at most one entry from the named table. Returns the entry or nil.
function Drops.roll(tableName)
    local entries = tableName and Drops.TABLES[tableName]
    if not entries then return nil end

    local r = math.random()
    local cumulative = 0
    for _, entry in ipairs(entries) do
        cumulative += entry.chance
        if r < cumulative then
            return entry
        end
    end
    return nil
end

--- Makes the drop record for an item. It's saved on the enemy's entity fields so an
--- uncollected drop comes back when the level reloads.
function Drops.newRecord(itemName, extraFields)
    local record = { item = itemName, pickedUp = false }
    for k, v in pairs(extraFields or {}) do
        record[k] = v
    end
    return record
end

--- Spawns the item a drop record describes at (x, y). Returns the sprite.
function Drops.spawn(record, x, y)
    local itemName = record.item or "Key" -- records saved before this module only held keys
    local spawner = Drops.ITEMS[itemName]
    assert(spawner, "Drops: unknown item '" .. tostring(itemName) .. "', add it to Drops.ITEMS")
    return spawner(x, y, { fields = record })
end

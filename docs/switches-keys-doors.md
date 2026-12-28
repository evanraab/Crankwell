# Switches, keys and doors

How the switch, key and door systems work, which LDtk fields they use, and how dialogue
and NPCs hook into them. Paths are under `source/`.

## Overview

| Thing | Script | What it does | Persists via |
|---|---|---|---|
| `Switch` | `scripts/environment/doors/switch.lua` | Jump on it to activate it | `fields.activated` |
| `SlamSwitch` | `scripts/environment/doors/slamSwitch.lua` | Switch that only activates from a power slam | `fields.activated` (inherited) |
| `SwitchDoor` | `scripts/environment/doors/switchDoor.lua` | Opens when its `switchId` fires | `fields.unlocked` |
| `FireTrap` | `scripts/hazzards/fireTrap.lua` | Toggles on/off when any of its `switchId`s fire | `fields.switchState` |
| `Key` | `scripts/inventory/key.lua` | Pickup that adds `key_<keyId>` to the inventory | `fields.pickedUp` |
| `KeyDoor` | `scripts/environment/doors/keyDoor.lua` | Opens by touch if the player has the matching key (consumed) | `fields.unlocked` |
| `Chest` | `scripts/chests/chest.lua` | Can hold a key (`item = Key`, `keyId`) | `fields.opened` |
| `WarpDoor` | `scripts/environment/doors/warpDoor.lua` | Press Up to warp to another WarpDoor | `fields.unlocked` |
| `Door` | `scripts/environment/doors/door.lua` | Base class for the doors above | `fields.unlocked` |

"Persists via" means the LDtk entity's `fields` table, which lives for the whole session.
That is why a door stays open and a key stays picked up after its room unloads and reloads.
It is not saved to disk.

## Switch IDs

A `switchId` ties switches to the things they control. It is an LDtk enum, `Switches`
(currently `DoorSwitch`, `FireSwitch`, `FireA`, `FireB`, `DoorA`, `DoorB`; add more in
LDtk's enum editor). The Lua code only ever compares the string, so a value must match
exactly, including case.

- `Switch`, `SlamSwitch`, `SwitchDoor`: field `switchId` (one value).
- `FireTrap`: field `switchId` is an array, so one trap can listen to several switches.

### How activation works

1. The player lands on a `Switch` (`playerCollision.lua`, only on the landing frame).
2. `Switch:onJumpedOn` calls `activate()`. A `SlamSwitch` overrides `onJumpedOn` and only
   activates if `player.slam:isPowerSlamming()`; a normal landing just plays a press
   animation. Both return `false`, so there is no bounce for the slam switch (a plain
   `Switch` returns `true` and bounces the player).
3. `activate()` marks `fields.activated = true`, calls `Switch.fire(switchId)`, and removes
   the switch sprite. It stays gone after a reload because `Switch:init` returns early when
   `fields.activated` is set.
4. `Switch.fire(switchId)` loops over **every loaded sprite** and, for any with a
   `listensTo(switchId)` that returns true, calls `onSwitchActivated()`.

Anything can listen: implement both `listensTo(switchId)` and `onSwitchActivated()` on a
sprite. Existing listeners:

- `SwitchDoor`: `onSwitchActivated` opens it (sets `fields.unlocked`, removes the sprite).
- `FireTrap`: `onSwitchActivated` flips it on/off, stops its automatic cycle timer, and
  stores `fields.switchState`.

### Room-scoped firing

The game keeps the current room **and its neighbours** loaded, so `Switch.fire` can reach
doors in neighbouring rooms that share an id.

`Switch.fireInCurrentRoom(switchId)` only notifies sprites that belong to the room the
player is in (it uses `scene.loadedLevels[scene.level_name]`). This allows one shared id,
for example `EventSwitch`, to be used by a door in every room.

Use `fire` when a switch should be able to affect nearby rooms. Use `fireInCurrentRoom`
when the id is reused across rooms.

## Keys and key doors

Keys use the LDtk enum `Keys` (currently `DoorKey`, `BossKey`).

| Entity | Field | Meaning |
|---|---|---|
| `Key` | `keyId` | Which key this pickup is |
| `KeyDoor` | `Keys` | Which key opens this door |
| `Chest` | `keyId` | Which key it gives (with `item = Key`) |

Flow:

1. Picking up a `Key` runs `player.inventory:add("key_" .. keyId)`. The `key_` prefix is
   added in code. Never type it into LDtk.
2. Touching a `KeyDoor` calls `tryUnlock(player)`, which does
   `player.inventory:consume("key_" .. Keys)`. If the player had it, the key is used up and
   the door opens (`fields.unlocked = true`, sprite removed).
3. A key only opens doors with the **same** enum value. `DoorKey` does not open a `BossKey`
   door.

Notes:

- `Key` loads its icon from `images/items/Keys/<keyId>.png`. Only `DoorKey.png` exists, so
  a new key id needs a matching PNG or the pickup fails to load.
- Keys are consumed on use, so a player can't open a second door of the same id without a
  second key.
- Chests can give a key: set `item = Key` and `keyId` on the chest. It is collected
  immediately as if touched.

### Adding a new key

1. Add the value to the `Keys` enum in LDtk (e.g. `BunnyKey`).
2. Add `images/items/Keys/BunnyKey.png` (copy `DoorKey.png` to start).
3. Set `keyId = BunnyKey` on the `Key` (or `Chest`) and `Keys = BunnyKey` on the `KeyDoor`.
4. The inventory id is automatically `key_BunnyKey`.

## Warp doors

`WarpDoor` is a different kind of door: it moves the player to another door.

- `target`: LDtk entity reference to another `WarpDoor`.
- `unlocked` (bool): if unticked it shows the locked sprite and can't be entered. It
  unlocks for good once the player comes **out** of it, i.e. after going through the door
  whose `target` points at it.
- Stand in front and press Up. The door plays its opening animation, the screen fades, and
  `GameScene:travelThroughDoor` places the player at the target door
  (`getDoorArrivalPoint`). Both doors are closed again once the screen is black.
- Warp doors are not controlled by switches or keys. `unlocked` is the only gate.

## Dialogue and NPC hooks

These are in `scripts/dialogue/` and `scripts/npcs/npc.lua`.

### Opening doors from a dialogue choice

A dialogue page with `choices` can open doors, see `dialogueBox.lua`:

```lua
{ label = "Deal", next = "badBunnyYes", switchId = "EventSwitch" }
```

- `switchId` calls `Switch.fireInCurrentRoom`, so it only opens `SwitchDoor`s (and toggles
  `FireTrap`s) in the room the player is in. Put the same value on the door in LDtk.
- `event = "someEvent"` starts an `EventScripts` entry instead. It runs once the box closes
  and, like all events, only fires once. See `scripts/events/`.

Setup for a door a dialogue opens: add `EventSwitch` to the `Switches` enum, then set the
`SwitchDoor`'s `switchId` to `EventSwitch`.

### Changing what an NPC says

- A choice with `npcDialogue = "<id>"` sets the NPC's next dialogue.
- A dialogue entry with `npcDialogue = "<id>"` does the same when it finishes.
- `npc:setDialogue(id)` does it from code (events use this). It is stored on the NPC's
  record, so it survives room reloads.

### Dialogue that depends on the key

An NPC type can have `dialogueWhenHas = { item, dialogueId, from }` (in `NpcTypes`): while
its current dialogue is `from`, a player holding inventory item `item` hears `dialogueId`
instead. Bad Bunny uses it with `item = "key_DoorKey"`. This is the one place the full
inventory string appears, because it is code, not LDtk. If you add a new key id, change it to
`key_<YourId>`.

### Bad Bunny's sequence (example)

1. First talk: `badBunnyIntro`, ending in a Deal / No thanks question.
2. No thanks: he says `badBunnyNo`, and next time starts at `badBunnyOffer`, which asks
   again.
3. Deal: opens the door (`switchId = "EventSwitch"`), plays `badBunnyYes`, and from then on
   says `badBunnyAfterDeal`.
4. Talking to him while holding the key plays `badBunnyKeyReturn`, then he switches to
   `badBunnyAfterKey`.

## Quick reference

| I want to... | Do this |
|---|---|
| A switch that opens a door | `Switch` + `SwitchDoor` with the same `switchId` |
| Only a ground pound should work | `SlamSwitch` instead of `Switch` |
| One switch toggling several fire traps | Put the switch's id in each `FireTrap`'s `switchId` array |
| A door that needs a key | `Key` (`keyId`) + `KeyDoor` (`Keys`), same enum value |
| A key inside a chest | `Chest` with `item = Key` and `keyId` |
| Reuse one switch id in many rooms | Fire it with `fireInCurrentRoom` (dialogue choices already do) |
| A door a dialogue choice opens | `switchId` on the choice + `SwitchDoor` with the same id |
| A door between rooms | `WarpDoor` with a `target` |

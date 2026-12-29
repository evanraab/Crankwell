-- Testing toggles. Flip to false to play the real progression where the ability
-- must be picked up first. Slam can also be toggled live from the system menu.
DEBUG_START_WITH_SLAM = true
-- Hits don't cost hearts. Also a checkmark in the system menu ("no damage") to flip it live.
DEBUG_NO_DAMAGE = false
-- Start with the roll ball upgrade (crank on the ground to roll). Also a system-menu checkmark.
DEBUG_START_WITH_ROLL = false
-- Let a DebugStart entity in World.ldtk set the start point on the device too (the
-- Simulator always uses it). Set to false before a release build. The device loads
-- source/Levels/LDtk_lua_levels/world.lua, which the Simulator does NOT update: after any
-- LDtk change, run the Simulator, then copy PlaydateSDK/Disk/Data/com.dullsoft.flutterjump/
-- LDtk_lua_levels/world.lua over it before building for the device.
DEBUG_START_ON_DEVICE = true

import "CoreLibs/graphics"
import "CoreLibs/object"
import "CoreLibs/timer"
import "CoreLibs/sprites"
import "CoreLibs/animation"

import "scripts/libraries/LDtk"
import "scripts/libraries/AnimatedSprite"
import "scripts/effects/deathParticles" -- before enemies: they reference its styles at load time
import "scripts/effects/dustParticles"
import "scripts/effects/snow"
import "scripts/ui/outlinedText" -- before floatingText and checkpoint
import "scripts/effects/floatingText"
import "scripts/environment/slopes"
import "scripts/player/playerCollision"
import "scripts/player/playerHealth"
import "scripts/player/player"
import "scripts/player/playerFlutter"
import "scripts/player/playerSlam"
import "scripts/player/playerRoll"
import "scripts/player/playerMovement"
import "scripts/player/playerApexGlide"

import "scripts/spike"
import "scripts/spikeBall"
import "scripts/spikeBall_FixedDistance"
import "scripts/hazzards/bullet"
import "scripts/hazzards/arcBullet"
import "scripts/hazzards/projectileShooter"
import "scripts/hazzards/fireTrap"
import "scripts/hazzards/retractingSpike"

import "scripts/enemies/enemy"
import "scripts/enemies/patrolEnemy"
import "scripts/enemies/projectileEnemy"
import "scripts/enemies/armoredEnemy"
import "scripts/enemies/flyingEnemy"
import "scripts/enemies/ambushTrigger"

import "scripts/environment/breakableBlock"
import "scripts/environment/movingPlatform"
import "scripts/environment/triggeredPlatform"
import "scripts/environment/timedPlatform"
import "scripts/environment/crumblingPlatform"
import "scripts/environment/bouncePlatform"
import "scripts/environment/springObject"
import "scripts/environment/flutterOrb"
import "scripts/environment/pushBlock"
import "scripts/environment/ladders/ladder"
import "scripts/environment/jumpThroughPlatform"
import "scripts/environment/doors/door"
import "scripts/environment/doors/keyDoor"
import "scripts/environment/doors/switchDoor"
import "scripts/environment/doors/warpDoor"
import "scripts/environment/doors/switch"
import "scripts/environment/doors/slamSwitch"
import "scripts/environment/rollGate"
import "scripts/environment/tunnel"

import "scripts/inventory/inventory"
import "scripts/inventory/collectible"
import "scripts/player/ability"
import "scripts/inventory/key"
import "scripts/items/heart" -- after collectible: it extends Collectible
import "scripts/items/heartPiece" -- after collectible: it extends Collectible
import "scripts/items/haypile" -- after collectible: it extends Collectible
import "scripts/items/drops"
import "scripts/ui/promptBubble" -- before chest and sign: they use its "A" bubble image
import "scripts/chests/chest"
import "scripts/signs/sign"

import "scripts/stateMachine/stateMachine"

import "scripts/boss/boss"
import "scripts/boss/bigHelmet"
import "scripts/boss/bossHealth"

import "scripts/checkPoints/checkPoint"

import "scripts/dialogue/dialogues"
import "scripts/dialogue/dialogueBox"
import "scripts/dialogue/dialogueTrigger"
import "scripts/events/events"
import "scripts/events/eventTrigger"
import "scripts/events/avalanche"
import "scripts/events/snowSeal"
import "scripts/events/eventScripts"
import "scripts/npcs/npc" -- after promptBubble: uses its "A" bubble image
import "scripts/ui/mapScreen"
import "scripts/ui/healthHud"
import "scripts/ui/pauseScreen"

local GameScene = import "scripts/GameScene"
GameScene:init()

local gfx <const> = playdate.graphics

local DEBUG = false

playdate.clearConsole()
math.randomseed(playdate.getSecondsSinceEpoch()) -- otherwise random drops repeat the same pattern every boot

-- player animation stuff
local idleFrames = {
   gfx.image.new("images/Fox/Idle/Player_Idle_1"),
   gfx.image.new("images/Fox/Idle/Player_Idle_2"),
   gfx.image.new("images/Fox/Idle/Player_Idle_3")
}

local runFrames = {
   gfx.image.new("images/Fox/Run/Run1"),
   gfx.image.new("images/Fox/Run/Run2"),
   gfx.image.new("images/Fox/Run/Run3"),
   gfx.image.new("images/Fox/Run/Run4")
}

local jumpFrames = {
   gfx.image.new("images/Fox/Jump/Fox_Jump_1"),
   gfx.image.new("images/Fox/Jump/Fox_Jump_2")
}

local flutterFrames = {
    gfx.image.new("images/Fox/Flutter/Fox_Flutter_1"),
    gfx.image.new("images/Fox/Flutter/Fox_Flutter_2"),
    gfx.image.new("images/Fox/Flutter/Fox_Flutter_3")
}


-- create player
local playerImage = gfx.image.new("images/Fox/Idle/Player_Idle_1")
if not playerImage then
   -- Visible fallback so the player never disappears when an asset fails to load.
   
   playerImage = gfx.image.new(32, 32, gfx.kColorBlack)
end

local player = GameScene.player

-- Freezes the whole game for a few frames to sell a heavy hit. The last drawn frame stays on screen.
HitStop = { frames = 0 }

function HitStop.start(frames)
   HitStop.frames = math.max(HitStop.frames, frames)
end

-- Menu button: the left half of the pause screen shows Player Status (hearts, Haypile)
function playdate.gameWillPause()
   PauseScreen.show(player)
end

-- MAIN LOOP
function playdate.update()
   if HitStop.frames > 0 then
      HitStop.frames -= 1
      return
   end

   -- dialogue pauses the whole game: the last frame stays on screen under the box
   if DialogueBox.isOpen() then
      DialogueBox.update()
      DialogueBox.draw()
      return
   end

   -- B opens the map, which also pauses the game until B closes it (not during an event)
   if MapScreen.isOpen() then
      MapScreen.update()
      MapScreen.draw()
      return
   elseif playdate.buttonJustPressed(playdate.kButtonB) and not Events.isRunning() then
      MapScreen.open(GameScene) -- not updated this frame, so the same B press can't close it
      MapScreen.draw()
      return
   end

   -- the camera must set the draw offset before sprites are drawn
   GameScene.camera:checkLevelExit(player)
   GameScene.camera:update()
   MapScreen.reveal(GameScene.level_name, GameScene.camera.x, GameScene.camera.y, 400, 240)
   gfx.sprite.update()
   GameScene:update()
   Events.update() -- runs the current scripted event, if any, one frame
   Avalanche.update() -- the snow pile after the avalanche event has set it off

   playdate.timer.updateTimers()

   -- world-space debug overlay: draw while the camera's draw offset is still active
   PatrolEnemy.DEBUG = DEBUG
   if DEBUG then
      gfx.setColor(gfx.kColorXOR)
      gfx.drawRect(player.x - 10, player.y - 12, 20, 28) -- matches setCollideRect(6,4,20,28) offset from player.x/y
      PatrolEnemy.drawDebug()
   end

   Snow.update(Snow.isSnowy(GameScene.level_name) or Avalanche.wantsSnow()) -- reads the camera's draw offset for parallax

   gfx.pushContext()
   gfx.setDrawOffset(0, 0)

   Snow.draw() -- under the HUD
   HealthHud.draw(player.health)

   --[[
   gfx.drawRect(10, 10, 100, 8)
   gfx.fillRect(
      10,
      10,
      100 * (GameScene.player.flutter.flutterFuel / FLUTTER_FUEL_MAX),
      8
   )
   if GameScene.player.flutter.fluttering then
      gfx.drawText("FLUTTER", 10, 25)
   end
   ]]

   if DEBUG then
      local player = GameScene.player
      --gfx.drawText("grounded: " .. tostring(player.grounded), 5, 55)
      --gfx.drawText("fuel: " .. tostring(player.flutterFuel), 5, 70)
      --gfx.drawText("crank: " .. tostring(playdate.getCrankChange and playdate.getCrankChange() or "?"), 5, 85)
      gfx.drawText("state: " .. tostring(player.currentState), 5, 60)
   end

   gfx.popContext()
end



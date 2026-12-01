--- @class Ability: Collectible
--- @overload fun(...): Ability
Ability = {}
class('Ability').extends(Collectible)

function Ability:init(x, y, entity)
  self.abilityName = entity.fields.ability
  Ability.super.init(self, x, y, entity, "images/PowerUps/" .. self.abilityName)
end

function Ability:onPickUp(player)
    if self.abilityName == "DoubleJump" then
        player.doubleJumpAbility = true
    elseif self.abilityName == "Slam" then
        player:unlockSlam()
    end
end


--- @class Ability: Collectible
--- @overload fun(...): Ability
Ability = {}
class('Ability').extends(Collectible)

function Ability:init(x, y, entity)
  self.abilityName = entity.fields.ability
  Ability.super.init(self, x, y, entity, "images/PowerUps/" .. self.abilityName)
end

function Ability:onPickUp(player)
    player:grantAbility(self.abilityName)
end


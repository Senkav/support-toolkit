-- Support Helper v68: support modules and support-only status island.
local RELEASE_VERSION=68
-- SECTION: SUPPORT
local function load_support()
-- Umbrella Lua API v2.0 + GLOBALS_API.md.
-- Stops only the local hero, before an attack/cast is committed.
-- Includes already incoming damage when deciding whether to cancel our next
-- hit. Launched projectiles and already applied DoTs cannot themselves be undone.
local script = {}
local update_modules={}
local function register_update(name,handler)
    update_modules[#update_modules+1]={name=name,handler=handler}
end
local group = Menu.Create("Scripts", "Scripts", "Support Kill Guard"):Create("Settings"):Create("Main")
group:Label("Support Kill Guard - VERSION "..RELEASE_VERSION.."")
-- Calculation details are part of the protection policy, not separate modes.
local calculation_policy={Get=function() return true end}
local ui = {
    enabled = group:Switch("Enabled (support mode)", false),
    carry = group:Combo("Carry", { "Auto: highest allied net worth" }, 0),
    nearby = group:Switch("Only when carry is nearby", true),
    radius = group:Slider("Carry distance to enemy", 200, 2500, 1200),
    margin = group:Slider("Extra protection (%)", 0, 20, 0),
    notices = group:Switch("Log cancellations", false),
    core_window = group:Switch("Allow kill when carry cannot finish", true),
    lane = group:Switch("Leave reachable lane last hits to carry", true),
}
ui.attacks=ui.enabled; ui.spells=ui.enabled
ui.status=calculation_policy; ui.frostbite=calculation_policy; ui.incoming=calculation_policy
-- Native builds may require an explicit default key even though the docs call
-- it optional. Failure of this optional widget must not abort script loading.
local bind_ok, bind_result = pcall(function()
    return group:Bind("Hold to allow the kill", Enum.ButtonCode.KEY_NONE)
end)
if bind_ok then
    ui.bypass = bind_result
else
    Log.Write("[Support Kill Guard v"..RELEASE_VERSION.."] Optional bypass unavailable: " .. tostring(bind_result))
end
ui.enabled:ToolTip("Protect kills with attacks and abilities together. Incoming damage and CM Frostbite duration are included automatically. Enable manually when playing support.")
ui.margin:ToolTip("0 = cancel predicted lethal damage only. Higher values also protect enemies just above lethal health.")
ui.core_window:ToolTip("Allow a lethal hit when the selected carry cannot land a finishing attack soon. Hold the bypass key for manual override.")
ui.lane:ToolTip("Leave a lane creep to the selected carry only if they can reach and last-hit it. Covers attacks and simple direct/area damage.")

local ID = "support_kill_guard"
local state = { choices = {}, roster = "", refresh = -math.huge, next_check = -math.huge,
    stopped_until = -math.huge, warning = false, message = "Waiting for game update", pending = nil,
    order_count = 0, order_info = "No orders received", spell_info = "No CM spell check yet",
    last_reason = "No cancellation yet",
    hooks = {}, hooks_active = true }

local function optional(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return value end
end

local function same(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local ai, bi = optional(Entity.GetIndex, a), optional(Entity.GetIndex, b)
    return type(ai) == "number" and ai > 0 and ai == bi
end

local function status(message, hold)
    local now = GameRules.GetGameTime()
    if not hold and now < (state.message_until or -math.huge) then return end
    state.message = message
    state.message_until = hold and now + hold or -math.huge
end

local function valid(entity)
    return entity ~= nil and (optional(Entity.IsEntity, entity) == true
        or optional(Entity.IsNPC, entity) == true
        or optional(Entity.IsHero, entity) == true or optional(Entity.IsAbility, entity) == true
        or optional(Entity.IsPlayer, entity) == true)
end

local function alive(hero)
    return valid(hero) and Entity.IsAlive(hero)
end

local function enemy(hero, me)
    return alive(hero) and Entity.IsHero(hero) and not NPC.IsIllusion(hero)
        and NPC.IsVisible(hero) and not Entity.IsSameTeam(hero, me)
        and not NPC.HasState(hero, Enum.ModifierState.MODIFIER_STATE_INVULNERABLE)
end

local function lane_creep(unit, me)
    return alive(unit) and optional(NPC.IsLaneCreep, unit) == true
        and not Entity.IsSameTeam(unit, me) and NPC.IsVisible(unit)
end

local function active()
    return ui.enabled:Get() and not (ui.bypass and ui.bypass:IsDown())
end

local function update_roster(me, now)
    if now < state.refresh then return end
    state.refresh = now + 1
    local allies = {}
    for _, hero in ipairs(Heroes.GetAll()) do
        if valid(hero) and hero ~= me and Entity.IsSameTeam(hero, me)
            and not NPC.IsIllusion(hero) and not optional(NPC.IsMeepoClone, hero)
            and optional(Hero.GetReplicatingOtherHeroModel, hero) == nil then
            allies[#allies + 1] = hero
        end
    end
    table.sort(allies, function(a, b) return Entity.GetIndex(a) < Entity.GetIndex(b) end)
    local keys, labels = {}, { "Auto: highest allied net worth" }
    for _, hero in ipairs(allies) do
        keys[#keys + 1] = tostring(Entity.GetIndex(hero))
        labels[#labels + 1] = NPC.GetUnitName(hero):gsub("npc_dota_hero_", "")
    end
    local signature = table.concat(keys, ",")
    if signature ~= state.roster then
        local selected = state.choices[ui.carry:Get()]
        local index = 0
        for i, hero in ipairs(allies) do
            if hero == selected then index = i end
        end
        state.choices = allies
        state.roster = signature
        ui.carry:Update(labels, index)
        ui.carry:Set(index)
    end
end

local function chosen_carry(me)
    local index = ui.carry:Get()
    if index > 0 then return state.choices[index] end
    local best, worth = nil, -1
    for _, hero in ipairs(state.choices) do
        if alive(hero) then
            local player = Entity.RecursiveGetOwner(hero)
            if valid(player) and Entity.IsPlayer(player) then
                local data = optional(Player and Player.GetTeamPlayer, player)
                local value = data and data.networth
                if type(value) == "number" and value > worth then
                    best, worth = hero, value
                end
            end
        end
    end
    return best
end

local function protect(target, me)
    if not enemy(target, me) then return false end
    if not ui.nearby:Get() then return true end
    local carry = chosen_carry(me)
    if not alive(carry) then
        status("No living carry found. Select an ally, or disable carry distance in demo.")
        return false
    end
    if Entity.GetAbsOrigin(carry):Distance2D(Entity.GetAbsOrigin(target)) > ui.radius:Get() then
        status("Carry too far from this enemy")
        return false
    end
    return not NPC.IsIllusion(carry)
end

local function lethal(hp, damage)
    return type(hp) == "number" and hp > 0 and type(damage) == "number"
        and damage > 0 and hp <= damage * (1 + ui.margin:Get() / 100)
end

local function stop(me, target, kind, now)
    if now < state.stopped_until then return end
    local player = Players.GetLocal()
    if not valid(player) then return end
    state.stopped_until = now + 0.08
    status("CANCELLED " .. kind .. " on " .. NPC.GetUnitName(target), 2)
    Player.PrepareUnitOrders(player, Enum.UnitOrder.DOTA_UNIT_ORDER_STOP,
        nil, Vector(0, 0, 0), nil,
        Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY,
        me, false, false, false, true, ID)
    if ui.notices:Get() then
        Log.Write("[Support Kill Guard] Cancelled " .. kind .. " on " .. NPC.GetUnitName(target)
            .. " | " .. state.last_reason)
    end
end

local function magical_damage(raw, target, caster)
    local multiplier = optional(NPC.GetMagicalArmorDamageMultiplier, target)
    if type(multiplier) ~= "number" then return nil end
    local props = Enum.ModifierFunction
    local amp = caster and props and optional(NPC.GetModifierProperty, caster,
        props.MODIFIER_PROPERTY_SPELL_AMPLIFY_PERCENTAGE)
    if type(amp) == "number" then raw = raw * math.max(0, 1 + amp / 100) end
    local damage = raw * multiplier
    local barriers = optional(NPC.GetBarriers, target)
    if barriers then
        damage = damage - (barriers.magic and barriers.magic.current or 0)
            - (barriers.all and barriers.all.current or 0)
    end
    return math.max(0, damage)
end

-- The v2.0 guide explicitly marks GetLevelSpecialValueFor as an incorrect
-- name. Keep it as a fallback for older builds.
local function special(ability, name)
    local value = optional(Ability.GetSpecialValueFor, ability, name)
    if type(value) ~= "number" then value = optional(Ability.GetLevelSpecialValueFor, ability, name) end
    return value
end

local function ability_damage(ability, target, me)
    local raw = optional(Ability.GetDamage, ability)
    if type(raw) ~= "number" or raw <= 0 then raw = special(ability, "damage") end
    if type(raw) ~= "number" or raw <= 0 then return nil end
    local types = Enum.DamageTypes
    local damage_type = optional(Ability.GetDamageType, ability)
    if not types or not damage_type or (damage_type ~= types.DAMAGE_TYPE_MAGICAL
        and damage_type ~= types.DAMAGE_TYPE_PHYSICAL
        and damage_type ~= types.DAMAGE_TYPE_PURE) then return nil end
    if damage_type == types.DAMAGE_TYPE_MAGICAL then
        if NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_MAGIC_IMMUNE)
            or NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_DEBUFF_IMMUNE) then return nil end
        return magical_damage(raw, target, me)
    end
    local multiplier = damage_type == types.DAMAGE_TYPE_PHYSICAL
        and optional(NPC.GetArmorDamageMultiplier, target) or 1
    if type(multiplier) ~= "number" then return nil end
    local damage = raw * multiplier
    local barriers = optional(NPC.GetBarriers, target)
    if barriers then
        damage = damage - (barriers.all and barriers.all.current or 0)
        if damage_type == types.DAMAGE_TYPE_PHYSICAL then
            damage = damage - (barriers.physical and barriers.physical.current or 0)
        end
    end
    return math.max(0, damage)
end

-- A direct order can release before the next update. Check simple, known
-- immediate-damage abilities here, without depending on an animation tick.
local incoming_lethal, prediction_events, should_cancel
local function direct_spell_target(ability, pos, target, me)
    if not ability or not valid(ability) then return end
    local name = Ability.GetName(ability)
    if name == "crystal_maiden_crystal_nova" or name == "crystal_maiden_frostbite" then return end
    local order_targets = {}
    if target and protect(target, me) then
        order_targets[1] = target
    elseif pos then
        local radius = special(ability, "radius")
        if type(radius) ~= "number" or radius <= 0 then radius = special(ability, "damage_radius") end
        if type(radius) ~= "number" or radius <= 0 then radius = special(ability, "aoe_radius") end
        if type(radius) ~= "number" or radius <= 0 or radius > 2500 then return end
        for _, enemy_hero in ipairs(Heroes.GetAll()) do
            if protect(enemy_hero, me) and Entity.GetAbsOrigin(enemy_hero):Distance2D(pos) <= radius then
                order_targets[#order_targets + 1] = enemy_hero
            end
        end
    end
    for _, enemy_hero in ipairs(order_targets) do
        local damage = ability_damage(ability, enemy_hero, me)
        if damage then
            local castpoint = optional(Ability.GetCastPoint, ability) or 0
            local now = GameRules.GetGameTime()
            local events, dp = prediction_events(enemy_hero, now)
            if should_cancel(enemy_hero, me, damage, now + castpoint, now, events, dp) then return enemy_hero end
        end
    end
end

local function attack_damage(me, target)
    local dp = LIB_DAMAGE_PREDICTION
    local damage = dp and optional(dp.calculate_damage, dp, me, target)
    if type(damage) == "number" then return damage end
    local raw = optional(NPC.GetTrueDamage, me)
    local multiplier = optional(NPC.GetArmorDamageMultiplier, target)
    if type(raw) ~= "number" or type(multiplier) ~= "number" then return nil end
    local result = raw * multiplier
    local barriers = optional(NPC.GetBarriers, target)
    if barriers then
        result = result - (barriers.physical and barriers.physical.current or 0)
            - (barriers.all and barriers.all.current or 0)
    end
    return math.max(0, result)
end

-- Only these debuffs have a defensible fallback when the prediction library
-- provides no modifier ticks. Damage parameters are read from the live ability.
local dot_profiles = {
    modifier_silencer_curse_of_the_silent = {keys = {"damage"}, interval = 1},
    modifier_venomancer_venomous_gale = {keys = {"tick_damage"}, interval_key = "tick_interval", interval = 3},
    modifier_venomancer_poison_sting = {keys = {"damage"}, interval = 1},
    modifier_phoenix_fire_spirits_burn = {keys = {"damage_per_second"}, interval = 1},
    modifier_item_urn_damage = {keys = {"soul_damage_amount"}, interval = 1},
    modifier_item_spirit_vessel_damage = {keys = {"soul_damage_amount"}, percent_key = "enemy_hp_drain", interval = 1},
    modifier_item_radiance_debuff = {keys = {"aura_damage"}, interval = 1, aura = true},
}

local function modifier_tick_type(hit, types)
    if not hit then return false end
    if hit.modifier or hit.is_dot then return true end
    for name, value in pairs(types or {}) do
        if type(name) == "string" and name:find("mod", 1, true) and hit.type == value then return true end
    end
    return type(hit.type) == "string" and hit.type:lower():find("mod", 1, true) ~= nil
end

local function fallback_dot(target, horizon, now, covered)
    if horizon <= 0 or not Modifier then return 0 end
    local modifiers = optional(NPC.GetModifiers, target)
    if type(modifiers) ~= "table" then return 0 end
    local total = 0
    for _, debuff in pairs(modifiers) do
        local name = optional(Modifier.GetName, debuff)
        local profile = dot_profiles[name]
        if profile and not (covered and covered[name]) then
            local ability = optional(Modifier.GetAbility, debuff)
            local expires = optional(Modifier.GetDieTime, debuff)
            if ability and ((type(expires) == "number" and expires > now) or profile.aura) then
                local raw
                for _, key in ipairs(profile.keys) do
                    local amount = special(ability, key)
                    if type(amount) == "number" and amount > 0 then raw = amount; break end
                end
                local interval = profile.interval_key and special(ability, profile.interval_key) or nil
                if type(interval) ~= "number" or interval <= 0 then interval = profile.interval end
                local caster = optional(Modifier.GetCaster, debuff)
                if profile.aura and caster and optional(NPC.IsIllusion, caster) then
                    local illusion_damage = special(ability, "aura_damage_illusions")
                    if type(illusion_damage) == "number" and illusion_damage > 0 then raw = illusion_damage end
                end
                if raw and interval and interval > 0 then
                    local seconds = type(expires) == "number" and expires > now
                        and math.min(horizon, expires - now) or horizon
                    local ticks = math.max(0, math.floor(seconds / interval))
                    -- Avoid attributing an already applied or immediately expiring
                    -- tick to the future. Unknown tick phase can still vary.
                    local percentage = profile.percent_key and special(ability, profile.percent_key) or 0
                    if type(percentage) ~= "number" or percentage < 0 then percentage = 0 end
                    local remaining = math.max(0, Entity.GetHealth(target) - raw * ticks)
                    local percentage_damage = remaining * (1 - (1 - math.min(100, percentage) / 100) ^ ticks)
                    local damage = magical_damage(raw * ticks + percentage_damage, target, caster)
                    if type(damage) == "number" then total = total + damage end
                end
            end
        end
    end
    return total
end

prediction_events = function(target, now)
    local dp = LIB_DAMAGE_PREDICTION
    if not dp or not dp.attack_types or type(dp.begin_outgoing) ~= "function" then return nil, nil end
    -- Collector availability differs between library builds. A failed optional
    -- collector must not disable the direct attack and spell guards.
    local ok = pcall(dp.begin_outgoing, dp, target, Entity.GetHealth(target), Entity.GetMaxHealth(target))
    if not ok then return nil, nil end
    local complete=true
    local function collect(name,...)
        if type(dp[name])~="function" then complete=false; return end
        local success=pcall(dp[name],dp,...)
        if not success then complete=false end
    end
    collect("collect_attacks",target,true)
    for _, name in ipairs({"collect_predictions", "collect_projectiles",
        "collect_ability_projectiles", "collect_ability_animations", "collect_modifiers"}) do
        collect(name,target)
    end
    local prediction = dp.targets and dp.targets[target]
    if not prediction or type(prediction.attacks) ~= "table" then return {complete=false}, dp end
    local events = {complete=complete}
    for _, hit in ipairs(prediction.attacks) do
        if type(hit)=="table" and type(hit.time_to_damage) == "number" and hit.time_to_damage >= now
            and type(hit.damage) == "number" and hit.damage > 0 then
            -- Collectors reuse their event tables. A later forecast for another
            -- unit must not mutate the timeline currently being evaluated.
            local snapshot={}
            for key,value in pairs(hit) do snapshot[key]=value end
            if modifier_tick_type(hit,dp.attack_types) then
                local name=hit.modifier_name or hit.modifier
                if type(name)~="string" then name=optional(Modifier and Modifier.GetName,name) end
                if type(name)~="string" then events.complete=false end
            end
            events[#events + 1] = snapshot
        end
    end
    table.sort(events, function(a, b) return a.time_to_damage < b.time_to_damage end)
    state.prediction_quality=events.complete and "full" or "partial"
    return events, dp
end

local function incoming_hit(hit, me, target, dp)
    local types = dp.attack_types
    if hit.type == types.proj or hit.type == types.ability_proj or modifier_tick_type(hit, types) then
        return not hit.is_risk -- Already launched or applied; the source may be any team.
    end
    if hit.attacker and hit.attacker ~= me and valid(hit.attacker)
        and Entity.IsSameTeam(hit.attacker, me)
        and (hit.type == types.anim or hit.type == types.animproj or hit.type == types.ability_anim) then
        -- Includes allied heroes, their illusions and other allied attackers.
        local swing = dp.unit_attack and dp.unit_attack[hit.attacker]
        if hit.type == types.ability_anim then return not hit.is_risk end
        if swing and same(swing.target, target) then return true end
        return optional(NPC.IsAttacking, hit.attacker) == true
            and same(optional(NPC.FindFacingNPC, hit.attacker, nil,
                Enum.TeamType and Enum.TeamType.TEAM_ENEMY, 30,
                (optional(NPC.GetAttackRange, hit.attacker) or 600) + 150), target)
    end
    return false
end

local function future_health(target, me, impact, events, dp, now, ignore)
    local delay = math.max(0, impact - now)
    local hp = Entity.GetHealth(target) + math.max(0, optional(NPC.GetHealthRegen, target) or 0) * delay
    local sources = {ally = 0, projectile = 0, dot = 0}
    if not ui.incoming:Get() then return hp, sources end
    local covered={}
    local unknown_modifier=false
    for _, hit in ipairs(events or {}) do
        if hit.time_to_damage<=impact and modifier_tick_type(hit,dp and dp.attack_types) then
            local name=hit.modifier_name or hit.modifier
            if type(name)~="string" then name=optional(Modifier and Modifier.GetName,name) end
            if type(name)=="string" then covered[name]=true else unknown_modifier=true end
        end
        if hit.time_to_damage <= impact and dp and (not ignore or not same(hit.attacker, ignore))
            and incoming_hit(hit, me, target, dp) then
            hp = hp - hit.damage
            local bucket = modifier_tick_type(hit, dp.attack_types) and "dot" or "ally"
            if hit.type == dp.attack_types.proj or hit.type == dp.attack_types.ability_proj then bucket = "projectile" end
            sources[bucket] = sources[bucket] + hit.damage
        end
    end
    if not unknown_modifier then
        local damage = fallback_dot(target, delay, now,covered)
        hp, sources.dot = hp - damage, sources.dot + damage
    end
    return hp, sources
end

incoming_lethal = function(target, me, damage, impact, now, events, dp)
    local hp, sources = future_health(target, me, impact, events, dp, now)
    -- If the target already dies to committed damage before our hit, stop as
    -- well: our hit cannot give the carry that kill.
    local blocked = type(damage) == "number" and damage > 0 and hp <= 0 or lethal(hp, damage)
    if blocked then
        state.last_reason = string.format("HP %d -> %.0f | your hit %.0f | ally %.0f, shot %.0f, DoT %.0f",
            Entity.GetHealth(target), hp, damage, sources.ally, sources.projectile, sources.dot)
    end
    return blocked
end

local function allied_sleep(target,me)
    if not alive(target) or not optional(Entity.IsHero,target) or Entity.IsSameTeam(target,me) then return false end
    for _,mod in pairs(optional(NPC.GetModifiers,target) or {}) do
        local name=optional(Modifier and Modifier.GetName,mod)
        if name=="modifier_bane_nightmare" or name=="modifier_elder_titan_echo_stomp" then
            local caster=optional(Modifier.GetCaster,mod)
            if valid(caster) and Entity.IsSameTeam(caster,me)
                and not (name=="modifier_bane_nightmare" and same(caster,me)) then return true end
        end
    end
    return false
end
local function core_can_finish(target, me, impact, now, events, dp)
    local carry = chosen_carry(me)
    if not alive(carry) or not NPC.IsVisible(carry) or optional(NPC.IsIllusion, carry) then return false end
    -- An already released carry projectile can finish even if the carry has
    -- since moved away, become stunned or started another action.
    for _, hit in ipairs(events or {}) do
        if dp and same(hit.attacker, carry) and not hit.is_risk
            and (hit.type == dp.attack_types.proj or hit.type == dp.attack_types.ability_proj)
            and hit.time_to_damage >= now then
            local hp = future_health(target, me, hit.time_to_damage, events, dp, now, carry)
            if hp > 0 and hp <= hit.damage then return true end
        end
    end
    if optional(NPC.IsChannellingAbility, carry) then return false end
    if events and events.complete==false then return nil end
    if optional(NPC.HasState, carry, Enum.ModifierState.MODIFIER_STATE_STUNNED) then
        for _,mod in pairs(optional(NPC.GetModifiers,carry) or {}) do
            local name=optional(Modifier and Modifier.GetName,mod)
            if type(name)=="string" and name:find("stun",1,true) then
                local ends=optional(Modifier.GetDieTime,mod)
                if type(ends)=="number" and ends>impact then return false,"disabled" end
            end
        end
        return nil
    end
    if optional(NPC.HasState, carry, Enum.ModifierState.MODIFIER_STATE_DISARMED) then return false end
    local range = (optional(NPC.GetAttackRange, carry) or 150)
        + (optional(NPC.GetAttackRangeBonus, carry) or 0)
    local distance = Entity.GetAbsOrigin(carry):Distance2D(Entity.GetAbsOrigin(target))
    if distance > range + 80 then return false end
    local swing = dp and dp.unit_attack and dp.unit_attack[carry]
    if lane_creep(target,me) and swing and optional(NPC.IsAttacking,carry)==true then
        for _,hit in ipairs(events or {}) do
            local source=hit.attacker
            if source and hit.type==dp.attack_types.proj and not hit.is_risk
                and (optional(NPC.GetUnitName,source) or ""):find("_tower",1,true) then
                local facing=optional(NPC.FindFacingNPC,carry,nil,Enum.TeamType and Enum.TeamType.TEAM_ENEMY,20,range+80)
                if alive(facing) and optional(Entity.IsHero,facing) and not Entity.IsSameTeam(facing,carry) then return false end
            end
        end
    end
    if swing and swing.target and not same(swing.target, target) then return false end
    local point = optional(NPC.GetAttackAnimPoint, carry)
    local speed = optional(NPC.GetAttackSpeed, carry)
    local time = type(point) == "number" and point > 0
        and point / math.max(0.2, type(speed) == "number" and speed or 1) or 0.4
    if optional(NPC.IsRanged, carry) then
        local projectile = optional(NPC.GetAttackProjectileSpeed, carry)
        if type(projectile) ~= "number" or projectile <= 0 then return false end
        time = time + distance / projectile
    end
    local turn=optional(NPC.GetTimeToFace,carry,target)
    if type(turn)=="number" and turn>0 then time=time+turn end
    -- Only a live swing confirms readiness; absent one, do not assume an
    -- arbitrary carry attack cooldown is already over.
    if not swing or not same(swing.target,target) then return nil end
    local arrival = swing and type(swing.time_to_damage) == "number"
        and math.max(now, swing.time_to_damage) or now + time
    if arrival > math.max(impact, now) + 0.8 or arrival > now + 1.4 then return false end
    local damage = attack_damage(carry, target)
    if type(damage) ~= "number" or damage <= 0 then return false end
    local health = future_health(target, me, arrival, events, dp, now, carry)
    return health > 0 and health <= damage * 1.05
end

should_cancel = function(target, me, damage, impact, now, events, dp, creep)
    if not incoming_lethal(target, me, damage, impact, now, events, dp) then return false end
    local hp = future_health(target, me, impact, events, dp, now)
    if not creep and hp <= 0 then
        state.last_reason = "Already lethal incoming damage | " .. state.last_reason
        return true
    end
    if creep then
        if not core_can_finish(target, me, impact, now, events, dp) then return false end
        state.last_reason = "Lane creep for carry | " .. state.last_reason
        return true
    end
    local finish,reason=core_can_finish(target, me, impact, now, events, dp)
    if finish==false and (ui.core_window:Get() or reason=="disabled") then
        state.last_reason = "Allowed: carry cannot finish | " .. state.last_reason
        return false
    end
    return true
end

local function frostbite_target(ability, target, me)
    if not ui.frostbite:Get() or not ability or not target
        or Ability.GetName(ability) ~= "crystal_maiden_frostbite" or not protect(target, me) then return end
    if NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_MAGIC_IMMUNE)
        or NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_DEBUFF_IMMUNE) then return end
    if optional(NPC.IsLinkensProtected, target) or optional(NPC.IsMirrorProtected, target) then return end
    local dps = special(ability, "damage_per_second")
    local duration = special(ability, "duration")
    if type(dps) ~= "number" or dps <= 0 or type(duration) ~= "number" or duration <= 0 then
        status("Frostbite damage/duration unavailable")
        return
    end
    local resistance = ZHelpers and optional(ZHelpers.get_status_resistance, target) or 0
    if type(resistance) ~= "number" then resistance = 0 end
    duration = duration * (1 - math.max(0, math.min(1, resistance)))
    local duration_amp = ZHelpers and optional(ZHelpers.get_duration_amp, me)
    if type(duration_amp) == "number" and duration_amp > 0 then duration = duration * duration_amp end
    local damage = magical_damage(dps * duration, target, me)
    if not damage then return end
    local now = GameRules.GetGameTime()
    local events, dp = prediction_events(target, now)
    local hp = future_health(target, me, now + duration, events, dp, now)
    state.spell_info = string.format("Frostbite: HP %.0f / estimated total %.0f over %.2fs", hp, damage, duration)
    if should_cancel(target, me, damage, now + duration, now, events, dp) then return target end
end

-- Explicit Crystal Nova fallback: the generic animation collector does not
-- guarantee point-target AoE coverage. Values come from the live ability KV.
local function nova_target(ability, pos, me)
    if not ability or not pos or Ability.GetName(ability) ~= "crystal_maiden_crystal_nova" then return end
    local raw = special(ability, "nova_damage")
    local radius = special(ability, "radius")
    state.spell_info = "Nova: raw=" .. tostring(raw) .. " radius=" .. tostring(radius)
    if type(raw) ~= "number" or raw <= 0 or type(radius) ~= "number" or radius <= 0 then
        status("Crystal Nova damage/radius unavailable")
        return
    end
    local checked = 0
    for _, target in ipairs(Heroes.GetAll()) do
        if protect(target, me) and Entity.GetAbsOrigin(target):Distance2D(pos) <= radius
            and not NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_MAGIC_IMMUNE)
            and not NPC.HasState(target, Enum.ModifierState.MODIFIER_STATE_DEBUFF_IMMUNE) then
            -- Account for available spell amplification and magic/all-damage barriers.
            local damage = magical_damage(raw, target, me)
            if not damage then status("Magic resistance unavailable"); return end
            local now = GameRules.GetGameTime()
            local impact = now + Ability.GetCastPoint(ability)
            local events, dp = prediction_events(target, now)
            local hp = future_health(target, me, impact, events, dp, now)
            checked = checked + 1
            state.spell_info = string.format("Nova: HP %.0f / estimated damage %.0f / radius %.0f", hp, damage, radius)
            if should_cancel(target, me, damage, impact, now, events, dp) then return target end
        end
    end
    if checked == 0 then state.spell_info = state.spell_info .. " / no eligible enemy in area" end
end

local function lane_spell_target(ability, pos, target, me)
    if not ui.lane:Get() or not ability then return end
    local candidates = {}
    if lane_creep(target, me) then
        candidates[1] = target
    elseif pos then
        local radius = special(ability, "radius")
        if type(radius) ~= "number" or radius <= 0 then radius = special(ability, "damage_radius") end
        if type(radius) ~= "number" or radius <= 0 or radius > 1200 then return end
        local units = optional(NPCs and NPCs.GetAll)
        if type(units) ~= "table" then return end
        for _, creep in ipairs(units) do
            if lane_creep(creep, me) and Entity.GetAbsOrigin(creep):Distance2D(pos) <= radius then
                candidates[#candidates + 1] = creep
            end
        end
    end
    for _, creep in ipairs(candidates) do
        local damage = ability_damage(ability, creep, me)
        if Ability.GetName(ability) == "crystal_maiden_crystal_nova" then
            local raw = special(ability, "nova_damage")
            if type(raw) == "number" and raw > 0 then damage = magical_damage(raw, creep, me) end
        end
        if type(damage) == "number" and damage > 0 then
            local now = GameRules.GetGameTime()
            local impact = now + (optional(Ability.GetCastPoint, ability) or 0)
            local events, dp = prediction_events(creep, now)
            if should_cancel(creep, me, damage, impact, now, events, dp, true) then return creep end
        end
    end
end

local function local_order(order, me)
    local issuer = order.orderIssuer
    local modes = Enum.PlayerOrderIssuer
    if order.player and order.player ~= Players.GetLocal() then return false end
    if issuer == modes.DOTA_ORDER_ISSUER_HERO_ONLY then return order.npc == nil or order.npc == me end
    if issuer == modes.DOTA_ORDER_ISSUER_SELECTED_UNITS or issuer == modes.DOTA_ORDER_ISSUER_CURRENT_UNIT_ONLY then
        if order.npc and order.npc ~= me then return false end
        local units = Player.GetSelectedUnits(Players.GetLocal())
        return type(units) == "table" and #units == 1 and units[1] == me
    end
    return issuer == modes.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY and order.npc == me
end

local function casting(me)
    -- Slot enumeration is bounded; most heroes have far fewer than 32 abilities.
    for slot = 0, 31 do
        local ability = NPC.GetAbilityByIndex(me, slot)
        if ability and Ability.IsInAbilityPhase(ability) then return true end
    end
    for slot = 0, 16 do
        local item = NPC.GetItemByIndex(me, slot)
        if item and Ability.IsInAbilityPhase(item) then return true end
    end
    return false
end

local function cancel_kind(hit, me, target, dp, now, in_phase)
    if not same(hit.attacker, me) then return nil end
    local types = dp.attack_types
    if ui.spells:Get() and in_phase and hit.type == types.ability_anim then
        return "spell"
    end
    if ui.attacks:Get() and (hit.type == types.anim or hit.type == types.animproj) then
        local swing = dp.unit_attack and dp.unit_attack[me]
        if swing and swing.target == target and type(swing.start_anim_time) == "number"
            and type(swing.castpoint) == "number"
            and now < swing.start_anim_time + swing.castpoint then
            return "attack"
        end
    end
    return nil
end

local function inspect(target, me, dp, now, in_phase)
    local events = prediction_events(target, now)
    if not events then return end
    for _, hit in ipairs(events) do
        local kind = cancel_kind(hit, me, target, dp, now, in_phase)
        local delay = hit.time_to_damage - now
        if kind and delay <= 2 and should_cancel(target, me, hit.damage,
            hit.time_to_damage, now, events, dp) then
            stop(me, target, kind, now)
            return true
        end
    end
end

register_update("guard",function()
    if not ui.enabled:Get() then
        state.pending=nil; state.attack_windup=nil; state.attack_target=nil
        status("OFF: enable support mode"); return
    end
    if not active() then
        state.pending=nil; state.attack_windup=nil; state.attack_target=nil
        status("Bypass key held"); return
    end
    if GameRules.IsPaused() then status("Game paused"); return end
    local now = GameRules.GetGameTime()
    if now < state.next_check or now < state.stopped_until then return end
    state.next_check = now + 0.03
    local me = Heroes.GetLocal()
    if not alive(me) then status("No living local hero"); return end
    update_roster(me, now)
    status(ui.nearby:Get() and "Active: only protect enemies near the selected carry" or "Active: carry distance disabled")
    if ui.nearby:Get() and not alive(chosen_carry(me)) then
        status("No living carry found. Select an ally, or disable carry distance in demo.")
    end
    -- Never interrupt an ongoing channel, including items, using a stale
    -- attack windup or a queued spell record.
    if NPC.IsChannellingAbility(me) then status("Channel in progress: existing damage cannot be undone"); return end
    for slot = 0, 16 do
        local item = NPC.GetItemByIndex(me, slot)
        if item and optional(Ability.IsChannelling,item) then return end
    end
    local pending = state.pending
    if pending and now > pending.expires then state.pending = nil; pending = nil end
    if ui.spells:Get() and pending and valid(pending.ability) and Ability.IsInAbilityPhase(pending.ability) then
        local target = nova_target(pending.ability, pending.position, me)
            or frostbite_target(pending.ability, pending.target, me)
            or direct_spell_target(pending.ability, pending.position, pending.target, me)
            or lane_spell_target(pending.ability, pending.position, pending.target, me)
        if target then stop(me, target, Ability.GetName(pending.ability), now); state.pending = nil; return end
    end
    local windup = state.attack_windup
    if windup and now<windup.ends and ui.attacks:Get() and allied_sleep(windup.target,me) then
        stop(me,windup.target,"Не буди цель",now); state.attack_windup=nil; return
    end
    if ui.attacks:Get() and windup and not casting(me) and now < windup.ends
        and (protect(windup.target, me) or ui.lane:Get() and lane_creep(windup.target, me)) then
        local events, dp = prediction_events(windup.target, now)
        if should_cancel(windup.target, me, attack_damage(me, windup.target),
            windup.impact, now, events, dp, lane_creep(windup.target, me)) then
            stop(me, windup.target, "attack windup", now)
            state.attack_windup = nil
            return
        end
    end
    local dp = LIB_DAMAGE_PREDICTION
    if not dp or not dp.attack_types or type(dp.begin_outgoing) ~= "function" then
        if not state.warning then
            Log.Write("[Support Kill Guard] LIB_DAMAGE_PREDICTION unavailable; only direct orders and animation fallback work.")
            state.warning = true
        end
        status("Prediction library unavailable: direct casts/attacks and animation fallback only")
        return
    end
    local in_phase = ui.spells:Get() and casting(me)
    local swing = dp.unit_attack and dp.unit_attack[me]
    if not in_phase and not (ui.attacks:Get() and swing) then return end
    if in_phase then status("Spell windup: waiting for a cancellable lethal damage prediction") end
    for _, target in ipairs(Heroes.GetAll()) do
        if protect(target, me) and (in_phase or (swing and swing.target == target)) then
            if inspect(target, me, dp, now, in_phase) then return end
        end
    end
end)

function script.OnPrepareUnitOrders(order)
    if type(order) ~= "table" then return true end
    if GameRules.IsPaused and GameRules.IsPaused() then return true end
    if order.identifier == ID or not active() then return true end
    local me = Heroes.GetLocal()
    if not alive(me) then return true end
    local now = GameRules.GetGameTime()
    update_roster(me, now)
    if local_order(order, me) and not order.queue then
        state.pending = nil
        state.attack_windup = nil
        if order.order ~= Enum.UnitOrder.DOTA_UNIT_ORDER_ATTACK_TARGET then state.attack_target = nil end
    end
    local is_cast = order.order == Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_POSITION
        or order.order == Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_TARGET
        or order.order == Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_NO_TARGET
    if ui.spells:Get() and is_cast
        and order.ability and same(Ability.GetOwner(order.ability), me) then
        if order.player and order.player ~= Players.GetLocal() then return true end
        local name=Ability.GetName(order.ability)
        if name=="item_ward_observer" or name=="item_ward_sentry" or name=="item_ward_dispenser" then return true end
        local target = nova_target(order.ability, order.position, me)
            or frostbite_target(order.ability, order.target, me)
            or direct_spell_target(order.ability, order.position, order.target, me)
            or lane_spell_target(order.ability, order.position, order.target, me)
        if target then
            status("BLOCKED " .. Ability.GetName(order.ability), 2)
            return false
        end
        if not order.queue then
            state.pending = { ability = order.ability, position = order.position, target = order.target, expires = now + 3 }
        end
        return true
    end
    if not ui.attacks:Get() or order.order ~= Enum.UnitOrder.DOTA_UNIT_ORDER_ATTACK_TARGET
        or not local_order(order, me) then return true end
    if allied_sleep(order.target,me) then status("Не буди цель",2); return false end
    if not protect(order.target, me) and not (ui.lane:Get() and lane_creep(order.target, me)) then
        state.attack_target, state.attack_windup = nil, nil
        return true
    end
    local damage = attack_damage(me, order.target)
    if not order.queue then state.attack_target = order.target end
    local windup = optional(NPC.GetAttackAnimPoint, me)
    local speed = optional(NPC.GetAttackSpeed, me)
    local delay = type(windup) == "number" and windup > 0 and windup / math.max(0.2, type(speed) == "number" and speed or 1) or 0.35
    if optional(NPC.IsRanged, me) then
        local projectile_speed = optional(NPC.GetAttackProjectileSpeed, me)
        if type(projectile_speed) == "number" and projectile_speed > 0 then
            delay = delay + Entity.GetAbsOrigin(me):Distance2D(Entity.GetAbsOrigin(order.target)) / projectile_speed
        end
    end
    local events, dp = prediction_events(order.target, now)
    if should_cancel(order.target, me, damage, now + math.min(2, delay), now, events, dp,
        lane_creep(order.target, me)) then
        status("BLOCKED lethal attack order", 2)
        return false
    end
    return true
end

function script.OnGameEnd()
    state.choices, state.roster = {}, ""
    state.refresh, state.next_check, state.stopped_until = -math.huge, -math.huge, -math.huge
    state.warning = false
    state.last_error, state.next_block_log = nil, nil
    state.pending = nil
    state.attack_target, state.attack_windup = nil, nil
    state.message_until = -math.huge
    state.last_reason = "No cancellation yet"
    status("Waiting for game update")
    ui.carry:Update({ "Auto: highest allied net worth" }, 0)
    ui.carry:Set(0)
end

function script.OnDraw()
    if not ui.status:Get() then return end
    if not state.font then state.font = Render.LoadFont("Arial", Enum.FontCreate.FONTFLAG_ANTIALIAS, 500) end
    Render.Text(state.font, 16, "Support Kill Guard v"..RELEASE_VERSION..": " .. state.message,
        Vec2(30, 220), Color(255, 220, 120, 255))
    Render.Text(state.font, 14, "Orders: " .. tostring(state.order_count) .. " / " .. state.order_info,
        Vec2(30, 242), Color(230, 230, 230, 255))
    Render.Text(state.font, 14, state.spell_info, Vec2(30, 262), Color(230, 230, 230, 255))
    Render.Text(state.font, 13, state.last_reason, Vec2(30, 282), Color(180, 230, 180, 255))
    if state.last_error then
        Render.Text(state.font, 14, state.last_error, Vec2(30, 302), Color(255, 100, 100, 255))
    end
end

-- Surface actual runtime failures on screen. A stale debug.log must not leave
-- the user with an enabled switch and silently failing callbacks.
local function report_error(where, err)
    local message = where .. ": " .. tostring(err)
    if state.last_error ~= message then Log.Write("[Support Kill Guard] " .. message) end
    state.last_error = message
    status("Runtime error; see red diagnostic line", 5)
end

local order_handler = script.OnPrepareUnitOrders
function script.OnPrepareUnitOrders(order)
    if type(order) ~= "table" then return true end
    state.order_count = state.order_count + 1
    local ok, result = pcall(function()
        local name = order.ability and Ability.GetName(order.ability) or "no ability"
        state.order_info = "type=" .. tostring(order.order) .. " / " .. name
            .. " / nearby=" .. tostring(ui.nearby:Get())
        return order_handler(order)
    end)
    if not ok then report_error("OnPrepareUnitOrders", result); return true end
    if result == false then
        state.order_info = state.order_info .. " / BLOCKED"
        local now = GameRules.GetGameTime()
        if ui.notices:Get() and now >= (state.next_block_log or -math.huge) then
            state.next_block_log = now + 0.5
            Log.Write("[Support Kill Guard] " .. state.order_info .. " | " .. state.last_reason)
        end
    end
    return result
end

-- Some automation scripts call API functions with callback=false. Check those
-- calls too, preserving original arguments/return values and existing wrappers.
local function install_hook(ns, name, extract)
    if type(ns) ~= "table" or type(ns[name]) ~= "function" then return end
    local original = ns[name]
    local wrapper = function(...)
        local args = table.pack(...)
        if state.hooks_active then
            local ok, allow = pcall(function() return script.OnPrepareUnitOrders(extract(args)) end)
            if ok and allow == false then
                if name=="PrepareUnitOrders" and state.issuing_id and args[12]==state.issuing_id then return false end
                return nil
            end
            if not ok then report_error("API " .. name, allow) end
        end
        return original(table.unpack(args, 1, args.n))
    end
    local ok = pcall(function() ns[name] = wrapper end)
    if ok and ns[name] == wrapper then
        state.hooks[#state.hooks + 1] = { ns = ns, name = name, wrapper = wrapper, original = original }
    end
end

function script.OnScriptsLoaded()
    if state.hooks_installed then return end
    state.hooks_installed = true
    install_hook(Ability, "CastPosition", function(a)
        return { order = Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_POSITION, ability = a[1], position = a[2], queue = a[3] }
    end)
    install_hook(Ability, "CastTarget", function(a)
        return { order = Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_TARGET, ability = a[1], target = a[2], queue = a[3] }
    end)
    install_hook(Ability, "CastNoTarget", function(a)
        return { order = Enum.UnitOrder.DOTA_UNIT_ORDER_CAST_NO_TARGET, ability = a[1], queue = a[2] }
    end)
    install_hook(Player, "PrepareUnitOrders", function(a)
        return { player = a[1], order = a[2], target = a[3], position = a[4], ability = a[5],
            orderIssuer = a[6], npc = a[7], queue = a[8], identifier = a[12] }
    end)
    install_hook(Player, "AttackTarget", function(a)
        return { player = a[1], order = Enum.UnitOrder.DOTA_UNIT_ORDER_ATTACK_TARGET, npc = a[2],
            target = a[3], queue = a[4], identifier = a[7], orderIssuer = Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY }
    end)
end

function script.OnAddUnitOrder(order)
    return script.OnPrepareUnitOrders(order)
end

function script.OnUnitAnimation(data)
    local ok, err = pcall(function()
        local me = Heroes.GetLocal()
        if type(data) ~= "table" or not active() or not same(data.unit, me) then return end
        local is_attack = ZHelpers and optional(ZHelpers.is_attack_activity, data.activity)
        if is_attack == nil then
            is_attack = type(data.sequenceName) == "string" and data.sequenceName:lower():find("attack", 1, true) ~= nil
        end
        if not is_attack then state.attack_windup = nil; return end
        local dp = LIB_DAMAGE_PREDICTION
        local swing = dp and dp.unit_attack and dp.unit_attack[me]
        local target = swing and swing.target or state.attack_target
        if not target or type(data.castpoint) ~= "number" or data.castpoint <= 0 then return end
        local ends = GameRules.GetGameTime() + data.castpoint
        local travel = 0
        local speed = optional(NPC.GetAttackProjectileSpeed, me)
        if optional(NPC.IsRanged, me) and type(speed) == "number" and speed > 0 then
            travel = Entity.GetAbsOrigin(me):Distance2D(Entity.GetAbsOrigin(target)) / speed
        end
        state.attack_windup = { target = target, ends = ends, impact = ends + travel }
    end)
    if not ok then report_error("OnUnitAnimation", err) end
end

function script.OnUnitAnimationEnd(data)
    if data and same(data.unit, Heroes.GetLocal()) then state.attack_windup = nil end
end

function script.OnPreReload()
    state.hooks_active = false
    for _, hook in ipairs(state.hooks) do
        -- Do not overwrite another script's wrapper installed after ours.
        if hook.ns[hook.name] == hook.wrapper then hook.ns[hook.name] = hook.original end
    end
    script.OnGameEnd()
end

group:Label("VERSION "..RELEASE_VERSION.." - initialization complete")
Log.Write("[Support Kill Guard v"..RELEASE_VERSION.."] Loaded. Menu: Scripts > Scripts > Support Kill Guard > Settings > Main")
local function valid_map_point(p)
    return p and type(p.x)=="number" and type(p.y)=="number"
end

-- Standalone window; native menu widgets remain the single source of settings.
-- Experience is awarded around the dying creep, not around the carry.
ui.xp = group:Switch("XP helper", false)
ui.xp_radius = group:Slider("Experience radius", 1000, 2000, 1500)
local xp = {message="Ожидание данных", next_check=-math.huge}
local function xp_update()
    xp.hint=nil
    if not ui.xp:Get() then xp.message="Выключен"; return end
    local now=GameRules.GetGameTime()
    if now < xp.next_check then return end
    xp.next_check=now+0.3
    local me=Heroes.GetLocal()
    if not alive(me) then xp.message="Герой недоступен"; return end
    update_roster(me,now)
    local carry=chosen_carry(me)
    local units=optional(NPCs and NPCs.GetAll)
    if type(units)~="table" then xp.message="Список крипов недоступен"; return end
    local mypos=Entity.GetAbsOrigin(me)
    local corepos=alive(carry) and Entity.GetAbsOrigin(carry)
    local previous=xp.pos
    xp.pos={x=mypos.x,y=mypos.y,at=now}
    local count=0
    for _,unit in pairs(units) do
        if lane_creep(unit,me) then
            local pos=Entity.GetAbsOrigin(unit)
            local distance,radius=pos:Distance2D(mypos),ui.xp_radius:Get()
            if previous and previous.x and previous.y and pos.x and pos.y and now-previous.at<0.8
                and distance<=radius and distance>=radius-140 and distance>math.sqrt((pos.x-previous.x)^2+(pos.y-previous.y)^2)+8
                and (optional(NPC.GetUnitName,unit) or ""):find("ranged",1,true) then
                local heroes=optional(Heroes.GetAll)
                local alone=type(heroes)=="table"
                for _,h in pairs(heroes or {}) do
                    if alive(h) and not same(h,me) and Entity.IsSameTeam(h,me) and not optional(NPC.IsIllusion,h)
                        and pos:Distance2D(Entity.GetAbsOrigin(h))<=radius then alone=false;break end
                end
                local events,dp=prediction_events(unit,now)
                if alone and events and dp and future_health(unit,me,now+1.2,events,dp,now)<=0 then
                    xp.hint="Задержись на опыт";xp.message=xp.hint;return
                end
            end
            if corepos and distance<=radius and pos:Distance2D(corepos)<=radius then
                count=count+1
            end
        end
    end
    xp.message=count>0 and ("Общий радиус опыта: крипов "..count) or "Нет общих крипов в радиусе"
end
register_update("xp",xp_update)
local xp_end_previous=script.OnGameEnd
function script.OnGameEnd()
    xp.next_check=-math.huge
    xp.pos=nil;xp.hint=nil
    xp.message="Ожидание данных"
    xp_end_previous()
end
-- Ranged creep assistant gives an estimate; another player's next order is unknown.
ui.ranged_helper=group:Switch("Ranged creep helper", false)
local ranged={message="Ожидание данных",target=nil,next_check=-math.huge}
local function ranged_update()
    if not ui.ranged_helper:Get() then ranged.target=nil; ranged.message="Выключен"; return end
    local now=GameRules.GetGameTime()
    if now<ranged.next_check then return end
    ranged.next_check=now+0.25
    ranged.target=nil
    local me=Heroes.GetLocal()
    if not alive(me) then ranged.message="Герой недоступен"; return end
    update_roster(me,now)
    local carry=chosen_carry(me)
    if not alive(carry) then ranged.message="Выбери живого кора"; return end
    local dp=LIB_DAMAGE_PREDICTION
    if not dp or not dp.attack_types or type(dp.collect_attacks)~="function"
        or type(dp.collect_projectiles)~="function" then
        ranged.message="Нужна библиотека прогноза урона"; return
    end
    if not ui.incoming:Get() then ranged.message="Включи учёт входящего урона"; return end
    local units=optional(NPCs and NPCs.GetAll)
    if type(units)~="table" then ranged.message="Список крипов недоступен"; return end
    local mypos=Entity.GetAbsOrigin(me)
    local range=(optional(NPC.GetAttackRange,me) or 150)+(optional(NPC.GetAttackRangeBonus,me) or 0)
    ranged.message="Нет подходящего дальника поблизости"
    for _,unit in pairs(units) do
        local name=optional(NPC.GetUnitName,unit)
        if lane_creep(unit,me) and type(name)=="string" and name:find("ranged",1,true)
            and mypos:Distance2D(Entity.GetAbsOrigin(unit))<=range then
            local damage=attack_damage(me,unit)
            local point=optional(NPC.GetAttackAnimPoint,me) or 0.4
            local speed=optional(NPC.GetAttackSpeed,me) or 1
            local delay=point/math.max(0.2,speed)
            if optional(NPC.IsRanged,me) then
                local projectile=optional(NPC.GetAttackProjectileSpeed,me)
                if type(projectile)~="number" or projectile<=0 then
                    ranged.message="Скорость снаряда недоступна"; return
                end
                delay=delay+mypos:Distance2D(Entity.GetAbsOrigin(unit))/projectile
            end
            local events,prediction=prediction_events(unit,now)
            if not prediction or not events or events.complete==false or type(damage)~="number" or damage<=0 then
                ranged.message="Недостаточно данных для расчёта"; return
            end
            local hp=future_health(unit,me,now+delay,events,prediction,now)
            for _,hit in ipairs(events) do
                if prediction.attack_types.proj and hit.type==prediction.attack_types.proj
                    and not hit.is_risk and same(hit.attacker,carry)
                    and hit.damage>=Entity.GetHealth(unit)+math.max(0,optional(NPC.GetHealthRegen,unit) or 0)*(hit.time_to_damage-now) then
                    ranged.message="Кор сам добивает дальника"
                    return
                end
            end
            local remaining=hp-damage
            if remaining>0 and core_can_finish(unit,me,now+delay,now,events,prediction) then
                ranged.message="Дальник уже доступен кору — не подбивай"
            elseif remaining>0 then
                local core_damage=attack_damage(carry,unit)
                local distance=Entity.GetAbsOrigin(carry):Distance2D(Entity.GetAbsOrigin(unit))
                local core_range=(optional(NPC.GetAttackRange,carry) or 150)+(optional(NPC.GetAttackRangeBonus,carry) or 0)
                if type(core_damage)=="number" and remaining>damage*0.25
                    and remaining<=core_damage*0.85 and distance<=core_range
                    and not optional(NPC.HasState,carry,Enum.ModifierState.MODIFIER_STATE_STUNNED)
                    and not optional(NPC.HasState,carry,Enum.ModifierState.MODIFIER_STATE_DISARMED) then
                    ranged.target=unit
                    ranged.message=string.format("Можно подбить: после удара ~%.0f HP",remaining)
                    return
                end
                ranged.message="Ждать: кор далеко или урон не подходит"
            else ranged.message="Не бей: тычка может убить дальника" end
        end
    end
end
register_update("ranged",ranged_update)
local ranged_end=script.OnGameEnd
function script.OnGameEnd()
    ranged.target=nil; ranged.next_check=-math.huge; ranged.message="Ожидание данных"
    ranged_end()
end
-- This module only reports known resources; it never buys or transfers items.
ui.regen_helper=group:Switch("Support regen helper",false)
ui.regen_hp=group:Slider("Carry health reminder (%)",20,90,60)
ui.regen_mana=group:Slider("Carry mana reminder (%)",10,90,30)
local regen={status="Ожидание данных", supplies="", detail="", next_check=-math.huge}
local regen_names={item_tango="танго",item_tango_single="танго",item_flask="салва",item_clarity="кларити",item_enchanted_mango="манго"}
local function regen_inventory(unit,first,last)
    local items={}
    for slot=first,last do
        local item=optional(NPC.GetItemByIndex,unit,slot)
        local name=item and optional(Ability.GetName,item)
        local charges=item and optional(Item.GetCurrentCharges,item)
        if name and regen_names[name] and type(charges)=="number" and charges>0 then
            items[name]=(items[name] or 0)+charges
        end
    end
    return items
end
local function regen_list(items)
    local labels={}
    for _,name in ipairs({"item_tango","item_tango_single","item_flask","item_clarity","item_enchanted_mango"}) do
        if items[name] then labels[#labels+1]=regen_names[name].." x"..items[name] end
    end
    return #labels>0 and table.concat(labels,", ") or "нет"
end
local function regen_update()
    if not ui.regen_helper:Get() then regen.status="Выключен"; regen.supplies=""; regen.detail=""; return end
    local now=GameRules.GetGameTime()
    if now<regen.next_check then return end
    regen.next_check=now+0.5
    regen.supplies=""; regen.detail=""; regen.storage=""
    local me=Heroes.GetLocal()
    if not alive(me) then regen.status="Герой недоступен"; return end
    update_roster(me,now)
    local carry=chosen_carry(me)
    if not alive(carry) then regen.status="Выбери живого кора"; return end
    local hp=optional(Entity.GetHealth,carry)
    local maxhp=optional(Entity.GetMaxHealth,carry)
    local mana=optional(NPC.GetMana,carry)
    local maxmana=optional(NPC.GetMaxMana,carry)
    if type(hp)~="number" or type(maxhp)~="number" or maxhp<=0 then
        regen.status="Здоровье кора недоступно"; return
    end
    local hp_pct=100*hp/maxhp
    local mana_pct=type(mana)=="number" and type(maxmana)=="number" and maxmana>0 and 100*mana/maxmana or nil
    regen.status=string.format("Кор: HP %.0f%% | мана %s",hp_pct,mana_pct and string.format("%.0f%%",mana_pct) or "нет данных")
    local health_low=hp_pct<=ui.regen_hp:Get()
    local mana_low=mana_pct and mana_pct<=ui.regen_mana:Get()
    if not health_low and not mana_low then regen.supplies="Реген пока не требуется по порогам"; return end
    if type(NPC.GetItemByIndex)~="function" or not Item or type(Item.GetCurrentCharges)~="function" then
        regen.supplies="Проверь расходники: инвентарь недоступен"; return
    end
    local core=regen_inventory(carry,0,8)
    local active=regen_inventory(me,0,5)
    local backpack=regen_inventory(me,6,8)
    local stash=regen_inventory(me,9,14)
    local courier=optional(Couriers and Couriers.GetLocal)
    local cargo=courier and regen_inventory(courier,0,5) or nil
    local healing=optional(NPC.HasModifier,carry,"modifier_tango_heal")
        or optional(NPC.HasModifier,carry,"modifier_flask_healing")
    local restoring=optional(NPC.HasModifier,carry,"modifier_clarity_potion")
    local need=health_low and mana_low and "Нужны HP и мана" or health_low and "Нужен HP" or "Нужна мана"
    local suggestions={}
    if health_low then
        if healing then suggestions[#suggestions+1]="лечение уже действует"
        elseif core.item_tango or core.item_tango_single or core.item_flask then suggestions[#suggestions+1]="у кора есть лечение"
        elseif active.item_tango then suggestions[#suggestions+1]="можно передать танго, если рядом"
        elseif backpack.item_tango then suggestions[#suggestions+1]="танго в рюкзаке"
        elseif stash.item_tango or (cargo and cargo.item_tango) then suggestions[#suggestions+1]="танго в доставке или тайнике"
        else suggestions[#suggestions+1]="проверь лечение" end
    end
    if mana_low then
        if restoring then suggestions[#suggestions+1]="мана уже восстанавливается"
        elseif core.item_clarity or core.item_enchanted_mango then suggestions[#suggestions+1]="у кора есть реген маны"
        else suggestions[#suggestions+1]="проверь реген маны у кора" end
    end
    regen.supplies=need..": "..table.concat(suggestions,"; ")
    regen.detail="Ты: "..regen_list(active).." | рюкзак: "..regen_list(backpack)
    regen.storage="Тайник: "..regen_list(stash).." | курьер: "..(cargo and regen_list(cargo) or "нет данных")
end
register_update("regen",regen_update)
local regen_end=script.OnGameEnd
function script.OnGameEnd()
    regen.status="Ожидание данных"; regen.supplies=""; regen.detail=""; regen.storage=""; regen.next_check=-math.huge
    regen_end()
end
-- Pull helper: opt-in one-shot task. The lane wave must be observed moving.
ui.pull=group:Switch("Pull helper",false)
ui.team_advice=group:Switch("Team advice (TP and supplies)",false)
ui.pull_half=group:Switch("Attempt partial pull (experimental)",false)
ui.missing_audio=group:Switch("Enemy missing sound",false)
ui.missing_until=group:Slider("Enemy missing sound until (minute)",1,20,10)
ui.lane_advisor=ui.pull -- Wave advice, camp selection and monitoring share one module.
local pull_key_ok,pull_key=pcall(function() return group:Bind("Start or cancel pull",Enum.ButtonCode.KEY_NONE) end)
if pull_key_ok then ui.pull_key=pull_key end
local deny -- Movement ownership is shared with the optional neutral attempt.
local pull={status="Назначь клавишу отвода",task=nil,samples={},next_scan=-math.huge,watch=nil}
local lane_advice={status="Ожидание данных линии",next_check=-math.huge}
local PULL_ID="support_helper_pull"
local camp_cache={entries={},next_refresh=-math.huge}
local function camp_catalog()
    local now=GameRules.GetGameTime()
    if now<camp_cache.next_refresh then return camp_cache.entries end
    camp_cache.next_refresh=now+2
    local entries={}
    for _,camp in pairs(optional(Camps and Camps.GetAll) or {}) do
        local box=optional(Camp and Camp.GetCampBox,camp)
        if box and valid_map_point(box.min) and valid_map_point(box.max) then
            entries[#entries+1]={box=box,position=Vector((box.min.x+box.max.x)/2,
                (box.min.y+box.max.y)/2,box.min.z or 0)}
        end
    end
    camp_cache.entries=entries
    return entries
end
local function pull_finish(message) pull.task=nil; pull.status=message end
local function pull_distance(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
end
local function pull_visible(unit)
    return alive(unit) and optional(Entity.IsDormant,unit)~=true and optional(NPC.IsVisible,unit)==true
end
-- Lane warnings use visible evidence only; a missing enemy is not a confirmed dive.
local lane_alert={dive=nil,enemy_pull=nil,next_check=-math.huge,candidate=nil,since=nil,hits={}}
local missing_alert={tracked={},status="Звук отсутствующих врагов выключен",next_check=-math.huge}
local function reset_missing(message)
    if next(missing_alert.tracked) then missing_alert.tracked={} end
    missing_alert.status=message
end
local function missing_alert_update()
    local now=optional(GameRules.GetDOTATime) or GameRules.GetGameTime()
    if not ui.missing_audio:Get() then return reset_missing("Сигнал выключен") end
    if now<0 or now>=ui.missing_until:Get()*60 then return reset_missing("Вне времени наблюдения") end
    if optional(GameRules.IsPaused) or now<missing_alert.next_check then return end
    missing_alert.next_check=now+0.5
    local me=Heroes.GetLocal()
    local heroes=optional(Heroes.GetAll)
    if not alive(me) or type(heroes)~="table" then return reset_missing("Ожидание данных линии") end
    local origin=Entity.GetAbsOrigin(me)
    local waves={}
    for _,unit in pairs(optional(NPCs and NPCs.GetAll) or {}) do
        if optional(NPC.IsLaneCreep,unit) and pull_visible(unit) then
            local pos=Entity.GetAbsOrigin(unit)
            if pull_distance(origin,pos)<=2400 then waves[#waves+1]=pos end
        end
    end
    local seen,missing,observed={},{},{}
    local ring=false
    for _,hero in pairs(heroes) do
        local id=optional(Entity.GetIndex,hero)
        if id and alive(hero) and not Entity.IsSameTeam(hero,me) and NPC.IsIllusion(hero)==false then
            observed[id]=true
            local record=missing_alert.tracked[id]
            if pull_visible(hero) then
                local pos=Entity.GetAbsOrigin(hero)
                local on_lane=false
                for _,wave in ipairs(waves) do
                    if pull_distance(pos,wave)<=900 and pull_distance(pos,origin)<=2400 then on_lane=true; break end
                end
                if on_lane then
                    record=record or {name=(optional(NPC.GetUnitName,hero) or "Враг"):gsub("npc_dota_hero_","")}
                    record.hidden=nil
                    record.alerted=false
                    missing_alert.tracked[id]=record
                    seen[#seen+1]=record.name
                else
                    missing_alert.tracked[id]=nil
                end
            elseif record then
                record.hidden=record.hidden or now
                if now-record.hidden>=7 then
                    missing[#missing+1]=record.name
                    if not record.alerted then ring=true; record.alerted=true end
                end
            end
        end
    end
    for id in pairs(missing_alert.tracked) do
        if not observed[id] then missing_alert.tracked[id]=nil end
    end
    if ring then
        local ok,result=pcall(Engine and Engine.PlayVol,"sounds/npc/courier/courier_acknowledge.vsnd_c",0.35)
        missing_alert.audio_failed=not ok or result==false
    end
    if #missing>0 then
        missing_alert.status="Не видно 7+ сек: "..table.concat(missing,", ")..(missing_alert.audio_failed and " (звук недоступен)" or "")
    elseif #seen>0 then
        missing_alert.status="На линии: "..table.concat(seen,", ")
    else
        missing_alert.status=next(missing_alert.tracked) and "Проверяю отсутствие" or "Жду появления врага на линии"
    end
end
register_update("enemy_missing_sound",function()
    local ok,err=pcall(missing_alert_update)
    if not ok then missing_alert.status="Ошибка проверки отсутствия: "..tostring(err) end
end)
local function pull_window(clock)
    local sec=clock%30
    local active=sec>=15 and sec<18
    local countdown=(15-sec)%30
    return active,countdown,clock>=60 and (active or countdown<=5)
end
local function lane_alert_update()
    local now=GameRules.GetGameTime()
    if not ui.pull:Get() then
        lane_alert.stay=nil; lane_alert.core=nil; lane_alert.hit_at=nil
        lane_alert.dive=nil; lane_alert.enemy_pull=nil; lane_alert.candidate=nil; lane_alert.since=nil
        lane_alert.hits={}
        return
    end
    if optional(GameRules.IsPaused) or now<lane_alert.next_check then return end
    lane_alert.next_check=now+0.3
    lane_alert.stay=nil
    lane_alert.dive=nil; lane_alert.enemy_pull=nil
    local me=Heroes.GetLocal()
    if not alive(me) then lane_alert.candidate=nil; lane_alert.since=nil; lane_alert.core=nil; lane_alert.hit_at=nil; return end
    update_roster(me,now)
    local core=chosen_carry(me)
    if not same(core,lane_alert.core) or not alive(core) then lane_alert.hit_at=nil end
    lane_alert.core=core
    local heroes=optional(Heroes.GetAll) or {}
    if alive(core) and not same(core,me) then
        local maxhp=optional(Entity.GetMaxHealth,core)
        local pos=Entity.GetAbsOrigin(core)
        local distance=pull_distance(pos,Entity.GetAbsOrigin(me))
        local possible_dive=type(maxhp)=="number" and maxhp>0 and Entity.GetHealth(core)/maxhp<=0.4 and distance<=3000
        local clock=optional(GameRules.GetDOTATime) or now
        local _,_,near_window=pull_window(clock)
        local pre_pull=pull.selection and near_window
            and (not pull.task or pull.task.phase=="wait") and distance<=1000
            and lane_alert.hit_at and now>=lane_alert.hit_at and now-lane_alert.hit_at<=3
        if possible_dive or pre_pull then
            local near_t1=false
            for _,tower in pairs(possible_dive and optional(Towers and Towers.GetAll) or {}) do
                local name=optional(NPC.GetUnitName,tower)
                if alive(tower) and Entity.IsSameTeam(tower,core) and type(name)=="string"
                    and name:find("tower1_",1,true) and pull_distance(pos,Entity.GetAbsOrigin(tower))<=1100 then
                    near_t1=true; break
                end
            end
            local enemies,defenders=0,0
            for _,hero in pairs(heroes) do
                if pull_visible(hero) and optional(NPC.IsIllusion,hero)==false
                    and pull_distance(pos,Entity.GetAbsOrigin(hero))<=1000 then
                    if Entity.IsSameTeam(hero,core) then
                        if not same(hero,core) and not same(hero,me) then defenders=defenders+1 end
                    else enemies=enemies+1 end
                end
            end
            if near_t1 and enemies>=2 and enemies>defenders+1 then
                lane_alert.dive="Возможен дайв на кора под Т1 — не уходи на отвод"
            end
            if pre_pull and enemies>=2 and defenders==0 then
                lane_alert.stay="Отложи отвод · кора бьют"
            end
        end
    end
    -- Enemy lane creeps fighting neutrals at a camp are stronger evidence than
    -- a hero merely farming it. Require two creeps and a stable observation.
    local units=pull.cached_units
    if not units or now>=pull.next_scan then units=optional(NPCs and NPCs.GetAll) or {} end
    local origin=Entity.GetAbsOrigin(me)
    local candidates={}
    for _,unit in pairs(units) do
        if pull_visible(unit) and optional(NPC.IsLaneCreep,unit)==true
            and not Entity.IsSameTeam(unit,me) and pull_distance(origin,Entity.GetAbsOrigin(unit))<=2200 then
            candidates[#candidates+1]=unit
        end
    end
    local found
    if #candidates>=2 then
        for _,entry in ipairs(camp_catalog()) do
            local box=entry.box
            if box and valid_map_point(box.min) and valid_map_point(box.max) then
                local cx,cy=(box.min.x+box.max.x)/2,(box.min.y+box.max.y)/2
                local count,fighting=0,false
                for _,creep in ipairs(candidates) do
                    local pos=Entity.GetAbsOrigin(creep)
                    if pos.x>=box.min.x-250 and pos.x<=box.max.x+250
                        and pos.y>=box.min.y-250 and pos.y<=box.max.y+250 then
                        count=count+1
                        for _,hit in ipairs(lane_alert.hits) do
                            local target=hit.target
                            if now-hit.at<=2 and same(hit.source,creep) and pull_visible(target) then
                                local tp=Entity.GetAbsOrigin(target)
                                if tp.x>=box.min.x-80 and tp.x<=box.max.x+80
                                    and tp.y>=box.min.y-80 and tp.y<=box.max.y+80 then fighting=true end
                            end
                        end
                    end
                end
                if count>=2 and fighting then
                    found=tostring(cx)..":"..tostring(cy); break
                end
            end
        end
    end
    if found~=lane_alert.candidate then lane_alert.candidate=found; lane_alert.since=now end
    if found and lane_alert.since and now-lane_alert.since>=0.9 then
        lane_alert.enemy_pull="Вражеская пачка дерётся с нейтралами — похоже на отвод"
    end
end
register_update("lane_alerts",function()
    local now=GameRules.GetGameTime()
    for i=#lane_alert.hits,1,-1 do
        if now-lane_alert.hits[i].at>2 then table.remove(lane_alert.hits,i) end
    end
    local ok,err=pcall(lane_alert_update)
    if not ok then
        lane_alert.stay=nil
        lane_alert.dive=nil; lane_alert.enemy_pull=nil; lane_alert.candidate=nil; lane_alert.since=nil
        report_error("Предупреждения линии",err)
    end
end)
local lane_damage_previous=script.OnEntityHurt
function script.OnEntityHurt(data)
    if lane_damage_previous then lane_damage_previous(data) end
    if not ui.pull:Get() or type(data)~="table" or type(data.damage)~="number" or data.damage<=0 then return end
    local source,target=data.source,data.target
    local me=Heroes.GetLocal()
    if lane_alert.core and same(target,lane_alert.core)
        and alive(me) and alive(target) and pull_visible(source)
        and optional(Entity.IsHero,source)==true and optional(NPC.IsIllusion,source)==false
        and not Entity.IsSameTeam(source,me) then
        lane_alert.hit_at=GameRules.GetGameTime()
    end
    if alive(me) and pull_visible(source) and pull_visible(target)
        and optional(NPC.IsLaneCreep,source)==true and not Entity.IsSameTeam(source,me)
        and optional(NPC.IsNeutral,target)==true and optional(NPC.IsCreep,target)==true then
        if #lane_alert.hits>=32 then table.remove(lane_alert.hits,1) end
        lane_alert.hits[#lane_alert.hits+1]={source=source,target=target,at=GameRules.GetGameTime()}
    end
end
local lane_alert_end=script.OnGameEnd
function script.OnGameEnd()
    lane_alert.stay=nil; lane_alert.core=nil; lane_alert.hit_at=nil
    lane_alert.dive=nil; lane_alert.enemy_pull=nil; lane_alert.candidate=nil; lane_alert.since=nil
    lane_alert.next_check=-math.huge
    lane_alert.hits={}
    missing_alert.tracked={}; missing_alert.status="Ожидание новой игры"; missing_alert.next_check=-math.huge
    lane_alert_end()
end
local function lane_advice_update()
    if not ui.lane_advisor:Get() then
        lane_advice.status="Подсказка выключена"
        return
    end
    local now=GameRules.GetGameTime()
    if now<lane_advice.next_check then return end
    lane_advice.next_check=now+0.5
    local me=Heroes.GetLocal()
    if not alive(me) then lane_advice.status="Герой недоступен"; return end
    local towers=optional(Towers and Towers.GetAll)
    local tower_names={npc_dota_goodguys_tower1_bot=true,npc_dota_badguys_tower1_top=true}
    local own_tower
    for _,tower in pairs(type(towers)=="table" and towers or {}) do
        if alive(tower) and tower_names[optional(NPC.GetUnitName,tower)]
            and Entity.IsSameTeam(tower,me) then own_tower=tower; break end
    end
    if not own_tower then
        lane_advice.status="Не удалось определить башню безопасной линии"
        return
    end
    local units=optional(NPCs and NPCs.GetAll)
    if type(units)~="table" then lane_advice.status="Список крипов недоступен"; return end
    local tower_pos=Entity.GetAbsOrigin(own_tower)
    local hero_pos=Entity.GetAbsOrigin(me)
    if pull_distance(hero_pos,tower_pos)>2600 then
        lane_advice.status="Ты далеко от безопасной линии"
        return
    end
    local friendlies,hostiles={},{}
    for _,unit in pairs(units) do
        if pull_visible(unit) and optional(NPC.IsLaneCreep,unit)==true then
            local pos=Entity.GetAbsOrigin(unit)
            if pull_distance(pos,hero_pos)<=1800 then
                local list=Entity.IsSameTeam(unit,me) and friendlies or hostiles
                list[#list+1]={unit=unit,pos=pos}
            end
        end
    end
    local a,b,best
    for _,friendly in ipairs(friendlies) do
        for _,hostile in ipairs(hostiles) do
            local distance=pull_distance(friendly.pos,hostile.pos)
            if distance<=900 and (not best or distance<best) then a,b,best=friendly,hostile,distance end
        end
    end
    if not a then lane_advice.status="Не вижу встречающиеся пачки — оценка недоступна"; return end
    local allied,enemy,sum_x,sum_y,count,our_hp,their_hp=0,0,0,0,0,0,0
    for side,list in ipairs({friendlies,hostiles}) do
        local anchor=side==1 and a.pos or b.pos
        for _,entry in ipairs(list) do
            if pull_distance(entry.pos,anchor)<=600 then
                local hp=Entity.GetHealth(entry.unit)
                if side==1 then allied=allied+1; our_hp=our_hp+hp else enemy=enemy+1; their_hp=their_hp+hp end
                sum_x=sum_x+entry.pos.x; sum_y=sum_y+entry.pos.y; count=count+1
            end
        end
    end
    if count<3 then lane_advice.status="Мало видимых крипов для оценки"; return end
    local distance=pull_distance({x=sum_x/count,y=sum_y/count},tower_pos)
    if distance<900 then
        lane_advice.status=("Волна у своей Т1 (%d союзных / %d вражеских): отвод обычно не нужен"):format(allied,enemy)
    elseif distance>1750 then
        lane_advice.status=("Волна далеко от своей Т1 (%d / %d): проверь безопасность кора перед отводом"):format(allied,enemy)
    elseif our_hp>their_hp*1.4 then
        lane_advice.status=("Больше здоровья у нашей пачки (%d / %d): оцени отвод"):format(allied,enemy)
    elseif their_hp>our_hp*1.4 then
        lane_advice.status=("Вражеская пачка сильнее по HP (%d / %d): проверь безопасность кора"):format(allied,enemy)
    else
        lane_advice.status=("По HP пачки близки (%d / %d): оценка приблизительная"):format(allied,enemy)
    end
end
register_update("lane_advisor",function()
    local ok,err=pcall(lane_advice_update)
    if not ok then lane_advice.status="Ошибка оценки линии: "..tostring(err) end
end)
local function issue_order(owner,id,me,kind,target,pos)
    local player=optional(Players and Players.GetLocal)
    if not valid(player) or type(Player and Player.PrepareUnitOrders)~="function" then return false end
    local position=pos or Vector(0,0,0)
    local issuer=Enum.PlayerOrderIssuer.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY
    local previous_id,previous_issuing=state.issuing_id,owner.issuing
    state.issuing_id,owner.issuing=id,true
    local ok,result=pcall(Player.PrepareUnitOrders,player,kind,target,position,nil,
        issuer,me,false,false,true,false,id)
    state.issuing_id,owner.issuing=previous_id,previous_issuing
    if not ok then error(result) end
    return result~=false
end
local function pull_order(me,kind,target,pos)
    return issue_order(pull,PULL_ID,me,kind,target,pos)
end
local function pull_abort(message,me)
    local task=pull.task
    pull.task=nil
    pull.status=message
    -- Stop only an order belonging to our active task, never a user order.
    if task and task.phase~="wait" and alive(me) and not optional(NPC.IsChannellingAbility,me)
        and not casting(me) then
        pull_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_STOP,nil,Vector(0,0,0))
    end
end
local function pull_find(me,point,units,selected_box)
    local camps=optional(Camps and Camps.GetAll)
    if type(camps)~="table" and not selected_box then return nil,"Данные лагерей недоступны" end
    local box,best=selected_box,math.huge
    for _,camp in pairs(not selected_box and camps or {}) do
        local candidate=optional(Camp and Camp.GetCampBox,camp)
        if candidate and candidate.min and candidate.max then
            local cx=(candidate.min.x+candidate.max.x)/2
            local cy=(candidate.min.y+candidate.max.y)/2
            local d=math.sqrt((cx-point.x)^2+(cy-point.y)^2)
            if d<best and d<800 then box,best=candidate,d end
        end
    end
    if not box then return nil,"Рядом с курсором не найден лагерь" end
    local watch={box=box,position=Vector((box.min.x+box.max.x)/2,(box.min.y+box.max.y)/2,
        ((box.min.z or 0)+(box.max.z or 0))/2),expires=GameRules.GetGameTime()+30,status="Проверяю лагерь"}
    local pos=Entity.GetAbsOrigin(me)
    local target,dist=nil,math.huge
    for _,unit in pairs(units) do
        if pull_visible(unit) and optional(NPC.IsNeutral,unit)==true and optional(NPC.IsCreep,unit)==true then
            local p=Entity.GetAbsOrigin(unit)
            if p.x>=box.min.x-80 and p.x<=box.max.x+80 and p.y>=box.min.y-80 and p.y<=box.max.y+80 then
                local d=pull_distance(pos,p)
                if d<dist then target,dist=unit,d end
            end
        end
    end
    if not target then return nil,"Нет видимых нейтралов в выбранном лагере",watch end
    if dist>1400 then return nil,"Подойди ближе к лагерю",watch end
    return target,nil,watch
end
local function wave_projection(sample,target,now)
    local prev=sample.previous
    local dt=prev and sample.at-prev.at or 0
    if dt<=0 or dt>=1 or now-sample.at>=0.5 or optional(NPC.IsAttacking,sample.unit)==true then return end
    local vx,vy=(sample.x-prev.x)/dt,(sample.y-prev.y)/dt
    local speed=math.sqrt(vx*vx+vy*vy)
    if speed<=100 or speed>=650 then return end
    local t=((target.x-sample.x)*vx+(target.y-sample.y)*vy)/(speed*speed)
    local x,y=sample.x+vx*t,sample.y+vy*t
    return t,math.sqrt((target.x-x)^2+(target.y-y)^2),x,y,vx,vy,speed
end
local function in_spawn_box(watch,p)
    return p and p.x>=watch.box.min.x and p.x<=watch.box.max.x
        and p.y>=watch.box.min.y and p.y<=watch.box.max.y
end
local function observe_pull_result(watch,now)
    local trial=watch.trial
    if not trial then return end
    local total,caught=0,0
    for unit,engaged in pairs(trial.wave) do
        if not pull_visible(unit) then watch.trial=nil; return end
        total=total+1
        if engaged then caught=caught+1 end
    end
    if now>=trial.until_time or caught==total then
        watch.trial=nil
        if total>0 then
            watch.result=("Ушло %d из %d"):format(caught,total)
            watch.result_until=now+3
        end
    end
end
local function observe_ally_pull(watch,now)
    local lead=watch.lead
    watch.ally_pull=nil
    if not lead then return end
    if now>lead.expires or not pull_visible(lead.neutral) or not pull_visible(lead.ally) then watch.lead=nil; return end
    local p=Entity.GetAbsOrigin(lead.neutral)
    local ally=Entity.GetAbsOrigin(lead.ally)
    if pull_distance(p,ally)>900 then watch.lead=nil; return end
    for _,sample in pairs(pull.samples) do
        if now-sample.at<0.5 and pull_distance(sample,p)<1200 and pull_distance(sample,ally)<pull_distance(sample,p)
            and pull_distance(sample,p)+100<pull_distance(sample,lead.start) then
            watch.ally_pull="Отвод уже делает союзник"; return
        end
    end
end
local function approach_time(me,u,support_radius)
    local a,b=Entity.GetAbsOrigin(me),Entity.GetAbsOrigin(u)
    local range,speed=support_radius or optional(NPC.GetAttackRange,me),optional(NPC.GetMoveSpeed,me)
    if not range or not speed or speed<=0 then return end
    if not support_radius then range=range+(optional(NPC.GetAttackRangeBonus,me) or 0) end
    if pull_distance(a,b)<=range then return 0 end
    local path=optional(GridNav and GridNav.BuildPath,a,b)
    if type(path)~="table" or #path==0 then return end
    local length=0
    for i=1,#path+(support_radius and 0 or 1) do
        local p=path[i] or b
        local segment=pull_distance(a,p)
        if pull_distance(p,b)<=range then
            local lo,hi=0,1
            for _=1,8 do
                local t=(lo+hi)/2
                if pull_distance({x=a.x+(p.x-a.x)*t,y=a.y+(p.y-a.y)*t},b)<=range then hi=t else lo=t end
            end
            return (length+segment*hi)/speed
        end
        length=length+segment;a=p
    end
end
local function tower_wave(me,units)
    local core=chosen_carry(me)
    if core then state.lane_core=core elseif valid(state.lane_core) and not alive(state.lane_core) then core=state.lane_core end
    local heroes=optional(Heroes.GetAll)
    if not core or not heroes then return end
    for _,tower in pairs(optional(Towers and Towers.GetAll) or {}) do
        if alive(tower) and Entity.IsSameTeam(tower,me) and (optional(NPC.GetUnitName,tower) or ""):find("tower1_",1,true) then
            local p=Entity.GetAbsOrigin(tower)
            if pull_distance(p,Entity.GetAbsOrigin(me))<=2200 and (not alive(core) or pull_distance(p,Entity.GetAbsOrigin(core))>1600) then
                local covered=false
                for _,h in pairs(heroes) do
                    if alive(h) and not same(h,me) and Entity.IsSameTeam(h,me) and not optional(NPC.IsIllusion,h)
                        and pull_distance(p,Entity.GetAbsOrigin(h))<=1100 then covered=true;break end
                end
                local n=0
                if not covered then
                    for _,u in pairs(units) do
                        if lane_creep(u,me) and pull_distance(p,Entity.GetAbsOrigin(u))<=700 then n=n+1 end
                        if n>=2 then return "Забери пачку под Т1" end
                    end
                end
            end
        end
    end
end
local function chain_advice(me,watch,units,last,now)
    if not watch.chain_wave or now>=watch.chain_until or Entity.GetHealth(last)>Entity.GetMaxHealth(last)*0.35 then return end
    local n=0
    for u in pairs(watch.chain_wave) do
        if pull_visible(u) and pull_distance(Entity.GetAbsOrigin(u),watch.position)<=900 then n=n+1 end
    end
    local camps=JungleCampsManager and JungleCampsManager.camps
    if n<2 or type(camps)~="table" then return end
    local small=false
    for _,c in pairs(camps) do
        if c.camp_type==0 and c.box and in_spawn_box(c,watch.position) then small=true;break end
    end
    if not small then return end
    for _,u in pairs(units) do
        if pull_visible(u) and optional(NPC.IsNeutral,u) and optional(NPC.IsCreep,u) then
            local p=Entity.GetAbsOrigin(u)
            if pull_distance(p,watch.position)<1600 then
                for _,c in pairs(camps) do
                    if c.camp_type==2 and c.box and in_spawn_box(c,p) then
                        local eta=approach_time(me,u)
                        if eta and eta<=math.min(4,watch.chain_until-now) then return "Цепляй второй кемп" end
                    end
                end
            end
        end
    end
end
local function update_camp_watch()
    local watch=pull.watch
    if not watch then return end
    if not ui.pull:Get() then pull.watch=nil; pull.selection=nil; pull.selection_box=nil; return end
    local now=GameRules.GetGameTime()
    if now>watch.expires then pull.watch=nil; return end
    if now<(watch.next_check or -math.huge) then return end
    watch.next_check=now+0.5
    watch.self_block=nil
    watch.tactical=nil
    if watch.result_until and now>=watch.result_until then watch.result=nil end
    observe_pull_result(watch,now)
    observe_ally_pull(watch,now)
    watch.forecast=nil
    watch.enemy_ward=false
    local units=pull.cached_units
    if not units or now>=pull.next_scan then units=optional(NPCs and NPCs.GetAll) end
    if type(units)~="table" then
        watch.warning=false; watch.last_time=nil; watch.cause=nil
        watch.status="Список юнитов недоступен"; return
    end
    local neutrals,blocker,ward=0,false,false
    local nearest
    local hero_inside=false
    local me=Heroes.GetLocal()
    local can_identify_team=alive(me)
    for _,unit in pairs(units) do
        if pull_visible(unit) then
            local pos=Entity.GetAbsOrigin(unit)
            local in_box=pos.x>=watch.box.min.x and pos.x<=watch.box.max.x
                and pos.y>=watch.box.min.y and pos.y<=watch.box.max.y
            if in_box then
                if optional(NPC.IsNeutral,unit)==true and optional(NPC.IsCreep,unit)==true then
                    neutrals=neutrals+1
                    if can_identify_team and (not nearest or pull_distance(pos,Entity.GetAbsOrigin(me))<
                        pull_distance(Entity.GetAbsOrigin(nearest),Entity.GetAbsOrigin(me))) then nearest=unit end
                else
                    blocker=true
                    hero_inside=hero_inside or optional(NPC.IsHero,unit)==true
                    local name=optional(NPC.GetUnitName,unit)
                    if name=="npc_dota_observer_wards" or name=="npc_dota_sentry_wards" then
                        ward=true
                        if can_identify_team and optional(Entity.IsSameTeam,unit,me)==false then watch.enemy_ward=true end
                    end
                end
            end
        end
    end
    local time=optional(GameRules.GetDOTATime)
    if time and time>=0 then
        local active,countdown,near=pull_window(time)
        if pull.selection and can_identify_team then
            if not pull.task and near then watch.tactical=tower_wave(me,units) end
            if not watch.tactical and neutrals==1 then watch.tactical=chain_advice(me,watch,units,nearest,now) end
            if not watch.tactical and nearest and not pull.task and near then
                local eta=approach_time(me,nearest)
                local remaining=active and 18-time%30 or countdown+3
                if eta and eta>remaining then watch.tactical="На этот отвод не успеваешь" end
            end
        end
        local left=60-time%60
        if pull.selection and can_identify_team and left<=3 and in_spawn_box(watch,Entity.GetAbsOrigin(me)) then
            watch.self_block=("Выйди из бокса · %d с"):format(math.ceil(left))
        end
        -- Only remember blockers observed across the minute boundary.
        if time>=60 and watch.last_time and time>=watch.last_time and time-watch.last_time<=1.5
            and math.floor(time/60)>math.floor(watch.last_time/60) then
            watch.cause=watch.blocker_before
        end
        watch.last_time=time
        watch.blocker_before=watch.enemy_ward and "вражеский вард" or ward and "вард" or hero_inside and "герой" or blocker and "юнит" or nil
        local _,_,near_window=pull_window(time)
        if neutrals>0 and near_window then
            local wave=0
            for _,sample in pairs(pull.samples) do
                local eta,offset=wave_projection(sample,watch.position,now)
                if eta and eta>0 and eta<=8 and offset>=250 and offset<=1300 then wave=wave+1 end
            end
            watch.forecast=wave==0 and "проверяю движение волны"
                or wave<3 and "вероятен частичный"
                or neutrals<2 and "слабый лагерь" or "возможен полный"
        end
    end
    if neutrals>0 then
        watch.cause=nil
        watch.status=("Лагерь занят: видно нейтралов (%d)"):format(neutrals)
        watch.warning=false
    elseif watch.cause then
        watch.status="Перед спавном в боксе: "..watch.cause
        watch.warning=true
    elseif time and time>=0 and time<60 then
        watch.status="Жди первого спавна в 1:00"
        watch.warning=false
    elseif blocker then
        watch.status=ward and "Нейтралов не видно; в спавн-боксе стоит вард"
            or "Нейтралов не видно; в спавн-боксе виден юнит"
        watch.warning=true
    else
        watch.status="Нейтралов не видно — проверь обзор и спавн-бокс"
        watch.warning=true
    end
end
register_update("camp_watch",function()
    local ok,err=pcall(update_camp_watch)
    if not ok and pull.watch then pull.watch.status="Ошибка проверки лагеря: "..tostring(err) end
end)
local function pull_update()
    if deny and deny.task then
        pull.status="Отвод ожидает завершения попытки деная"
        return
    end
    if not ui.pull:Get() then pull_abort("Выключен",Heroes.GetLocal()); return end
    local now=GameRules.GetGameTime()
    if optional(GameRules.IsPaused) then return end
    local me=Heroes.GetLocal()
    if not alive(me) then pull_finish("Герой недоступен"); return end
    local units=pull.cached_units
    if now>=pull.next_scan or not units then units=optional(NPCs and NPCs.GetAll); pull.cached_units=units end
    if type(units)~="table" then pull_abort("Список юнитов недоступен",me); return end
    if now>=pull.next_scan then
        pull.next_scan=now+0.15
        local samples={}
        for _,unit in pairs(units) do
            if pull_visible(unit) and optional(NPC.IsLaneCreep,unit)==true
                and Entity.IsSameTeam(unit,me) then
                local idx=optional(Entity.GetIndex,unit)
                if idx then
                    local p=Entity.GetAbsOrigin(unit)
                    local previous=pull.samples[idx]
                    samples[idx]={unit=unit,x=p.x,y=p.y,at=now,ranged=optional(NPC.IsRanged,unit)==true,
                        previous=previous and {x=previous.x,y=previous.y,at=previous.at} or nil}
                end
            end
        end
        pull.samples=samples
    end
    if ui.pull_key and optional(ui.pull_key.IsPressed,ui.pull_key) and not optional(Input.IsInputCaptured) then
        if pull.task then
            pull_abort("Отвод отменён",me)
            if not pull.selection then pull.watch=nil end
            return
        end
        local point=pull.selection or optional(Input.GetWorldCursorPos)
        if not point or type(point.x)~="number" or type(point.y)~="number" then pull.status="Точка курсора недоступна"; return end
        local target,reason,watch=pull_find(me,point,units,pull.selection_box)
        if not watch then pull.status=reason; return end
        pull.watch=watch
        if pull.selection then watch.expires=math.huge end
        if not target then
            pull.status=reason
            return
        end
        pull.task={target=target,phase="wait",expires=now+20,partial=ui.pull_half:Get()}
        pull.status="Ожидание подходящей пачки"
    end
    local task=pull.task
    if not task then return end
    if now>task.expires then pull_abort("Время отвода вышло",me); return end
    if not pull_visible(task.target) then pull_abort("Нейтрал потерян",me); return end
    if optional(NPC.IsChannellingAbility,me) or casting(me) then pull_finish("Отвод прерван: используется способность"); return end
    for slot=0,5 do
        local item=optional(NPC.GetItemByIndex,me,slot)
        if item and optional(Ability.IsChannelling,item) then pull_finish("Отвод прерван: используется предмет"); return end
    end
    local myhp,maxhp=Entity.GetHealth(me),Entity.GetMaxHealth(me)
    if maxhp<=0 or myhp/maxhp<0.4 then pull_abort("Отвод прерван: мало здоровья",me); return end
    local enemies=optional(Heroes.GetAll)
    if type(enemies)~="table" then pull_abort("Нет данных о героях",me); return end
    for _,hero in pairs(enemies) do
        if task.phase~="drag" and pull_visible(hero) and not Entity.IsSameTeam(hero,me) and not optional(NPC.IsIllusion,hero)
            and pull_distance(Entity.GetAbsOrigin(hero),Entity.GetAbsOrigin(me))<900 then
            pull_abort("Отвод прерван: враг рядом",me); return
        end
    end
    local targetpos=Entity.GetAbsOrigin(task.target)
    if task.phase=="wait" then
        if now<(task.next_plan or -math.huge) then return end
        task.next_plan=now+0.15
        local best,best_time,best_drag,missing_path
        for _,sample in pairs(pull.samples) do
            if not sample.ranged then
                local time,offset,px,py,vx,vy,speed=wave_projection(sample,targetpos,now)
                if time then
                    local mydist=pull_distance(Entity.GetAbsOrigin(me),targetpos)
                    local range=(optional(NPC.GetAttackRange,me) or 150)+(optional(NPC.GetAttackRangeBonus,me) or 0)
                    local attack=optional(NPC.GetAttackAnimPoint,me) or 0.4
                    local speed_attack=optional(NPC.GetAttackSpeed,me) or 1
                    local travel=0
                    if optional(NPC.IsRanged,me) then
                        local projectile=optional(NPC.GetAttackProjectileSpeed,me)
                        if type(projectile)~="number" or projectile<=0 then pull.status="Нет скорости снаряда"; return end
                        travel=mydist/projectile
                    end
                    local neutral_speed=optional(NPC.GetMoveSpeed,task.target)
                    local hero_speed=optional(NPC.GetMoveSpeed,me)
                    local move_speed=math.min(type(neutral_speed)=="number" and neutral_speed>0 and neutral_speed or 250,
                        type(hero_speed)=="number" and hero_speed>0 and hero_speed or 250)
                    local drag=offset/math.max(100,move_speed)+attack/math.max(0.2,speed_attack)+travel+0.65
                    if mydist<=range-25 and offset>=250 and offset<=1300 and time>0
                        and (not best_time or time<best_time) then
                        local ground=World and optional(World.GetGroundZ,px,py)
                        local goal=Vector(px,py,type(ground)=="number" and ground or (targetpos.z or 0))
                        local path=GridNav and optional(GridNav.BuildPath,targetpos,goal)
                        if type(path)~="table" or #path==0 then
                            missing_path=true
                            goto next_creep
                        end
                        local length,previous=0,targetpos
                        for _,waypoint in ipairs(path) do length=length+pull_distance(previous,waypoint); previous=waypoint end
                        length=length+pull_distance(previous,goal)
                        drag=length/math.max(100,move_speed)+attack/math.max(0.2,speed_attack)+travel+0.65
                        local partial_ok=false
                        if task.partial then
                            local near,total,front,ranged_near=0,0,false,false
                            for _,other in pairs(pull.samples) do
                                local last=other.previous
                                local elapsed=last and other.at-last.at or 0
                                if elapsed>0 and elapsed<1 and now-other.at<0.5 and pull_distance(other,sample)<900 then
                                    local ox=other.x+(other.x-last.x)/elapsed*drag
                                    local oy=other.y+(other.y-last.y)/elapsed*drag
                                    local d=pull_distance({x=ox,y=oy},goal)
                                    total=total+1
                                    if d<=450 then near=near+1; ranged_near=ranged_near or other.ranged end
                                    if ((ox-goal.x)*vx+(oy-goal.y)*vy)/speed>550 then front=true end
                                end
                            end
                            partial_ok=total>=3 and near>=1 and near<=2 and front and ranged_near
                        end
                        if GridNav and optional(GridNav.IsTraversable,goal)==true
                            and optional(GridNav.IsTraversableFromTo,Entity.GetAbsOrigin(me),goal)==true then
                            if not task.partial or partial_ok then best,best_time,best_drag=goal,time,drag end
                        end
                    end
                end
            end
            ::next_creep::
        end
        -- The leading melee creep defines the wave arrival. Partial mode starts
        -- later; actual creep selection still depends on aggro and terrain.
        local desired=best_drag
        if best and desired and desired>0 and (task.partial or best_time>=desired and best_time<=desired+0.5) then
            task.goal=best; task.phase="aggro"; task.aggro_at=now
            if pull_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_ATTACK_TARGET,task.target,Vector(0,0,0)) then
                pull.status="Атака нейтрала"
            else pull_finish("Команда атаки недоступна") end
        elseif missing_path and not best then pull.status="Маршрут нейтралов недоступен"
        else pull.status="Ожидание пачки и подходящего тайминга" end
    elseif task.phase=="aggro" then
        -- Move only when damage or an attack projectile confirms the hit.
        if task.confirmed then
            task.phase="move_pending"; task.drag_at=now; task.move_from=Entity.GetAbsOrigin(me)
            if pull_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_MOVE_TO_POSITION,nil,task.goal) then
                pull.status="Веду нейтралов к пачке"
                local watch=pull.watch
                if watch then
                    local wave,neutrals={},{}
                    for _,s in pairs(pull.samples) do
                        if now-s.at<0.5 and pull_distance(s,task.goal)<=1500 and pull_visible(s.unit) then wave[s.unit]=false end
                    end
                    neutrals[task.target]=true
                    for _,u in pairs(units) do
                        if pull_visible(u) and optional(NPC.IsNeutral,u) and optional(NPC.IsCreep,u)
                            and in_spawn_box(watch,Entity.GetAbsOrigin(u)) then neutrals[u]=true end
                    end
                    watch.result=nil
                    watch.trial={wave=wave,neutrals=neutrals,until_time=now+7}
                end
            else pull_abort("Не удалось отдать команду движения",me) end
        elseif now-task.aggro_at>2 then pull_abort("Удар не подтверждён — отвод отменён",me) end
    elseif task.phase=="move_pending" then
        if pull_distance(Entity.GetAbsOrigin(me),task.move_from)>10 then task.phase="drag"
        elseif now-task.drag_at>1.5 then pull_abort("Движение не подтверждено",me) end
    elseif task.phase=="drag" then
        local theft=task.intercept
        if theft and now-theft.at<=3 and pull_visible(theft.enemy) then
            local np,ep=Entity.GetAbsOrigin(task.target),Entity.GetAbsOrigin(theft.enemy)
            if pull_distance(np,task.goal)>theft.distance+100 and pull_distance(ep,task.goal)>pull_distance(np,task.goal)
                and pull_distance(ep,np)<700 then
                pull_abort("Отвод сорван · нейтралы ушли за врагом",me);return
            end
        end
        for _,sample in pairs(pull.samples) do
            local unit=sample.unit
            if optional(NPC.IsAttacking,unit)==true and Enum.TeamType then
                local facing=optional(NPC.FindFacingNPC,unit,nil,Enum.TeamType.TEAM_ENEMY,35,
                    (optional(NPC.GetAttackRange,unit) or 150)+150)
                if same(facing,task.target) then pull_abort("Пачка атакует нейтрала — отвод зацепился",me); return end
            end
        end
        if pull_distance(Entity.GetAbsOrigin(me),task.goal)<130 or now-task.drag_at>7 then
            pull_abort("Отвод завершён: проверь, зацепилась ли пачка",me)
        end
    end
end
register_update("pull",function()
    local ok,err=pcall(pull_update)
    if not ok then
        pull.issuing=false
        local message="Ошибка отвода: "..tostring(err)
        local stopped=pcall(pull_abort,message,Heroes.GetLocal())
        if not stopped then pull_finish(message) end
    end
end)
local pull_previous_order=script.OnPrepareUnitOrders
function script.OnPrepareUnitOrders(order)
    if pull.task and not pull.issuing and type(order)=="table" and order.identifier~=PULL_ID then
        local ok,is_local=pcall(local_order,order,Heroes.GetLocal())
        if ok and is_local then pull_finish("Отвод прерван командой игрока") end
    end
    return pull_previous_order(order)
end
local pull_previous_damage=script.OnEntityHurt
function script.OnEntityHurt(data)
    if pull_previous_damage then pull_previous_damage(data) end
    local watch=pull.watch
    if watch and ui.pull:Get() and data and type(data.damage)=="number" and data.damage>0 then
        local a,b=data.source,data.target
        local trial=watch.trial
        if trial and pull_visible(a) and pull_visible(b) then
            if (trial.wave[a]~=nil and trial.neutrals[b]) or (trial.wave[b]~=nil and trial.neutrals[a]) then
                trial.wave[trial.neutrals[b] and a or b]=true
                watch.chain_wave=trial.wave;watch.chain_until=GameRules.GetGameTime()+8
            end
        end
        local me=Heroes.GetLocal()
        if pull.selection and not pull.task and alive(me) and pull_visible(a) and pull_visible(b)
            and optional(Entity.IsHero,a)==true and not same(a,me) and Entity.IsSameTeam(a,me)
            and optional(NPC.IsIllusion,a)==false and optional(NPC.IsNeutral,b) and optional(NPC.IsCreep,b)
            and in_spawn_box(watch,Entity.GetAbsOrigin(b)) then
            local p=Entity.GetAbsOrigin(b)
            watch.lead={neutral=b,ally=a,start={x=p.x,y=p.y},expires=GameRules.GetGameTime()+6}
        end
        local task=pull.task
        if task and task.phase=="drag" and same(a,task.target) and pull_visible(b) and alive(me)
            and optional(Entity.IsHero,b)==true and not Entity.IsSameTeam(b,me) then
            task.intercept={enemy=b,distance=pull_distance(Entity.GetAbsOrigin(a),task.goal),at=GameRules.GetGameTime()}
        end
    end
    if pull.task and pull.task.phase=="aggro" and data and same(data.source,Heroes.GetLocal())
        and same(data.target,pull.task.target) and type(data.damage)=="number" and data.damage>0 then pull.task.confirmed=true end
end
local pull_previous_projectile=script.OnProjectile
function script.OnProjectile(data)
    if pull_previous_projectile then pull_previous_projectile(data) end
    if pull.task and pull.task.phase=="aggro" and data and same(data.source,Heroes.GetLocal())
        and same(data.target,pull.task.target) then pull.task.confirmed=true end
end
local pull_previous_end=script.OnGameEnd
function script.OnGameEnd()
    camp_cache.entries={}; camp_cache.next_refresh=-math.huge
    state.lane_core=nil
    pull.task=nil; pull.watch=nil; pull.selection=nil; pull.selection_box=nil; pull.samples={}; pull.cached_units=nil; pull.next_scan=-math.huge; pull.status="Назначь клавишу отвода"
    pull_previous_end()
end
local pull_reload_previous=script.OnPreReload
function script.OnPreReload()
    pull_abort("Отвод остановлен перед перезагрузкой",Heroes.GetLocal())
    pull_reload_previous()
end
-- Optional neutral-death attempt. This is a game action, not a guaranteed deny.
ui.neutral_deny=group:Switch("Attempt neutral deny under lethal threat",false)
ui.deny_hp=group:Slider("Neutral deny maximum HP (%)",5,40,25)
deny={task=nil,status="Выключен",next_check=-math.huge,pause_until=-math.huge,next_plan=-math.huge,hits={}}
local DENY_ID="support_neutral_deny"
local function deny_order(me,kind,target,position)
    return issue_order(deny,DENY_ID,me,kind,target,position)
end
local function deny_end(message,stop_order)
    local task=deny.task; deny.task=nil; deny.status=message
    if task and stop_order then
        local me=Heroes.GetLocal()
        if alive(me) and not optional(NPC.IsChannellingAbility,me) and not casting(me) then
            deny_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_STOP)
        end
    end
end
-- Facing alone is not an attack confirmation; both signals are required.
local function deny_attacking(unit,target)
    return optional(NPC.IsAttacking,unit)==true and same(optional(NPC.FindFacingNPC,unit,nil,
        Enum.TeamType and Enum.TeamType.TEAM_ENEMY,30,
        (optional(NPC.GetAttackRange,unit) or 150)+150),target)
end
local function deny_forecast(me,now)
    local events,dp=prediction_events(me,now)
    local hp=Entity.GetHealth(me)
    local regen=math.max(0,optional(NPC.GetHealthRegen,me) or 0)
    local damage,earliest=0,nil
    local covered,unknown={},false
    for _,hit in ipairs(events or {}) do
        local tick=modifier_tick_type(hit,dp and dp.attack_types)
        if hit.time_to_damage>=now and hit.time_to_damage<=now+3 and not hit.is_risk
            and (tick or hit.attacker and valid(hit.attacker)
                and not Entity.IsSameTeam(hit.attacker,me) and not optional(NPC.IsNeutral,hit.attacker)) then
            damage=damage+hit.damage
            if tick then
                local name=hit.modifier_name or hit.modifier
                if type(name)~="string" then name=optional(Modifier and Modifier.GetName,name) end
                if type(name)=="string" then covered[name]=true else unknown=true end
            end
            if damage>=hp+regen*(hit.time_to_damage-now) and not earliest then earliest=hit.time_to_damage end
        end
    end
    if not unknown then
        local extra=fallback_dot(me,3,now,covered)
        -- The fallback has no reliable tick phase: never race a lethal DoT.
        if extra>0 and damage+extra>=hp+regen*3 and not earliest then earliest=now end
    end
    local recent,count=0,0
    local kept={}
    for _,hit in ipairs(deny.hits) do
        if now-hit.at<=3 then
            kept[#kept+1]=hit
            if pull_visible(hit.source) and deny_attacking(hit.source,me) then
                recent=recent+hit.damage; count=count+1
            end
        end
    end
    deny.hits=kept
    -- Historical hits only contribute while their source still attacks us.
    local net_dps=recent/3-regen
    if count>=3 and recent>=hp and net_dps>0 then
        local estimate=now+hp/net_dps
        earliest=earliest and math.min(earliest,estimate) or estimate
    end
    return earliest~=nil,earliest
end
local function deny_route_safe(me,point,path)
    local origin=Entity.GetAbsOrigin(me)
    local heroes=optional(Heroes and Heroes.GetAll)
    if type(heroes)~="table" then return false end
    local enemies={}
    for _,hero in pairs(heroes) do
        if pull_visible(hero) and not Entity.IsSameTeam(hero,me) and not optional(NPC.IsIllusion,hero) then
            local position=Entity.GetAbsOrigin(hero)
            enemies[#enemies+1]={position=position,minimum=math.min(650,pull_distance(origin,position)-75)}
        end
    end
    local previous=origin
    for _,goal in ipairs(path or {point}) do
        local steps=math.max(1,math.ceil(pull_distance(previous,goal)/100))
        for i=1,steps do
            local t=i/steps
            local sample=Vector(previous.x+(goal.x-previous.x)*t,previous.y+(goal.y-previous.y)*t,previous.z)
            for _,enemy in ipairs(enemies) do
                if pull_distance(sample,enemy.position)<enemy.minimum then return false end
            end
        end
        previous=goal
    end
    return true
end
local function deny_attack_delay(me,unit)
    local interval=optional(NPC.GetSecondsPerAttack,me,false)
    if type(interval)~="number" or interval<=0 then return nil end
    local delay=interval+math.max(0,optional(NPC.GetTimeToFace,me,unit) or 0.5)
    if optional(NPC.IsRanged,me) then
        local speed=optional(NPC.GetAttackProjectileSpeed,me)
        if type(speed)~="number" or speed<=0 then return nil end
        delay=delay+pull_distance(Entity.GetAbsOrigin(me),Entity.GetAbsOrigin(unit))/speed
    end
    return delay
end
local function deny_duration(me,unit,arrival,aggro)
    local interval=optional(NPC.GetSecondsPerAttack,unit,false)
    local damage=attack_damage(unit,me)
    if type(interval)~="number" or interval<=0 or type(damage)~="number" or damage<=0 then return nil end
    local regen=math.max(0,optional(NPC.GetHealthRegen,me) or 0)
    if damage<=regen*interval then return nil end
    -- Include regeneration, unknown attack phase and projectile travel.
    local attack=0
    if aggro then
        attack=deny_attack_delay(me,unit)
        if not attack then return nil end
    end
    local travel=0
    if optional(NPC.IsRanged,unit) then
        local speed=optional(NPC.GetAttackProjectileSpeed,unit)
        if type(speed)~="number" or speed<=0 then return nil end
        travel=pull_distance(Entity.GetAbsOrigin(me),Entity.GetAbsOrigin(unit))/speed
    end
    local lead=arrival+(aggro and 0.6+attack or 0)+interval+travel
    local hp=Entity.GetHealth(me)+regen*lead
    local hits=math.max(1,math.ceil((hp-regen*interval)/(damage-regen*interval)))
    return lead+(hits-1)*interval
end
local function deny_plan(me,deadline,now)
    local units=optional(NPCs and NPCs.GetAll)
    local speed=optional(NPC.GetMoveSpeed,me)
    if type(units)~="table" or type(speed)~="number" or speed<=0 then return nil end
    local origin=Entity.GetAbsOrigin(me)
    local best,bestscore
    for _,unit in ipairs(units) do
        if pull_visible(unit) and optional(NPC.IsNeutral,unit)==true and optional(NPC.IsCreep,unit)==true
            and optional(NPC.IsWaitingToSpawn,unit)~=true and not optional(NPC.IsAncient,unit) then
            local position=Entity.GetAbsOrigin(unit)
            if pull_distance(origin,position)<=1400 then
                local path=GridNav and optional(GridNav.BuildPath,origin,position)
                if type(path)=="table" and #path>0 then
                    local length,previous=0,origin
                    for _,point in ipairs(path) do length=length+pull_distance(previous,point); previous=point end
                    length=length+pull_distance(previous,position)
                    local route={}
                    for _,point in ipairs(path) do route[#route+1]=point end
                    route[#route+1]=position
                    local arrival=length/speed
                    local duration=deny_duration(me,unit,arrival,true)
                    local own_damage=attack_damage(me,unit)
                    if duration and type(own_damage)=="number" and own_damage*1.2<Entity.GetHealth(unit)
                        and arrival<=4 and deadline and now+duration+0.4<deadline
                        and deny_route_safe(me,position,route) and (not bestscore or duration<bestscore) then
                        bestscore=duration; best={target=unit,phase="approach",expires=now+math.min(10,duration+2),
                            next_order=now,arrival=arrival,checked_at=now}
                    end
                end
            end
        end
    end
    return best
end
local function deny_update()
    local me=Heroes.GetLocal()
    if not ui.neutral_deny:Get() then deny_end("Выключен",true); return end
    local now=GameRules.GetGameTime()
    if optional(GameRules.IsPaused) then return end
    if now<deny.next_check then return end
    deny.next_check=now+0.15
    if not alive(me) then deny_end("Герой мёртв / недоступен",false); return end
    if now<deny.pause_until then return end
    if optional(NPC.HasAegis,me) then deny_end("Есть воскрешение",true); return end
    if optional(NPC.IsChannellingAbility,me) or casting(me) then
        deny_end("Есть воскрешение или используется способность",false); return
    end
    for slot=0,5 do
        local item=optional(NPC.GetItemByIndex,me,slot)
        if item and optional(Ability.IsChannelling,item) then deny_end("Используется предмет",false); return end
    end
    for _,modifier in ipairs({"modifier_dazzle_shallow_grave","modifier_abaddon_borrowed_time","modifier_oracle_false_promise_timer",
        "modifier_winter_wyvern_winters_curse","modifier_necrolyte_reapers_scythe"}) do
        if optional(NPC.HasModifier,me,modifier) then deny_end("На герое защитный эффект",true); return end
    end
    local maximum=Entity.GetMaxHealth(me)
    if maximum<=0 or Entity.GetHealth(me)>maximum*ui.deny_hp:Get()/100 then
        deny_end("HP выше порога — попытка не нужна",true); return
    end
    local threat,deadline=deny_forecast(me,now)
    if not threat then
        if deny.task then
            deny.task.safe_since=deny.task.safe_since or now
            if now-deny.task.safe_since>=0.45 then deny_end("Угроза прошла — отмена",true) end
        else deny.status="Нет подтверждённой угрозы" end
        return
    end
    if deny.task then deny.task.safe_since=nil end
    if not deny.task then
        if now<deny.next_plan then return end
        deny.next_plan=now+1
        local task=deny_plan(me,deadline,now)
        if not task then deny.status="Не успеваю до доступного нейтрала"; return end
        if pull.task then pull_abort("Отвод прерван попыткой деная",me) end
        deny.task=task; deny.status="Иду к нейтралу"
    end
    local task=deny.task
    if now>task.expires or not pull_visible(task.target) then
        deny_end("Попытка завершена: время вышло или нейтрал потерян",true); deny.pause_until=now+8; return
    end
    local origin=Entity.GetAbsOrigin(me)
    local target_position=Entity.GetAbsOrigin(task.target)
    local speed=optional(NPC.GetMoveSpeed,me)
    if type(speed)~="number" or speed<=0 then deny_end("Движение недоступно",true); return end
    local remaining=deny_duration(me,task.target,pull_distance(origin,target_position)/speed,task.phase~="wait")
    if not remaining or not deadline or now+remaining+0.4>=deadline then
        deny_end("Нейтрал не успеет — отмена",true); deny.pause_until=now+2; return
    end
    if task.pending_move then
        if pull_distance(origin,task.pending_move.origin)>10 then task.pending_move=nil
        elseif now-task.pending_move.at>1.25 then
            deny_end("Движение не подтверждено",true); deny.pause_until=now+2; return
        end
    end
    if task.phase=="approach" then
        local range=(optional(NPC.GetAttackRange,me) or 150)+(optional(NPC.GetAttackRangeBonus,me) or 0)
        if pull_distance(Entity.GetAbsOrigin(me),Entity.GetAbsOrigin(task.target))<=math.max(100,range-25) then
            task.phase="aggro"; task.at=now
            if not deny_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_ATTACK_TARGET,task.target) then
                deny_end("Команда атаки отклонена",false); deny.pause_until=now+2; return
            end
            deny.status="Пытаюсь привлечь нейтрала"
        elseif now>=task.next_order and not task.pending_move then
            task.next_order=now+0.8
            local path=GridNav and optional(GridNav.BuildPath,origin,target_position)
            if type(path)~="table" or #path==0 or not deny_route_safe(me,target_position,path) then
                deny_end("Маршрут стал опасным",true); deny.pause_until=now+2; return
            end
            if not deny_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_MOVE_TO_POSITION,nil,target_position) then
                deny_end("Команда движения отклонена",false); deny.pause_until=now+2; return
            end
            task.pending_move={origin=origin,at=now}
        end
    elseif task.phase=="aggro" then
        local responding=task.confirmed or deny_attacking(task.target,me)
        if (task.own_hit or responding) and not task.attack_stopped then
            if not deny_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_STOP) then
                task.stop_failures=(task.stop_failures or 0)+1
                deny.status="Команда остановки отклонена"
                if task.stop_failures>=2 then
                    deny_end("Денай отменён: не удалось остановить атаку",false)
                    deny.pause_until=now+8
                end
                return
            end
            task.attack_stopped=true
        end
        if responding then
            task.phase="wait"; task.last_response=now
            -- Only prefer cover within neutral reach; never claim enemy vision
            -- at an arbitrary point is known.
            local origin=Entity.GetAbsOrigin(task.target)
            local cover,cover_score
            for i=0,7 do
                local angle=i*math.pi/4
                local point=Vector(origin.x+math.cos(angle)*160,origin.y+math.sin(angle)*160,origin.z)
                local trees=Trees and optional(Trees.InRadius,point,220,true)
                if type(trees)=="table" and #trees>0 and GridNav
                    and optional(GridNav.IsTraversable,point)==true
                    and optional(GridNav.IsTraversableFromTo,Entity.GetAbsOrigin(me),point)==true
                    and deny_route_safe(me,point) and pull_distance(Entity.GetAbsOrigin(me),point)/speed<0.4 then
                    local closest=2000
                    for _,hero in ipairs(optional(Heroes.GetAll) or {}) do
                        if pull_visible(hero) and not Entity.IsSameTeam(hero,me) then
                            closest=math.min(closest,pull_distance(point,Entity.GetAbsOrigin(hero)))
                        end
                    end
                    local score=closest+#trees*10
                    if not cover_score or score>cover_score then cover,cover_score=point,score end
                end
            end
            if cover then
                if not deny_order(me,Enum.UnitOrder.DOTA_UNIT_ORDER_MOVE_TO_POSITION,nil,cover) then
                    deny_end("Укрытие недоступно",true); return
                end
                task.pending_move={origin=Entity.GetAbsOrigin(me),at=now}
            end
            deny.status="Жду нейтрала; скрытость не гарантирована"
        elseif now-task.at>1.5 then deny_end("Нейтрал не ответил — отмена",true); deny.pause_until=now+8 end
    elseif task.phase=="wait" then
        if deny_attacking(task.target,me) then task.last_response=now end
        local response_window=math.max(1.25,(optional(NPC.GetSecondsPerAttack,task.target,false) or 1)*1.5)
        if now-(task.last_response or now)>response_window then
            deny_end("Нейтрал перестал атаковать — отмена",true); deny.pause_until=now+2; return
        end
        local seen=optional(NPC.IsVisibleToEnemies,me)
        deny.status=seen==true and "Жду нейтрала; герой видим врагам"
            or seen==false and "Жду нейтрала; по API герой сейчас вне обзора"
            or "Жду нейтрала; вражеский обзор неизвестен"
    end
end
register_update("neutral_deny",function()
    local ok,err=pcall(deny_update)
    if not ok then deny.issuing=false; pcall(deny_end,"Ошибка деная: "..tostring(err),true); deny.task=nil end
end)
local deny_damage_previous=script.OnEntityHurt
function script.OnEntityHurt(data)
    if deny_damage_previous then deny_damage_previous(data) end
    local me=Heroes.GetLocal()
    if type(data)~="table" then return end
    if same(data.target,me) and type(data.damage)=="number" and data.damage>0 then
        if valid(data.source) and not Entity.IsSameTeam(data.source,me) and not optional(NPC.IsNeutral,data.source) then
            if #deny.hits>=30 then table.remove(deny.hits,1) end
            deny.hits[#deny.hits+1]={at=GameRules.GetGameTime(),damage=data.damage,source=data.source}
        end
        if deny.task and same(data.source,deny.task.target) then
            deny.task.confirmed=true; deny.task.last_response=GameRules.GetGameTime()
        end
    elseif deny.task and same(data.source,me) and same(data.target,deny.task.target)
        and type(data.damage)=="number" and data.damage>0 then
        deny.task.own_hit=true
    end
end
local deny_projectile_previous=script.OnProjectile
function script.OnProjectile(data)
    if deny_projectile_previous then deny_projectile_previous(data) end
    if deny.task and type(data)=="table" and same(data.source,Heroes.GetLocal())
        and same(data.target,deny.task.target) then deny.task.own_hit=true end
end
local deny_order_previous=script.OnPrepareUnitOrders
function script.OnPrepareUnitOrders(order)
    if deny.task and not deny.issuing and type(order)=="table" and order.identifier~=DENY_ID then
        local ok,islocal=pcall(local_order,order,Heroes.GetLocal())
        if ok and islocal then deny_end("Отменено твоей командой",false); deny.pause_until=GameRules.GetGameTime()+8 end
    end
    return deny_order_previous(order)
end
local deny_game_end=script.OnGameEnd
function script.OnGameEnd()
    deny.task=nil; deny.hits={}; deny.pause_until=-math.huge; deny.next_check=-math.huge; deny.next_plan=-math.huge
    deny_game_end()
end
local deny_reload_previous=script.OnPreReload
function script.OnPreReload()
    deny_end("Скрипт перезагружен",true)
    deny_reload_previous()
end
-- Optional presentation adapter. All game logic remains independent of the SDK.
ui.island=group:Switch("Compact support island",true)
ui.island:ToolTip("Compact support status, ward warnings and pull progress.")
local island={sdk=nil,widget=nil,activity=nil,task=nil,dismissed=nil,next_tick=-math.huge,
    next_camp_alert=-math.huge,next_start=-math.huge,status="Островок не найден",
    hint_text=nil,marker_text=nil}
local function island_method(handle,name,...)
    if not handle then return false end
    local args=table.pack(...)
    return pcall(function()
        local fn=handle[name]
        if type(fn)~="function" then return false end
        return fn(handle,table.unpack(args,1,args.n))
    end)
end
local function island_cleanup()
    island_method(island.activity,"End")
    island_method(island.widget,"Remove")
    island.activity=nil; island.widget=nil; island.task=nil; island.dismissed=nil
    island.widget_text=nil; island.activity_text=nil
end
local team_hint={next_check=0}
local function team_advice(me,now)
    if not ui.team_advice:Get() or not alive(me) then
        team_hint.next_check=0; team_hint.tp=nil; team_hint.stock=nil
        return
    end
    if now<team_hint.next_check then return team_hint.tp,team_hint.stock end
    team_hint.next_check=now+1
    team_hint.tp=nil; team_hint.stock=nil
    local items={}
    for slot=0,15 do
        local item=optional(NPC.GetItemByIndex,me,slot)
        local name=item and optional(Ability.GetName,item)
        if name then items[name]=item end
    end
    local pos=Entity.GetAbsOrigin(me)
    update_roster(me,GameRules.GetGameTime())
    local core=chosen_carry(me)
    local cp=alive(core) and Entity.GetAbsOrigin(core)
    local threatened,invis,grouped=false,false,0
    for _,h in pairs(optional(Heroes.GetAll) or {}) do
        if pull_visible(h) and not optional(NPC.IsIllusion,h) then
            local hp=Entity.GetAbsOrigin(h)
            if Entity.IsSameTeam(me,h) then
                if not same(h,me) and pull_distance(pos,hp)<850 then grouped=grouped+1 end
            else
                threatened=threatened or cp and pull_distance(cp,hp)<800
                local name=optional(NPC.GetUnitName,h)
                if pull_distance(pos,hp)<2200 and (name=="npc_dota_hero_riki" or name=="npc_dota_hero_clinkz"
                    or name=="npc_dota_hero_bounty_hunter" or name=="npc_dota_hero_weaver") then invis=true end
            end
        end
    end
    local tp=items.item_tpscroll
    if threatened and cp and pull_distance(pos,cp)>2200 and Entity.GetHealth(core)<Entity.GetMaxHealth(core)*0.45 then
        for _,tower in pairs(optional(Towers and Towers.GetAll) or {}) do
            if alive(tower) and Entity.IsSameTeam(me,tower) and pull_distance(cp,Entity.GetAbsOrigin(tower))<900 then
                if tp and optional(Ability.IsReady,tp) and optional(Ability.IsCastable,tp,optional(NPC.GetMana,me)) then
                    team_hint.tp="Кор под башней — можно помочь через TP"
                elseif not tp then team_hint.stock="Для помощи кору нужен TP" end
                break
            end
        end
    end
    local dispenser=items.item_ward_dispenser
    local sentries=0
    if dispenser then
        local toggle=optional(Ability.GetToggleState,dispenser)
        sentries=nil
        if type(toggle)=="boolean" and Item then
            if toggle then sentries=optional(Item.GetSecondaryCharges,dispenser)
            else sentries=optional(Item.GetCurrentCharges,dispenser) end
        end
    end
    team_hint.ward_stock=nil
    if not team_hint.stock then
        if pull.watch and pull.watch.enemy_ward and not items.item_ward_sentry and sentries==0 then
            team_hint.stock="В боксе вражеский вард — возьми сентри"
            team_hint.ward_stock=true
        elseif invis and not items.item_dust then team_hint.stock="Рядом герой с инвизом — нужен Dust"
        elseif grouped>=3 and not items.item_smoke_of_deceit then team_hint.stock="Команда собралась — пригодится Smoke" end
    end
    return team_hint.tp,team_hint.stock
end
-- Post-lane map advice. Store only visible enemy positions and recent allied actions.
local map_plan={status="Ожидание",seen={},previous={},actions={},hits={},tower_health={},sieges={},building_hits={}}
ui.map_plan=group:Switch("Post-lane map plan",false)
do
    local lanes={top="топ",mid="мид",bot="бот"}
    local fight_effects={
        modifier_sven_gods_strength={"God’s Strength","Оставь Свену первый удар, прикрой подход сбоку","Разойдитесь с кором, чтобы Свен не бил обоих",89},
        modifier_ursa_enrage={"Enrage","Подготовь контроль к концу ярости Урсы","Растяни драку, пока Урса под Enrage",89},
        modifier_troll_warlord_battle_trance={"Battle Trance","Подготовь сейв к концу транса","Уводи союзников от цели Тролля",89},
        modifier_juggernaut_blade_fury={"Blade Fury","Подстрахуй выход Джаггернаута из вращения","Отойди от вращения, сохрани дистанцию",89},
        modifier_life_stealer_rage={"Rage","Прикрой отход Найкса после Rage","Придержи контроль без пробития Rage",89},
        modifier_abaddon_borrowed_time={"Borrowed Time","Пока Абаддон впереди, прикрой второго союзника","Переключите урон с Абаддона на другую цель",94},
        modifier_dazzle_shallow_grave={"Shallow Grave","Готовь лечение или путь отхода для цели Grave","Придержи добивающий удар до конца Grave",94},
        modifier_oracle_false_promise_timer={"False Promise","Помоги лечением цели False Promise","Проверь, кого ещё можно выключить рядом с целью Oracle",94},
        modifier_omninight_guardian_angel={"Guardian Angel","Прикрой защищённого союзника от магического урона","Перенеси физический урон с защищённой цели",89},
        modifier_winter_wyvern_cold_embrace={"Cold Embrace","Прикрой неподвижного союзника от заклинаний","Сохрани физический урон до конца Cold Embrace",94},
        modifier_ursa_overpower={"Overpower","Удержи цель рядом с Урсой для серии атак","Разорви дистанцию, пока у Урсы заряды Overpower",89},
        modifier_terrorblade_metamorphosis={"Metamorphosis","Держись за Террорблейдом, прикрой его фланг","Не стой перед Террорблейдом в открытой линии",89},
        modifier_dragon_knight_dragon_form={"Elder Dragon Form","Поддержи давление за спиной дракона","Прикрой отход от дальних атак дракона",89},
        modifier_lycan_shapeshift={"Shapeshift","Следи за тылом, пока Ликан обходит противника","Вернись поближе к союзнику с контролем",89},
        modifier_alchemist_chemical_rage={"Chemical Rage","Дай Алхимику вести затяжную драку","Избегай долгого размена с Алхимиком",89},
        modifier_death_prophet_exorcism={"Exorcism","Прикрой Death Prophet, пока духи наносят урон","Уведи драку подальше от духов",89},
        modifier_razor_eye_of_the_storm={"Eye of the Storm","Держи противников рядом с союзным Рейзором","Разорви дистанцию с Рейзором",89},
        modifier_leshrac_pulse_nova={"Pulse Nova","Прикрой Лешрака, пока он держится рядом с врагом","Выйди из зоны Pulse Nova",89},
        modifier_dark_seer_ion_shell={"Ion Shell","Помоги носителю щита удержать ближнюю дистанцию","Держись подальше от носителя Ion Shell",89},
        modifier_ember_spirit_flame_guard={"Flame Guard","Поддержи Эмбера из второй линии","Разойдись с союзником от горящего Эмбера",89},
        modifier_windrunner_windrun={"Windrun","Прикрой Виндраннер от заклинаний","Придержи обычные атаки без точности",89},
        modifier_pugna_decrepify={"Decrepify","Прикрой эфирного союзника от магии","Перейди на заклинания против эфирной цели",89},
        modifier_lich_frost_shield={"Frost Shield","Играй за союзником со щитом Лича","Отойди от пульсаций Frost Shield",89},
        modifier_legion_commander_press_the_attack={"Press the Attack","Поддержи союзника после снятия контроля","Дай новый контроль после очищения",89},
        modifier_bloodseeker_bloodrage={"Bloodrage","Прикрой усиленного союзника, пока он атакует","Не дай усиленному герою бить твоего кора",89},
        modifier_bane_fiends_grip={"Fiend’s Grip","Найди Бейна и прерви удержание союзника","Прикрой союзного Бейна от сбивания канала",94},
        modifier_bane_nightmare={"Nightmare","Прикрой спящего союзника с безопасной позиции","Оставь спящую цель для продолжения контроля",92},
        modifier_riki_smoke_screen={"Smoke Screen","Помоги союзнику выйти из дыма Рики","Держи противника в союзном дыме",92},
        modifier_disruptor_thunder_strike={"Thunder Strike","Отойди от союзника с Thunder Strike","Следи за перемещением цели Thunder Strike",92},
        modifier_disruptor_static_storm={"Static Storm","Прикрой выход союзника из Static Storm","Удержи противника внутри Static Storm",92},
        modifier_tidehunter_ravage={"Ravage","Прикрой оглушённого союзника после Ravage","Подготовь продолжение контроля после Ravage",92},
        modifier_magnataur_reverse_polarity_stun={"Reverse Polarity","Отойди от стянутых союзников и прикрой их","Добавь урон по стянутым врагам",92},
        modifier_slardar_amplify_damage={"Corrosive Haze","Прикрой отмеченного кора от физических атак","Помоги сфокусировать отмеченного врага",92},
        modifier_bounty_hunter_track={"Track","Не веди помеченного союзника к скрытой группе","Держи контакт с видимой целью Track",94},
        modifier_bloodseeker_rupture={"Rupture","Прикрой союзника на месте под Rupture","Отрежь помощь неподвижной цели Rupture",94},
        modifier_doom_bringer_doom={"Doom","Прикрой отход союзника под Doom","Перекрой путь помощи цели под Doom",92},
        modifier_silencer_global_silence={"Global Silence","Прикрой союзника предметами во время сайленса","Используй окно тишины для входа союзного кора",92},
        modifier_silencer_last_word={"Last Word","Прикрой союзника на время Last Word","Подготовь продолжение после Last Word",92},
        modifier_skywrath_mage_ancient_seal={"Ancient Seal","Прикрой союзника от магического прокаста","Дай магический урон в цель под печатью",92},
        modifier_crystal_maiden_frostbite={"Frostbite","Останься рядом с обездвиженным союзником","Держи дистанцию и бей цель под Frostbite",92},
        modifier_treant_overgrowth={"Overgrowth","Прикрой союзнику выход из корней","Помоги кору добраться до цели в корнях",92},
        modifier_naga_siren_ensnare={"Ensnare","Защити союзника, пока он в сетке","Сохрани следующий контроль до конца сетки",92},
        modifier_rod_of_atos_debuff={"Rod of Atos","Прикрой союзника, зафиксированного Atos","Подведи кора к цели под Atos",92},
        modifier_orchid_malevolence_debuff={"Orchid","Подготовь сейв на союзника под Orchid","Продолжи фокус, пока цель под Orchid",92},
        modifier_bloodthorn_debuff={"Bloodthorn","Сбей темп атак по цели под Bloodthorn","Помоги кору атаковать цель под Bloodthorn",92},
        modifier_heavens_halberd_debuff={"Heaven’s Halberd","Прикрой разоружённого кора","Держи позицию, пока враг разоружён",92},
        modifier_item_nullifier_mute={"Nullifier","Помоги союзнику позицией и контролем преследователя","Поддержи фокус цели под Nullifier",92},
        modifier_item_spirit_vessel_damage={"Spirit Vessel","Прикрой отход союзника под Vessel","Продолжи давление, пока лечение врага ослаблено",92},
        modifier_ice_blast={"Ice Blast","Уведи просевшего союзника из-под урона","Сфокусируй просевшего врага под Ice Blast",94},
        modifier_shadow_demon_disruption={"Disruption","Прикрой точку возвращения союзника","Подготовь контроль к выходу врага из Disruption",94},
    }
    local function clear(message)
        map_plan.task=nil;map_plan.status=message;map_plan.last_time=nil;map_plan.sieges={};map_plan.building_hits={};map_plan.pit_exit=nil;map_plan.highground=nil
        map_plan.seen={};map_plan.previous={};map_plan.actions={};map_plan.hits={};map_plan.tower_health={};map_plan.staging=nil;map_plan.movement=nil;map_plan.retreat=nil;map_plan.dead_enemies=nil;map_plan.advantage=nil;map_plan.return_until=nil;map_plan.next_tick=nil
    end
    local function finite(value)
        return type(value)=="number" and value>-math.huge and value<math.huge
    end
    local function real_hero(h)
        return optional(Entity.IsHero,h)==true and optional(NPC.IsIllusion,h)==false and not optional(NPC.IsMeepoClone,h)
    end
    local function ready_ultimate(hero)
        for i=0,23 do
            local a=optional(NPC.GetAbilityByIndex,hero,i)
            if a and optional(Ability.IsUltimate,a) and optional(Ability.IsPassive,a)==false
                and optional(Ability.IsReady,a) and optional(Ability.IsCastable,a,optional(NPC.GetMana,hero)) then return true end
        end
        return false
    end
    local function read_inventory(hero)
        local slots={}
        for _,slot in ipairs({0,1,2,3,4,5,15}) do
            local item=optional(NPC.GetItemByIndex,hero,slot)
            if item then
                local name=optional(Ability.GetName,item)
                if name then slots[#slots+1]={slot=slot,item=item,name=name} end
            end
        end
        return slots
    end
    local function has_observer(slots)
        for _,entry in ipairs(slots) do
            local item,name=entry.item,entry.name
            if entry.slot<=5 and (name=="item_ward_observer" or name=="item_ward_dispenser") then
                local charges=optional(Item and Item.GetCurrentCharges,item)
                if name=="item_ward_dispenser" then
                    local mode=optional(Ability.GetToggleState,item)
                    if mode==false then charges=optional(Item and Item.GetSecondaryCharges,item)
                    elseif mode~=true then charges=nil end
                end
                if type(charges)=="number" and charges>0 and optional(Ability.IsReady,item) then return true end
            end
        end
        return false
    end
    local function ground_height(pos)
        local z=optional(World and World.GetGroundZ,pos.x,pos.y)
        if type(z)=="number" and z>-math.huge and z<math.huge then return z end
    end
    local previous_damage=script.OnEntityHurt
    function script.OnEntityHurt(data)
        if previous_damage then previous_damage(data) end
        if not ui.map_plan:Get() or type(data)~="table" or not finite(data.damage) or data.damage<=0 then return end
        local now=optional(GameRules.GetGameTime)
        local clock=optional(GameRules.GetDOTATime) or now
        if not finite(now) or not finite(clock) or clock<600 or optional(GameRules.IsPaused) then return end
        local a,b=data.source,data.target
        local me=Heroes.GetLocal()
        if not alive(me) or not pull_visible(a) or not valid(b) then return end
        if Entity.IsSameTeam(b,me) and not Entity.IsSameTeam(a,me) and alive(b) then
            local name=optional(NPC.GetUnitName,b) or ""
            local lane=name:match("_rax_(%a+)$")
            if name:find("_fort$") or name:find("_tower[34]") or lanes[lane] then
                map_plan.building_hits[b]={at=now,lane=lanes[lane],name=name}
            end
        end
        if not real_hero(a) then return end
        if not Entity.IsSameTeam(a,me) then
            if Entity.IsSameTeam(b,me) and real_hero(b) and alive(b) then
                map_plan.hits[b]={enemy=a,at=now}
            end
            return
        end
        if Entity.IsSameTeam(b,me) then return end
        local name=optional(NPC.GetUnitName,b)
        local kind=name=="npc_dota_roshan" and "roshan" or optional(NPC.IsNeutral,b) and "farm"
            or optional(NPC.IsLaneCreep,b) and "farm" or name and name:find("_tower",1,true) and "push"
        if kind then
            local distance
            if kind~="farm" and pull_visible(b) then
                distance=pull_distance(Entity.GetAbsOrigin(a),Entity.GetAbsOrigin(b))
            end
            if kind=="push" and not Entity.IsSameTeam(b,me) then
                local tier,lane=name:match("tower([12])_([%a]+)$")
                if lanes[lane] then
                    map_plan.sieges[lane]={tower=b,next_tier=tonumber(tier)+1,hit_at=now}
                end
            end
            if kind=="roshan" then map_plan.pit_exit=nil end
            map_plan.actions[a]={kind=kind,target=b,at=now,distance=distance}
        end
    end
    -- Two consecutive HP drops distinguish sustained pressure from a single burst.
    local function collapsing(tower,now)
        local hp=optional(Entity.GetHealth,tower)
        local last=map_plan.tower_health[tower]
        if type(hp)~="number" or hp<=0 then map_plan.tower_health[tower]=nil;return false end
        local rate
        if last and now>last.at and now-last.at<=2 and hp<last.hp then
            rate=(last.hp-hp)/(now-last.at)
        end
        map_plan.tower_health[tower]={hp=hp,at=now,rate=rate}
        return rate and last.rate and hp/math.min(rate,last.rate)<3
    end
    local function update()
        if not ui.map_plan:Get() then
            if map_plan.status~="Выключен" then clear("Выключен") end
            return
        end
        local now=optional(GameRules.GetGameTime)
        if not finite(now) then clear("Ожидание игрового времени");return end
        if map_plan.last_time and now<map_plan.last_time then clear("Ожидание") end
        map_plan.last_time=now
        if optional(GameRules.IsPaused) or now<(map_plan.next_tick or -math.huge) then return end
        map_plan.next_tick=now+0.75
        local clock=optional(GameRules.GetDOTATime) or now
        local me=Heroes.GetLocal()
        if not finite(clock) then clear("Ожидание игрового времени");return end
        if clock<600 or not alive(me) then
            local status=clock<600 and "Начнёт давать советы с 10:00" or "До возрождения"
            if map_plan.status~=status then clear(status) end
            map_plan.next_tick=now+0.75;map_plan.last_time=now
            return
        end
        local heroes=optional(Heroes.GetAll)
        local units=optional(NPCs and NPCs.GetAll)
        local towers=optional(Towers and Towers.GetAll)
        if type(heroes)~="table" or type(units)~="table" or type(towers)~="table" then
            clear("Ожидание данных карты");return
        end
        update_roster(me,now)
        local carry=chosen_carry(me)
        local origin=Entity.GetAbsOrigin(me)
        local allies,enemies,waves,positions={},{},{},{}
        local combatants={}
        -- Cache only for this snapshot so moving an item or using it is seen next tick.
        local inventories,ultimates={},{}
        local function inventory(hero)
            if not inventories[hero] then inventories[hero]=read_inventory(hero) end
            return inventories[hero]
        end
        local function usable_item(hero,name)
            for _,entry in ipairs(inventory(hero)) do
                if entry.name==name and optional(Ability.IsReady,entry.item)
                    and optional(Ability.IsCastable,entry.item,optional(NPC.GetMana,hero)) then return true end
            end
            return false
        end
        local function ultimate_ready(hero)
            if ultimates[hero]==nil then ultimates[hero]=ready_ultimate(hero) end
            return ultimates[hero]
        end
        local candidates={}
        local role=optional(NPC.GetUnitName,me)
        local function offer(key,score,label,reason,at_goal)
            candidates[#candidates+1]={key=key,score=score,label=label,reason=reason,at_goal=at_goal}
        end
        local function reached(key,position,radius)
            local previous=map_plan.task
            local margin=previous and previous.key==key and previous.at_goal and 200 or 0
            return pull_distance(origin,position)<=radius+margin
        end
        local function near(list,p,r)
            local n=0
            for _,q in ipairs(list) do if pull_distance(q,p)<=r then n=n+1 end end
            return n
        end
        local observers,enemy_observers={},{}
        local fort,enemy_fort,roshan,fort_unit
        local dead_allies,dead_enemies=0,0
        for _,u in pairs(units) do
            if pull_visible(u) then
                if optional(NPC.IsLaneCreep,u) then
                    waves[#waves+1]={p=Entity.GetAbsOrigin(u),ally=Entity.IsSameTeam(u,me)}
                else
                    local name=optional(NPC.GetUnitName,u) or ""
                    if name=="npc_dota_observer_wards" then
                        local wards=Entity.IsSameTeam(u,me) and observers or enemy_observers
                        wards[#wards+1]=Entity.GetAbsOrigin(u)
                    elseif name=="npc_dota_roshan" then roshan=Entity.GetAbsOrigin(u)
                    elseif name:find("_fort$") then
                        if Entity.IsSameTeam(u,me) then fort=Entity.GetAbsOrigin(u);fort_unit=u else enemy_fort=Entity.GetAbsOrigin(u) end
                    end
                end
            end
        end
        for _,h in pairs(heroes) do
            local real=real_hero(h)
            if real and optional(Entity.IsAlive,h)==false and optional(Entity.IsHero,h) then
                if Entity.IsSameTeam(h,me) then dead_allies=dead_allies+1 else dead_enemies=dead_enemies+1 end
            elseif real and pull_visible(h) then
                local p=Entity.GetAbsOrigin(h)
                if not same(h,me) and pull_distance(origin,p)<=1400 then
                    combatants[#combatants+1]={hero=h,pos=p,friendly=Entity.IsSameTeam(h,me)}
                end
                if Entity.IsSameTeam(h,me) then
                    if not same(h,me) then allies[#allies+1]=h;positions[h]={x=p.x,y=p.y} end
                else
                    enemies[#enemies+1]=p;map_plan.seen[h]={p={x=p.x,y=p.y},at=now}
                end
            end
        end
        for h,s in pairs(map_plan.seen) do if now-s.at>12 or not alive(h) then map_plan.seen[h]=nil end end
        local attackers={}
        for h,a in pairs(map_plan.actions) do
            if now-a.at>5 or not alive(h) then
                map_plan.actions[h]=nil
            elseif a.kind~="farm" then
                local pos=positions[h]
                if not pos or not pull_visible(a.target) or not a.distance then
                    map_plan.actions[h]=nil
                else
                    local distance=pull_distance(pos,Entity.GetAbsOrigin(a.target))
                    if distance>a.distance+200 or distance>1700 then
                        if a.kind=="roshan" and distance>a.distance+200 and near(enemies,Entity.GetAbsOrigin(a.target),1300)>0 then
                            map_plan.pit_exit={hero=h,target=a.target,until_time=now+3}
                        end
                        map_plan.actions[h]=nil
                    else
                        attackers[a.target]=(attackers[a.target] or 0)+1
                    end
                end
            end
        end
        -- Confirmed attacks outrank proposed objectives. Within that band prefer
        -- the larger committed group, then the objective nearer the support.
        local function objective_score(target,pos)
            return 87+math.min(4,attackers[target] or 0)*0.5-math.min(12000,pull_distance(origin,pos))/30000
        end
        local function nearby_allies(p,r,except)
            local n=0
            for _,h in ipairs(allies) do if h~=except and pull_distance(positions[h],p)<=r then n=n+1 end end
            return n
        end
        for h,hit in pairs(map_plan.hits) do
            if now-hit.at>3 or not alive(h) or not alive(hit.enemy) then map_plan.hits[h]=nil end
        end
        -- Inspect only nearby visible participants. Hidden heroes and expired modifiers
        -- never supply a fight instruction. Building emergencies keep higher priority.
        if #enemies>0 and NPC.GetModifiers and Modifier and Modifier.GetName then
            for _,unit in ipairs(combatants) do
                local distance=pull_distance(origin,unit.pos)
                local engaged=unit.friendly and near(enemies,unit.pos,1300)>0
                    or not unit.friendly and (distance<=900 or nearby_allies(unit.pos,1100)>0)
                if engaged then
                    local mods=optional(NPC.GetModifiers,unit.hero)
                    for _,mod in pairs(type(mods)=="table" and mods or {}) do
                        local id=optional(Modifier.GetName,mod)
                        local rule=fight_effects[id]
                        if rule then
                            local who=(optional(NPC.GetUnitName,unit.hero) or "герой"):gsub("^npc_dota_hero_",""):gsub("_"," ")
                            local side=unit.friendly and "союзник" or "враг"
                            local index=optional(Entity.GetIndex,unit.hero) or unit.hero
                            offer("effect_"..id..tostring(index),rule[4]-distance/10000,
                                rule[unit.friendly and 2 or 3],who.." · "..side.." · "..rule[1])
                        end
                    end
                end
            end
        end
        local tp_ready,tp_active
        local function teleporting()
            if tp_active==nil then
                tp_active=optional(NPC.HasModifier,me,"modifier_teleporting")==true
                if not tp_active then
                    local scroll=optional(NPC.GetItemByIndex,me,15)
                    tp_active=scroll and optional(Ability.GetName,scroll)=="item_tpscroll"
                        and optional(Ability.IsChannelling,scroll)==true or false
                end
            end
            return tp_active
        end
        local function defense(key,priority,title,reason,p,falling)
            if teleporting() then
                offer(key,priority,"Идёт TP · "..title,reason);return
            end
            if pull_distance(origin,p)>3000 then
                if tp_ready==nil then tp_ready=usable_item(me,"item_tpscroll") end
                title=tp_ready and ("TP · "..title) or "Возвращайся к базе"
                if tp_ready and falling then
                    title="TP на базу · прикрой отход"
                    reason="Башня быстро теряет последние HP"
                elseif not tp_ready then reason=reason.." · TP недоступен" end
            end
            offer(key,priority,title,reason)
        end
        local advantage=dead_enemies-dead_allies
        if map_plan.advantage and map_plan.advantage>=2 and dead_enemies<map_plan.dead_enemies and advantage<2 then
            map_plan.return_until=now+5
        end
        map_plan.dead_enemies=dead_enemies;map_plan.advantage=advantage
        local group=nearby_allies(origin,1200)
        local hp,maxhp=optional(Entity.GetHealth,me),optional(Entity.GetMaxHealth,me)
        if hp and maxhp and maxhp>0 and hp/maxhp<0.25 and near(enemies,origin,1200)>0 then
            offer("disengage",109,"Отойди за союзников","Меньше четверти здоровья, рядом враг")
        end
        local smoked=optional(NPC.HasModifier,me,"modifier_smoke_of_deceit")
        local wounded=hp and maxhp and maxhp>0 and hp/maxhp<0.4
        local function recent_enemy(p,radius)
            for _,seen in pairs(map_plan.seen) do
                if now-seen.at<=5 and pull_distance(seen.p,p)<=radius then return true end
            end
            return false
        end
        local function low_mana(h)
            local value,maximum=optional(NPC.GetMana,h),optional(NPC.GetMaxMana,h)
            return value and maximum and maximum>0 and value<maximum*0.18
        end
        local depleted=low_mana(me)
        local quiet=not recent_enemy(origin,1500) and not map_plan.hits[me]
        -- Only revealed observers are candidates. Never infer an enemy ward from fog.
        if quiet and not smoked and not wounded and advantage>=0 and group>0 then
            for _,pos in ipairs(enemy_observers) do
                local distance=pull_distance(origin,pos)
                if distance<=1050 and nearby_allies(pos,1000)>0 and not recent_enemy(pos,1500) then
                    local under_tower=false
                    for _,tower in pairs(towers) do
                        if alive(tower) and not Entity.IsSameTeam(tower,me)
                            and pull_distance(Entity.GetAbsOrigin(tower),pos)<=950 then under_tower=true;break end
                    end
                    if not under_tower then
                        offer("deward",61-distance/10000,"Сними видимый обс","Союзник рядом с вражеским вардом")
                    end
                end
            end
        end
        if quiet and not smoked then
            if wounded then
                if optional(NPC.HasModifier,me,"modifier_flask_healing") then
                    offer("heal_active",59,"Дай лечению закончиться","На тебе действует Salve")
                elseif usable_item(me,"item_flask") then
                    offer("heal_self",59,"Восстанови здоровье","У тебя мало HP и готова Salve")
                end
            end
            if depleted then
                if optional(NPC.HasModifier,me,"modifier_clarity_potion") then
                    offer("mana_active",54,"Дождись восстановления маны","На тебе действует Clarity")
                elseif usable_item(me,"item_clarity") then
                    offer("clarity_self",54,"Используй Clarity перед выходом","Маны осталось меньше 18%")
                end
                if group>0 and usable_item(me,"item_arcane_boots") then
                    for _,h in ipairs(allies) do
                        if pull_distance(origin,positions[h])<=650 and low_mana(h) then
                            offer("arcane_pair",60,"Дай ману себе и союзнику","Вы рядом и у обоих мало маны")
                            break
                        end
                    end
                end
            end
        end
        if advantage<=-2 then
            local anchor,best_distance
            for _,h in ipairs(allies) do
                local pos=positions[h]
                local d=pull_distance(origin,pos)
                if not map_plan.hits[h] and not recent_enemy(pos,1500) and (not best_distance or d<best_distance) then
                    anchor,best_distance=h,d
                end
            end
            local title="Пережди под своей башней"
            if anchor then
                local who=(optional(NPC.GetUnitName,anchor) or "союзник"):gsub("^npc_dota_hero_",""):gsub("_"," ")
                title=(best_distance<=950 and "Держись рядом · " or "Перегруппируйся · ")..who
            end
            offer("regroup",83,title,"У вашей команды минимум на двоих меньше в живых")
        elseif smoked then
            local contact=near(enemies,origin,1400)
            if contact>0 and group==0 then
                offer("smoke_solo_contact",89,"Отойди к своим","Ты один под смоком, виден враг")
            elseif contact>group+1 then
                offer("smoke_outnumbered",89,"Отведи группу от драки","Рядом видно больше врагов, чем вас")
            elseif contact>0 then
                offer("smoke_contact",85,"Дай союзнику начать","Перед группой виден враг")
            elseif group==0 then
                offer("smoke_alone",82,"Сгруппируйся перед выходом","На тебе Smoke, союзники далеко")
            elseif nearby_allies(origin,650)==0 then
                offer("smoke_gap",83,"Сократи разрыв с группой","На тебе Smoke, союзники дальше 650")
            else
                offer("smoked",84,"Держись со смоком","На тебе Smoke, рядом союзники")
            end
        elseif group>=2 and not wounded and not depleted and not map_plan.hits[me] and not recent_enemy(origin,1600) and usable_item(me,"item_smoke_of_deceit") then
            local ready,already_smoked=0,false
            for _,h in ipairs(allies) do
                if pull_distance(origin,positions[h])<=1200 then
                    local health,maximum=optional(Entity.GetHealth,h),optional(Entity.GetMaxHealth,h)
                    if not (health and maximum and maximum>0 and health/maximum<0.4)
                        and not low_mana(h) and not map_plan.hits[h] then ready=ready+1 end
                    if optional(NPC.HasModifier,h,"modifier_smoke_of_deceit") then already_smoked=true end
                end
            end
            if already_smoked then
                offer("smoke_follow",51,"Поддержи выход союзников","Рядом союзник уже под Smoke")
            elseif ready>=2 then
                offer("smoke",48,"Предложи выход в смоке","Рядом двое союзников, у тебя готов Smoke")
            end
        end
        if roshan and advantage>=2 and nearby_allies(roshan,1600)>=2 and not recent_enemy(roshan,1600) and not wounded then
            offer("rosh_window",82,"Предложи Рошана","Есть перевес и двое союзников у видимого Рошана")
        end
        local core_pos=carry and positions[carry]
        local core_hit=core_pos and map_plan.hits[carry]
        local remote_help=false
        if core_hit then
            local distance=pull_distance(origin,core_pos)
            if distance<=650 then
                offer("save_core",96,"Прикрой керри в драке","Ты рядом, керри только что получил урон")
            elseif distance<=3000 then
                local eta=approach_time(me,carry,650)
                if eta and eta<=5 then
                    offer("save_core",96,"Подойди прикрыть керри",("До позиции рядом около %d с пешком"):format(math.max(1,math.floor(eta+0.5))))
                elseif distance>1800 then remote_help=true end
            else
                remote_help=true
            end
        end
        local can_tp=remote_help and not teleporting() and not wounded and not map_plan.hits[me] and not recent_enemy(origin,1100) and usable_item(me,"item_tpscroll")
        for h,hit in pairs(map_plan.hits) do
            if h~=carry and positions[h] and pull_distance(origin,positions[h])<=1800 and nearby_allies(positions[h],1000,h)>=1 then
                offer("fight",90,"Поддержи союзников в драке","Рядом союзник получил урон, с ним есть подкрепление")
            end
        end
        if enemy_fort and advantage>=2 and nearby_allies(enemy_fort,1000)>=2 and near(enemies,enemy_fort,1200)<=nearby_allies(enemy_fort,1000) then
            for _,w in ipairs(waves) do
                if w.ally and pull_distance(w.p,enemy_fort)<=700 then
                    offer("finish",93,"Прикрой команду у трона","Есть численный перевес, союзники и крипы на базе врага")
                    break
                end
            end
        end
        if fort then
            local creeps=0
            for _,w in ipairs(waves) do
                if not w.ally and pull_distance(w.p,fort)<=700 then creeps=creeps+1 end
            end
            local attackers_near=near(enemies,fort,1000)
            local defenders=nearby_allies(fort,950)
            local fort_hp,fort_max=optional(Entity.GetHealth,fort_unit),optional(Entity.GetMaxHealth,fort_unit)
            local critical=fort_hp and fort_max and fort_max>0 and fort_hp/fort_max<=0.25
            local direct=map_plan.building_hits[fort_unit]
            direct=direct and now-direct.at<=3
            if direct or attackers_near>0 or creeps>=2 or critical and creeps>0 then
                local title="Защищай трон"
                local reason=attackers_near>0 and "Враг у Древнего" or "Вражеская пачка у Древнего"
                if critical then
                    reason="У трона четверть HP или меньше"
                elseif attackers_near>defenders+1 then
                    title="Защищай трон с союзниками";reason="У трона численный перевес врага"
                elseif direct then
                    reason="Трон только что получил урон"
                elseif attackers_near==0 and pull_distance(origin,fort)<=950 then
                    title="Убери крипов у трона"
                end
                local distant=pull_distance(origin,fort)>3000
                local covered=distant and not direct and not critical and attackers_near==0 and defenders>=2 and creeps<=3
                if not covered then
                    if distant and not teleporting() and (map_plan.hits[me] or near(enemies,origin,650)>0) and usable_item(me,"item_tpscroll") then
                        offer("throne",120,"Найди укрытие для TP на базу",reason)
                    else
                        defense("throne",120,title,reason,fort)
                    end
                end
            end
        end
        -- A summon or illusion can hit an exposed building without a lane wave.
        -- Read the victim only while its handle is valid; discard a stopped siege promptly.
        for building,hit in pairs(map_plan.building_hits) do
            if now-hit.at>3 or not alive(building) then
                map_plan.building_hits[building]=nil
            elseif hit.lane then
                local position=Entity.GetAbsOrigin(building)
                local current,maximum=optional(Entity.GetHealth,building),optional(Entity.GetMaxHealth,building)
                local low=current and maximum and maximum>0 and current/maximum<=0.35
                local score=low and 116 or 111
                local id="rax"..hit.name
                defense(id,score,"Защищай бараки · "..hit.lane,
                    low and "Барак под ударом, осталось мало HP" or "Барак только что получил урон",position)
            end
        end
        local worth={}
        for _,h in ipairs(allies) do
            local player=optional(Entity.RecursiveGetOwner,h)
            local stats=player and optional(Player and Player.GetTeamPlayer,player)
            if stats and type(stats.networth)=="number" then worth[#worth+1]={hero=h,gold=stats.networth} end
        end
        table.sort(worth,function(a,b)return a.gold>b.gold end)
        local cores={}
        for i=1,math.min(3,#worth) do cores[worth[i].hero]=true end
        if carry then cores[carry]=true end
        local function core_approaching_wave(p)
            for h in pairs(cores) do
                local last,pos=map_plan.previous[h],positions[h]
                if last and pos then
                    local d=pull_distance(pos,p)
                    if d<=2400 and pull_distance(last,p)-d>=90 then return true end
                end
            end
            return false
        end
        for lane,siege in pairs(map_plan.sieges) do
            if siege.fell_at then
                if now-siege.fell_at>18 then map_plan.sieges[lane]=nil end
            elseif now-siege.hit_at>5 then
                map_plan.sieges[lane]=nil
            elseif optional(Entity.IsAlive,siege.tower)==false then
                siege.fell_at=now
            end
        end
        -- Distinct lanes and visible attackers only. Evaluate the distraction once.
        local pressured_lanes={}
        for _,tower in pairs(towers) do
            if alive(tower) and Entity.IsSameTeam(tower,me) then
                local lane=(optional(NPC.GetUnitName,tower) or ""):match("tower[12]_([%a]+)$")
                local pos=Entity.GetAbsOrigin(tower)
                if lane and near(enemies,pos,1200)>=2 then
                    for _,w in ipairs(waves) do
                        if not w.ally and pull_distance(w.p,pos)<=900 then pressured_lanes[lane]=true;break end
                    end
                end
            end
        end
        local movement,retreat,staging={},{},{}
        for _,t in pairs(towers) do
            local name=optional(NPC.GetUnitName,t) or ""
            local tier,lane=name:match("tower(%d)_([%a]+)")
            if not tier and name:match("tower4$") then tier="4" end
            if tier=="4" then name=name..tostring(optional(Entity.GetIndex,t) or t) end
            local p=alive(t) and Entity.GetAbsOrigin(t)
            if p and tier then
                local friendly=Entity.IsSameTeam(t,me)
                local falling=friendly and collapsing(t,now)
                local aw,ew=0,0
                for _,w in ipairs(waves) do if pull_distance(w.p,p)<=900 then
                    if w.ally then aw=aw+1 else ew=ew+1 end
                end end
                local foe=near(enemies,p,1200)
                local label=(lanes[lane] or "база").."-Т"..tier
                local distance=pull_distance(origin,p)
                if not friendly and tonumber(tier)<=2 and aw>=2 and core_pos and distance<=2400
                    and pull_distance(core_pos,p)<=1100 and advantage>=0 and not wounded and not depleted
                    and not recent_enemy(p,1400) and attackers[t] and map_plan.actions[carry]
                    and same(map_plan.actions[carry].target,t) then
                    for other_lane in pairs(pressured_lanes) do
                        if other_lane~=lane then
                            offer("trade"..name,88.9,"Прикрой пуш · "..label,"Двое врагов у нашей башни на другой линии")
                            break
                        end
                    end
                end
                if can_tp and friendly and not falling then
                    local arrival=pull_distance(core_pos,p)
                    local hp_t,max_t=optional(Entity.GetHealth,t),optional(Entity.GetMaxHealth,t)
                    local fragile=hp_t and max_t and max_t>0 and hp_t/max_t<0.12 and (ew>=2 or foe>0)
                    if arrival<=750 and not fragile and foe<=nearby_allies(p,1200)+1 then
                        offer("tp_help"..name,96-arrival/1000,"TP к керри · "..label,
                            "Керри получил урон рядом с этой башней")
                    end
                end
                if not friendly and distance<=2400 and pull_visible(t) then
                    local target=optional(Tower and Tower.GetAttackTarget,t)
                    if target and same(target,me) then
                        offer("aggro"..name,115,"Выйди из-под башни","Цель "..label.." сейчас ты")
                    elseif target and carry and positions[carry] and same(target,carry)
                        and pull_distance(origin,positions[carry])<=1600 then
                        offer("core_aggro"..name,95,"Прикрой керри у "..label,"Текущая цель башни — керри")
                    end
                end
                if not friendly and tier=="3" and core_pos and distance<=2000 then
                    local core_distance=pull_distance(core_pos,p)
                    local hit=map_plan.actions[carry]
                    local pushing=hit and hit.kind=="push" and same(hit.target,t)
                    local last=map_plan.previous[carry]
                    local moving_away=last and core_distance>pull_distance(last,p)+95
                    local siege_state=map_plan.highground
                    if pushing and core_distance<=1100 and not moving_away then
                        map_plan.highground={tower=t,core=carry,at=now}
                    end
                    if siege_state and siege_state.core==carry and same(siege_state.tower,t)
                        and now-siege_state.at<=5 and core_distance<=1700 and foe>0 then
                        if moving_away then siege_state.retreat=true end
                        if siege_state.retreat and not pushing and distance<core_distance then
                            offer("hg_exit"..name,94,"Отойди вместе с керри","Керри отошёл от Т3, ты ближе к башне, рядом враг")
                        end
                    end
                    if core_distance<=1100 and nearby_allies(core_pos,950,carry)>0 and not moving_away then
                        if aw==0 and not pushing and advantage>=0 then
                            local behind=0
                            for _,w in ipairs(waves) do
                                if w.ally and pull_distance(w.p,core_pos)<=1100 and pull_distance(w.p,p)>core_distance+200 then
                                    behind=behind+1
                                end
                            end
                            if behind>=2 then
                                offer("hg_wait"..name,67,"Пропусти пачку вперёд","Керри у Т3, союзные крипы ещё позади")
                            end
                        elseif pushing and aw>=2 and advantage>=0 then
                            for _,entry in ipairs(inventory(carry)) do
                                if entry.slot<=5 and entry.name=="item_aegis" then
                                    offer("aegis"..name,89,"Держись за керри с Aegis","Керри с пачкой бьёт "..label)
                                    break
                                end
                            end
                        end
                    end
                end
                -- Look one wave ahead when a group is moving up a lane before a siege.
                local siege=map_plan.sieges[lane]
                local follow=siege and siege.fell_at and siege.next_tier==tonumber(tier)
                if not friendly and (tonumber(tier)<=2 or follow) and not wounded and not depleted and foe<2 and aw<2 and advantage>=0 and distance<=4600 then
                    local best_count,leader=0,nil
                    for _,h in ipairs(allies) do
                        local anchor=positions[h]
                        local d=pull_distance(anchor,p)
                        if cores[h] and d>=1050 and d<=2600 and nearby_allies(anchor,800,h)>0 then
                            local count=0
                            for _,w in ipairs(waves) do
                                if w.ally and pull_distance(w.p,anchor)<=850 and pull_distance(w.p,p)<=2600 then count=count+1 end
                            end
                            local key=name..tostring(optional(Entity.GetIndex,h) or h)
                            local last=map_plan.previous[h]
                            local delta=last and pull_distance(last,p)-d or 0
                            local since=delta>65 and now or map_plan.staging and map_plan.staging[key]
                            if count>=2 and since and now-since<=3 and delta>=-65 then
                                staging[key]=since
                                if count>best_count or (count==best_count and leader and key<leader.key) then
                                    best_count=count;leader={key=key,pos=anchor}
                                end
                            end
                        end
                    end
                    if leader then
                        local key="stage"..name
                        local close=reached(key,leader.pos,950)
                        local title=close and ("Иди за пачкой к "..label) or ("Соберись с командой у "..label)
                        local reason="Кор с союзником идут к башне вместе с пачкой"
                        if follow then
                            reason="Предыдущая башня упала, кор и пачка идут дальше"
                            if tier=="3" then
                                title="Дождись пачки перед "..label
                            else
                                title="Сопроводи пачку к "..label
                            end
                        end
                        offer(key,(follow and 58 or 50)-distance/10000,title,reason,close)
                    end
                end
                local direct=map_plan.building_hits[t]
                local covered=not direct and foe==0 and ew>=2 and nearby_allies(p,900)>=2 and not falling
                if friendly and tonumber(tier)>=3 and (direct or ew>=2 or foe>0) and not covered then
                    defense(name,110+math.min(4,foe),"Защищай "..label,direct and "Башня только что получила урон" or foe>0 and "Враг у башни" or "Пачка заходит на базу",p,falling)
                elseif friendly and ew>=2 and foe>0 and nearby_allies(p,1100)>=foe and pull_distance(origin,p)<=2200 then
                    offer(name,85,"Помоги удержать "..label,"У башни вражеская пачка, союзники уже на защите")
                elseif friendly and ew>=2 and foe>nearby_allies(p,1100)+1 and pull_distance(origin,p)<=1450 then
                    offer("yield"..name,89,"Отойди от "..label,"Врагов у башни больше, чем защитников")
                elseif friendly and ew>=2 and foe==0 and nearby_allies(p,1600)==0 and pull_distance(origin,p)<=2800 then
                    local unsafe=false
                    for _,s in pairs(map_plan.seen) do
                        if now-s.at<=6 and pull_distance(s.p,p)<=1450 then unsafe=true;break end
                    end
                    if not unsafe and not core_approaching_wave(p) and not smoked and not map_plan.hits[me] and not (wounded and distance>850) then
                        if advantage<=-2 and distance<=850 and not falling then
                            offer("hold_wave"..name,86,"Отбей пачку под "..label,"Ты уже под башней, союзники ждут возрождения")
                        else
                            offer(name,40-pull_distance(origin,p)/2000,"Забери пачку · "..label,"Свободная пачка у нашей башни")
                        end
                    end
                elseif not friendly and aw>=2 then
                    local tower_z
                    if tonumber(tier)>=3 and distance<=1800 then tower_z=ground_height(p) end
                    local my_z=tower_z and ground_height(origin)
                    for _,h in ipairs(allies) do
                        local d=pull_distance(positions[h],p)
                        local a=map_plan.actions[h]
                        local prev=map_plan.previous[h]
                        local pushing=a and a.kind=="push" and same(a.target,t)
                        local key=name..tostring(optional(Entity.GetIndex,h) or h)
                        local last_distance=prev and pull_distance(prev,p)
                        local advanced=last_distance and last_distance>d+65
                        local leaving=last_distance and d>last_distance+100
                        local until_time=leaving and now+3 or map_plan.retreat and map_plan.retreat[key]
                        if until_time and until_time>=now and not advanced and not pushing then retreat[key]=until_time end
                        local since=advanced and now or map_plan.movement and map_plan.movement[key]
                        if since and now-since<=2.25 and not retreat[key] then movement[key]=since end
                        local elsewhere=a and a.kind~="farm" and not pushing
                        if tonumber(tier)>=3 and map_plan.return_until and now<map_plan.return_until
                            and cores[h] and d<=1200 and pull_distance(origin,p)<=1800 then
                            offer("return"..name,92,"Прикрой отход с "..label,"Враг вернулся в игру, перевес сократился")
                        end
                        if advantage>=2 and cores[h] and d<=1450 and not recent_enemy(p,1200) and not retreat[key] and not elsewhere then
                            offer("window"..key,79-d/2000,"С кором на "..label,"У врага потери, кор и пачка уже у башни")
                        end
                        if advantage>-2 and not elsewhere and d<=1700 and (pushing or cores[h] and movement[key] and ultimate_ready(h)) then
                            local who=(optional(NPC.GetUnitName,h) or "союзник"):gsub("^npc_dota_hero_",""):gsub("_"," ")
                            local title="С "..who.." · "..label
                            local reason=pushing and "Союзник бьёт "..label or "Пачка подходит, ульт готов"
                            if tonumber(tier)>=3 and pushing and (role=="npc_dota_hero_dazzle" or role=="npc_dota_hero_oracle") then
                                title="За "..who.." · будь рядом для сейва"
                            end
                            if tower_z and my_z and pushing and cores[h] and d<=950 then
                                local core_z=ground_height(positions[h])
                                -- Broad dead band keeps the slope itself ambiguous.
                                if core_z and math.abs(core_z-tower_z)<=24 and tower_z-my_z>=80 then
                                    title="Прикрой кора с нижней стороны"
                                    reason="Кор бьёт "..label.." сверху, ты ниже"
                                elseif core_z and tower_z-core_z>=80 and math.abs(my_z-tower_z)<=24 then
                                    title="Вернись ближе к кору"
                                    reason="Ты на уровне "..label..", кор бьёт снизу"
                                end
                            end
                            offer(key,pushing and objective_score(t,p) or 62,title,reason)
                        end
                    end
                end
            end
        end
        for t,last in pairs(map_plan.tower_health) do
            if last.at~=now then map_plan.tower_health[t]=nil end
        end
        for h,a in pairs(map_plan.actions) do
            if advantage>-2 and a.kind=="roshan" and pull_visible(a.target) and h~=me then
                local pit=Entity.GetAbsOrigin(a.target)
                local close=reached("roshan",pit,1200)
                local enemy_count=near(enemies,pit,1300)
                local contested=enemy_count>0
                local label=contested and "Прикрой союзников у ямы" or close and "Держи вход к Рошану" or "Соберись к Рошану"
                local reason=contested and "У Рошана виден враг" or "Союзник бьёт Рошана"
                if contested and not close and enemy_count>nearby_allies(pit,1200) then
                    label="Соберись с живыми у Рошана";reason="У ямы виден перевес врага"
                elseif contested and close and wounded then
                    label="Отойди от входа в яму";reason="У тебя мало HP, у Рошана виден враг"
                elseif close and not contested and not smoked and not wounded and not map_plan.hits[me] and not recent_enemy(pit,1500)
                    and near(observers,pit,1600)==0 and has_observer(inventory(me)) then
                    label="Дай обзор на подход к яме"
                    reason="Союзник бьёт Рошана, рядом нет союзного обса"
                end
                offer("roshan",objective_score(a.target,pit),label,reason,close)
            end
        end
        local exit=map_plan.pit_exit
        if exit then
            local pos=positions[exit.hero]
            if now>exit.until_time or not pos or not pull_visible(exit.target) or attackers[exit.target]
                or near(enemies,Entity.GetAbsOrigin(exit.target),1300)==0 then
                map_plan.pit_exit=nil
            elseif pull_distance(origin,pos)<=1600 then
                offer("pit_exit",91,"Прикрой отход от ямы","Союзник отошёл от Рошана, у ямы виден враг")
            end
        end
        if carry and positions[carry] and map_plan.actions[carry] and map_plan.actions[carry].kind=="farm"
            and nearby_allies(positions[carry],1100,carry)==0 then
            local danger=0
            for _,s in pairs(map_plan.seen) do if pull_distance(s.p,positions[carry])<=2200 then danger=danger+1 end end
            for _,h in pairs(heroes) do
                if pull_visible(h) and not Entity.IsSameTeam(h,me) and real_hero(h)
                    and pull_distance(Entity.GetAbsOrigin(h),positions[carry])<=1400 and (usable_item(h,"item_blink") or usable_item(h,"item_overwhelming_blink")
                        or usable_item(h,"item_swift_blink") or usable_item(h,"item_arcane_blink")) then
                    offer("blink_threat",81,"Подстрахуй керри","У видимого врага рядом готов Blink")
                    break
                end
            end
            if danger>=2 then
                local close=reached("cover",positions[carry],950)
                offer("cover",80,close and "Оставайся за керри" or "Подойди прикрыть керри","У кора недавно видели двоих",close)
            end
        end
        if #candidates==0 and carry and positions[carry] and not same(me,carry) then
            local close=pull_distance(origin,positions[carry])<1200
            offer("standby",10,close and "Оставайся на подстраховке" or "Проверь позицию своего кора",
                close and "Кор рядом, срочной цели пока нет" or "На карте пока нет подтверждённой цели")
        end
        map_plan.previous=positions;map_plan.movement=movement;map_plan.retreat=retreat;map_plan.staging=staging
        local best,old
        for _,c in ipairs(candidates) do
            if not best or c.score>best.score or c.score==best.score and c.key<best.key then best=c end
            if map_plan.task and c.key==map_plan.task.key and (not old or c.score>old.score) then old=c end
        end
        if old and best then
            local gap=best.score-old.score
            local both_objectives=old.score>=87 and old.score<89 and best.score<89
            if (best.score<87 and gap<=6 and old.key~="regroup") or (both_objectives and gap<0.015) then best=old end
        end
        map_plan.task=best
        map_plan.status=best and best.reason or "Пока нет подтверждённой цели"
    end
    register_update("map_plan",function()
        local ok,err=pcall(update)
        if not ok then clear("Данные карты недоступны");report_error("План на карте",err) end
    end)
    local previous_end=script.OnGameEnd
    function script.OnGameEnd() clear("Ожидание");previous_end() end
end
local function island_update()
    local now=os.clock()
    if now<island.next_tick then return end
    island.next_tick=now+0.25
    local sdk=SupportHelperIsland
    local ok,available=pcall(function() return ui.island:Get() and type(sdk)=="table" and sdk.api==2 and type(sdk.Has)=="function" end)
    if not ok or not available then
        if island.sdk then
            island_method(sdk,"SetSupportHint",nil)
            island_method(sdk,"SetLaneAdvice",nil)
            island_method(sdk,"SetCampMarker",nil,nil)
            island_method(sdk,"SetCampChoices",{})
            island_cleanup()
        end
        island.sdk=nil
        island.status=ui.island:Get() and "Островок не найден / API несовместим" or "Интеграция выключена"
        return
    end
    if island.sdk~=sdk then
        island_cleanup(); island.sdk=sdk
        island.next_start=-math.huge; island.next_widget=-math.huge
    end
    island.status="Островок подключён"
    local function has(feature)
        local success,value=pcall(sdk.Has,feature)
        return success and value==true
    end
    if has("widgets") then
        if not island.widget and now>=(island.next_widget or -math.huge) then
            island.next_widget=now+10
            local success,handle=pcall(function()
                return sdk.Widget.Register({app="Support Helper",id="protection",title="Защита саппорта",icon="heart_fill",tint="mint",text="OFF"})
            end)
            if success and type(handle)=="table" then island.widget=handle end
        end
        local label=active() and "Guard ON" or "Guard OFF"
        if island.widget and label~=island.widget_text then
            local success,result=island_method(island.widget,"Set",label)
            if success and result~=false then island.widget_text=label
            else island.widget=nil; island.next_widget=now+10 end
        end
    end
    local choices={}
    island.choice_cache=island.choice_cache or {}
    local me=Heroes.GetLocal()
    if ui.pull:Get() and alive(me) then
        for _,entry in ipairs(camp_catalog()) do
            local box=entry.box
            if box and valid_map_point(box.min) and valid_map_point(box.max) then
                local pos=entry.position
                if pull_distance(pos,Entity.GetAbsOrigin(me))<2200 then
                    local selected=pull.selection and pull_distance(pos,pull.selection)<1 or false
                    local id=tostring(pos.x)..":"..tostring(pos.y)
                    local choice=island.choice_cache[id]
                    if not choice then
                        choice={id=id,position=pos,box=box,
                        selected=selected,text=selected and (pull.task and pull.status or pull.watch and pull.watch.status) or "Лагерь",
                        toggle=function()
                            if not ui.pull:Get() or not alive(Heroes.GetLocal()) then return end
                            if pull.task then pull_abort("Выбор лагеря изменён",Heroes.GetLocal()) end
                            if pull.selection and pull_distance(pos,pull.selection)<1 then
                                pull.selection=nil; pull.selection_box=nil; pull.watch=nil; return
                            end
                            local units=optional(NPCs and NPCs.GetAll) or {}
                            local _,reason,watch=pull_find(Heroes.GetLocal(),pos,units,choice.box)
                            if watch then
                                pull.selection=pos; pull.selection_box=choice.box; watch.expires=math.huge; pull.watch=watch
                                pull.status="Лагерь выбран — нажми бинду отвода"
                            else pull.status=reason or "Лагерь недоступен" end
                        end}
                        island.choice_cache[id]=choice
                    end
                    choice.box=box; choice.position=pos; choice.selected=selected
                    choice.alert=selected and pull.watch and (pull.watch.self_block or pull.watch.result or pull.watch.ally_pull)
                    choice.block=selected and pull.watch and pull.watch.self_block
                    choice.text=selected and (pull.task and pull.status or pull.watch and pull.watch.status) or "Лагерь"
                    choices[#choices+1]=choice
                end
            end
        end
    end
    island_method(sdk,"SetCampChoices",choices)
    local watched=pull.watch
    if watched and watched.status~=island.camp_status then
        island.camp_status=watched.status
        if watched.warning and now>=island.next_camp_alert then
            island.next_camp_alert=now+5
            if has("notify") then
                pcall(sdk.Notify,{app="Support Helper",title="Проверь пустой лагерь",
                    body=watched.status,icon="bell",tint="orange",level="active",sound=false,duration=4})
            end
        end
    elseif not watched then island.camp_status=nil end
    local match_time=optional(GameRules.GetDOTATime) or GameRules.GetGameTime()
    local window,countdown,near_window=pull_window(match_time)
    local minute=math.floor(math.max(0,match_time)/60)
    local clock_seconds=math.floor(math.max(0,match_time)%60)
    local hint
    if window then
        hint="Отвод сейчас"
    else
        hint=("Отвод через %d с"):format(math.ceil(countdown))
    end
    local tp,stock=team_advice(me,now)
    local urgent=lane_alert.dive or lane_alert.enemy_pull
    if urgent and (urgent~=island.lane_warning or now>=(island.next_lane_warning or -math.huge)) then
        if now>=(island.next_lane_warning or -math.huge) and has("notify") then
            island.next_lane_warning=now+8
            pcall(sdk.Notify,{app="Support Helper",title=lane_alert.dive and "Риск дайва" or "Вражеский отвод",
                body=urgent,sound=false,duration=4})
        end
    end
    island.lane_warning=urgent
    local plan=map_plan and map_plan.task
    if ui.map_plan and ui.map_plan:Get() and match_time>=600 then tp=nil end
    local task=plan and plan.score>=90 and plan.label or tp or lane_alert.dive or lane_alert.stay or lane_alert.enemy_pull
        or plan and plan.score>10 and plan.label
        or watched and (watched.self_block or watched.tactical or watched.result or watched.ally_pull) or pull.task and pull.status
        or watched and watched.warning and (watched.enemy_ward and team_hint.ward_stock and stock or watched.status)
        or xp and xp.hint or watched and near_window
            and (watched.forecast and (hint.." · "..watched.forecast) or hint)
        or watched and watched.forecast
        or stock or ui.lane_advisor:Get() and lane_advice.status or plan and plan.label
    local showing_plan=plan and task==plan.label
    island_method(sdk,"SetSupportHint",showing_plan and task or task and ("Игра %02d:%02d"):format(minute,clock_seconds) or nil)
    island_method(sdk,"SetLaneAdvice",showing_plan and plan.reason or task)
    local marker_position,marker_text
    if ui.pull:Get() and watched and not pull.selection then
        local base=watched.position
        marker_position=Vector(base.x,base.y,base.z+150)
        marker_text=watched.self_block or watched.result or watched.ally_pull or watched.status
    elseif ui.pull:Get() and pull.task and not pull.selection and pull_visible(pull.task.target) then
        local target=pull.task.target
        local base=Entity.GetAbsOrigin(target)
        local height=optional(NPC.GetHealthBarOffset,target)
        marker_position=Vector(base.x,base.y,base.z+(type(height)=="number" and height or 120)+36)
        marker_text=pull.status
    end
    island_method(sdk,"SetCampMarker",marker_position,marker_text)
    local task=deny.task or (ui.pull:Get() and pull.task or nil)
    local task_status=(deny.task or island.task and island.task.kind=="deny") and deny.status or pull.status
    if deny.task then deny.task.kind="deny" end
    if task~=island.task then
        island_method(island.activity,"End",{title=task_status,after=task and 0 or 2})
        island.activity=nil; island.activity_text=nil; island.task=task; island.dismissed=nil; island.next_start=now
    end
    if not task or not has("activity") then return end
    if island.activity then
        local success,alive_activity=island_method(island.activity,"IsActive")
        if not success or not alive_activity then island.activity=nil; island.dismissed=task; return end
    end
    if not island.activity and island.dismissed~=task and now>=island.next_start then
        island.next_start=now+5
        local this_task=task
        local success,handle=pcall(function()
            return sdk.Activity.Start({app="Support Helper",title=deny.task and "Попытка деная" or "Отвод",subtitle=task_status,icon="stack",tint="mint",
                staleAfter=8,onEnd=function()
                    if island.task==this_task then island.dismissed=this_task; island.activity=nil end
                end})
        end)
        if success and type(handle)=="table" then island.activity=handle; island.heartbeat=now end
    end
    if island.activity and (island.activity_text~=task_status or now-(island.heartbeat or 0)>=2) then
        local success,result=island_method(island.activity,"Update",{subtitle=task_status})
        if success and result~=false then island.activity_text=task_status; island.heartbeat=now
        else island.activity=nil; island.next_start=now+5 end
    end
end
register_update("island",island_update)
local island_end=script.OnGameEnd
function script.OnGameEnd()
    island_cleanup(); island.next_tick=-math.huge
    island.choice_cache={}
    island_method(SupportHelperIsland,"SetSupportHint",nil)
    island_method(SupportHelperIsland,"SetLaneAdvice",nil)
    island_method(SupportHelperIsland,"SetCampMarker",nil,nil)
    island_end()
end
local panel = {tab=1, buttons={}, x=nil, y=nil, drag=nil, pressed=false}
panel.fit_cache={}; panel.fit_count=0
ui.window = group:Switch("Open Support Helper window", true)
local key_ok, key = pcall(function() return group:Bind("Support Helper window key", Enum.ButtonCode.KEY_NONE) end)
if key_ok then ui.window_key = key end
local function config_read(name, default)
    return optional(Config and Config.ReadInt, "SupportKillGuardWindow", name, default) or default
end
local function save_position()
    optional(Config and Config.WriteInt, "SupportKillGuardWindow", "x", math.floor(panel.x or 0))
    optional(Config and Config.WriteInt, "SupportKillGuardWindow", "y", math.floor(panel.y or 0))
end
local function panel_cursor()
    local x,y=Input.GetCursorPos()
    return x,y
end
local function inside(x,y,w,h)
    local mx,my=panel_cursor()
    return mx>=x and mx<=x+w and my>=y and my<=y+h
end
local function panel_hit()
    return ui.window:Get() and panel.x and panel.s
        and inside(panel.x,panel.y,640*panel.s,490*panel.s)
end
local function panel_draw()
    if ui.window_key and optional(ui.window_key.IsPressed, ui.window_key)
        and not optional(Input.IsInputCaptured) then
        ui.window:Set(not ui.window:Get())
    end
    panel.buttons={}
    if not ui.window:Get() then panel.drag=nil; return end
    local screen=Render.ScreenSize()
    local s=math.max(0.45,math.min(1.35,screen.x/700,screen.y/550))
    panel.s=s
    if not panel.x then
        panel.x=config_read("x",math.floor((screen.x-640*s)/2))
        panel.y=config_read("y",math.floor((screen.y-490*s)/2))
    end
    if panel.drag then
        if Input.IsKeyDown(Enum.ButtonCode.KEY_MOUSE1,true) then
            local mx,my=panel_cursor()
            panel.x,panel.y=mx-panel.drag.x,my-panel.drag.y
        else panel.drag=nil; save_position() end
    end
    panel.x=math.max(0,math.min(screen.x-640*s,panel.x))
    panel.y=math.max(0,math.min(screen.y-490*s,panel.y))
    if not panel.font then panel.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
    local function point(x,y) return Vec2(panel.x+x*s,panel.y+y*s) end
    local function rect(x,y,w,h,color,r)
        Render.FilledRect(point(x,y),point(x+w,y+h),color,(r or 0)*s,
            Enum.DrawFlags and (r and Enum.DrawFlags.RoundCornersAll or Enum.DrawFlags.None) or 0)
    end
    local white,muted=Color(231,237,246,255),Color(151,167,188,255)
    local green=Color(103,220,168,255)
    local function text(str,x,y,size,color,width)
        str=tostring(str)
        size=size or 14
        local available=(width or (616-x))*s
        local key=str.."|"..tostring(size).."|"..tostring(available).."|"..tostring(s)
        local cached=panel.fit_cache[key]
        if cached then Render.Text(panel.font,cached.size*s,cached.text,point(x,y),color or white); return end
        local measured=optional(Render.TextSize,panel.font,size*s,str)
        if measured and measured.x and measured.x>available then
            size=math.max(10,math.min(size,size*available/measured.x))
            measured=optional(Render.TextSize,panel.font,size*s,str)
            while measured and measured.x and measured.x>available and #str>0 do
                local last=utf8 and utf8.offset(str,-1) or #str
                str=str:sub(1,(last or #str)-1)
                measured=optional(Render.TextSize,panel.font,size*s,str.."...")
            end
            str=str.."..."
        end
        if panel.fit_count>=128 then panel.fit_cache={}; panel.fit_count=0 end
        panel.fit_cache[key]={size=size,text=str}; panel.fit_count=panel.fit_count+1
        Render.Text(panel.font,size*s,str,point(x,y),color or white)
    end
    local function button(x,y,w,h,action)
        panel.buttons[#panel.buttons+1]={x=panel.x+x*s,y=panel.y+y*s,w=w*s,h=h*s,action=action}
    end
    local function row(y,label,hint,widget)
        rect(20,y,600,54,Color(31,40,55,255),7)
        text(label,34,y+8,15,nil,510)
        text(hint,34,y+31,12,muted,510)
        local on=widget:Get()
        rect(558,y+15,45,24,on and Color(52,133,106,255) or Color(64,75,91,255),10)
        rect(on and 582 or 561,y+18,18,18,white,8)
        button(20,y,600,54,function() widget:Set(not widget:Get()) end)
    end
    local function stepper(y,label,widget,minimum,maximum,step,suffix)
        rect(20,y,600,50,Color(31,40,55,255),7)
        text(label,34,y+15,14)
        text(tostring(widget:Get())..(suffix or ""),440,y+15,14,green)
        for _,v in ipairs({{-1,535,"-"},{1,575,"+"}}) do
            local direction=v[1]
            rect(v[2],y+9,30,32,Color(55,69,89,255),5)
            text(v[3],v[2]+10,y+14,18)
            button(v[2],y+9,30,32,function()
                widget:Set(math.max(minimum,math.min(maximum,widget:Get()+direction*step)))
            end)
        end
    end
    rect(0,0,640,490,Color(18,24,34,250),12)
    rect(0,0,640,63,Color(28,38,54,255),12)
    text("SUPPORT HELPER",22,14,22)
    text("Kill Guard v"..RELEASE_VERSION.."",23,42,12,muted)
    button(0,0,590,63,function()
        local mx,my=panel_cursor(); panel.drag={x=mx-panel.x,y=my-panel.y}
    end)
    text("X",606,20,18,muted)
    button(594,8,38,42,function() ui.window:Set(false); panel.drag=nil end)
    for i,label in ipairs({"Защита","Настр.","Диагн.","Опыт","Дальн.","Реген","Отвод","Денай","Карта"}) do
        local tab=i
        local x=20+(i-1)*67
        rect(x,75,63,34,panel.tab==i and Color(47,92,93,255) or Color(31,40,55,255),6)
        text(label,x+3,84,10)
        button(x,75,63,34,function() panel.tab=tab end)
    end
    if panel.tab==9 then
        row(122,"План на карте","Одна задача после линии · с 10:00",ui.map_plan)
        text(map_plan.task and map_plan.task.label or "План на карте",24,216,17,green)
        text(map_plan.status,24,249,13,muted)
    elseif panel.tab==1 then
        row(122,"Защита киллов","Атаки и способности; общий расчёт входящего урона",ui.enabled)
        row(183,"Разрешить добить, если кор не успевает","Проверять дальность и доступный прогноз",ui.core_window)
        row(244,"Оставлять ластхиты кору","Разрешать добить крипа, которого кор не возьмёт",ui.lane)
        text("Учёт союзных атак, снарядов и DoT включён автоматически.",24,325,12,muted)
        text("Полная длительность Frostbite учитывается в защите.",24,350,12,muted)
    elseif panel.tab==2 then
        local selected=chosen_carry(Heroes.GetLocal())
        local label=selected and NPC.GetUnitName(selected):gsub("npc_dota_hero_","") or "не найден"
        rect(20,122,600,50,Color(31,40,55,255),7)
        text("Кор: "..(ui.carry:Get()==0 and "Авто / " or "")..label,34,139,14)
        text("Сменить >",520,139,13,green)
        button(20,122,600,50,function() ui.carry:Set((ui.carry:Get()+1)%(#state.choices+1)) end)
        row(181,"Защищать только рядом с кором","Ограничение расстояния до врага",ui.nearby)
        stepper(244,"Дистанция кора до врага",ui.radius,200,2500,100,"")
        stepper(303,"Запас защиты",ui.margin,0,20,1,"%")
        row(366,"Подсказки TP и расходников","Помощь кору, Dust, сентри и Smoke в островке",ui.team_advice)
    elseif panel.tab==3 then
        row(122,"Записывать причины отмены","Лог блокировок с ограничением частоты",ui.notices)
        text("DoT и Frostbite: прогноз меняется после лечения и диспела.",24,205,12,muted)
        text(LIB_DAMAGE_PREDICTION and ("Прогноз: "..(state.prediction_quality or "не проверен")) or "Библиотека прогноза: недоступна",24,255,15,green)
        -- Fixed-width chunks keep diagnostic lines inside the window.
        local function lines(value,y)
            local str=tostring(value or "")
            for i=1,math.min(#str,168),84 do text(str:sub(i,i+83),24,y,12,muted); y=y+17 end
        end
        lines(state.message,285)
        lines(state.last_reason,326)
        lines(state.last_error or "Ошибок обработчиков не зафиксировано",372)
        text(island.status,24,415,12,muted)
    elseif panel.tab==4 then
        row(122,"Контроль опыта","Показывает общих крипов рядом с тобой и кором",ui.xp)
        stepper(185,"Радиус опыта",ui.xp_radius,1000,2000,50,"")
        text(xp.message,24,265,14,green)
        text("Опыт делится при смерти крипа; положение может измениться.",24,300,12,muted)
        text("Отходить или оставаться рядом с кором решаешь ты.",24,322,12,muted)
    elseif panel.tab==5 then
        row(122,"Помощь с дальником","Подсказка с учётом прогнозируемого урона",ui.ranged_helper)
        text(ranged.message,24,265,14,green)
        text("Подсказка учитывает прогноз урона и дальность кора.",24,300,12,muted)
        text("Ситуация и действия других игроков могут измениться.",24,325,12,muted)
    elseif panel.tab==6 then
        row(122,"Помощник по расходникам","Показывает ресурсы выбранного кора",ui.regen_helper)
        stepper(185,"Напоминать о здоровье ниже",ui.regen_hp,20,90,5,"%")
        stepper(244,"Напоминать о мане ниже",ui.regen_mana,10,90,5,"%")
        text(regen.status,24,315,14,green)
        text(regen.supplies,24,342,12,muted)
        text(regen.detail,24,368,12,muted)
        text(regen.storage or "",24,390,12,muted)
    elseif panel.tab==7 then
        row(122,"Линия и отводы","Выбор кемпа, его состояние и равновесие линии",ui.pull)
        row(183,"Половинный отвод (тест)","Тайминг позже; зависит от нейтралов и рельефа",ui.pull_half)
        row(244,"Звук, если враг пропал с линии","После 7 секунд вне обзора, один сигнал на героя",ui.missing_audio)
        stepper(305,"Звуки до игровой минуты",ui.missing_until,1,20,1," мин")
        text(missing_alert.status,24,365,12,green)
        text(pull.status,24,389,12,green)
        text(lane_alert.dive or lane_alert.stay or lane_alert.enemy_pull or lane_advice.status,24,411,11,muted)
    else
        row(122,"Попытка деная нейтралами","Низкий HP + прогноз смерти или сильный входящий урон",ui.neutral_deny)
        stepper(185,"Максимум здоровья для попытки",ui.deny_hp,5,40,5,"%")
        text(deny.status,24,265,13,green)
        text("Любая твоя команда отменяет попытку на 8 секунд.",24,300,12,muted)
        text("Нейтрал должен добить раньше врага. Успех не гарантирован.",24,325,12,muted)
        text("Деревья не гарантируют скрытость от вражеского обзора.",24,350,12,muted)
    end
    rect(20,438,600,1,Color(53,65,81,255))
    text(active() and "Защита активна" or "Защита выключена / удерживается обход",24,453,13,active() and green or muted)
    text("Настройка клавиши окна — в меню Umbrella",24,472,11,muted)
end
local old_draw=script.OnDraw
function script.OnDraw()
    local ok,err=pcall(panel_draw)
    if not ok then
        if state.panel_error~=tostring(err) then Log.Write("[Support Helper] Window: "..tostring(err)) end
        state.panel_error=tostring(err)
        old_draw()
    elseif not ui.window:Get() then old_draw() end
    if ui.xp:Get() then
        pcall(function()
            if not state.font then state.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
            Render.Text(state.font,14,"XP Helper: "..xp.message,Vec2(30,325),Color(180,230,180,255))
        end)
    end
    if ui.ranged_helper:Get() then
        pcall(function()
            if not state.font then state.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
            Render.Text(state.font,14,"Дальник: "..ranged.message,Vec2(30,345),Color(180,230,180,255))
        end)
    end
    if ui.regen_helper:Get() then
        pcall(function()
            if not state.font then state.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
            Render.Text(state.font,14,regen.status,Vec2(30,365),Color(180,230,180,255))
            if regen.supplies~="" then Render.Text(state.font,13,regen.supplies,Vec2(30,383),Color(180,230,180,255)) end
        end)
    end
    if ui.pull:Get() then
        pcall(function()
            if not state.font then state.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
            Render.Text(state.font,14,"Отвод: "..pull.status,Vec2(30,405),Color(180,230,180,255))
        end)
    end

end
function script.OnKeyEvent(data)
    if type(data)~="table" or not Enum.EKeyEvent then return true end
    local key,event=data.key,data.event
    if key~=Enum.ButtonCode.KEY_MOUSE1 and key~=Enum.ButtonCode.KEY_MOUSE2 then return true end
    if event==Enum.EKeyEvent.EKeyEvent_KEY_UP then
        if key==Enum.ButtonCode.KEY_MOUSE1 and panel.pressed then
            panel.pressed=false
            if panel.drag then panel.drag=nil; save_position() end
            return false
        end
        return not panel_hit()
    end
    if event~=Enum.EKeyEvent.EKeyEvent_KEY_DOWN or not panel_hit() then return true end
    if key==Enum.ButtonCode.KEY_MOUSE1 then
        panel.pressed=true
        for i=#panel.buttons,1,-1 do
            local b=panel.buttons[i]
            if inside(b.x,b.y,b.w,b.h) then
                local ok,err=pcall(b.action)
                if not ok then Log.Write("[Support Helper] Click: "..tostring(err)) end
                break
            end
        end
    end
    return false
end
local old_reload=script.OnPreReload
function script.OnPreReload()
    if panel.x then save_position() end
    island_cleanup()
    old_reload()
end

function script.OnUpdate()
    for _,module in ipairs(update_modules) do
        local ok,err=pcall(module.handler)
        if not ok then report_error(module.name,tostring(err)) end
    end
end
return script

end
-- SECTION: ISLAND
-- Small presentation module for Support Helper only. No external services.
local function create_support_island()
    local state={widget=nil,activity=nil,notice=nil,font=nil,height=42,last=os.clock(),hint=nil,advice=nil,camp_marker=nil}
    local api={api=2}
    state.choices={}; state.camp_rects={}; state.expansion={}
    function api:SetCampChoices(choices) state.choices=type(choices)=="table" and choices or {} end
    function api:SetSupportHint(text) state.hint=type(text)=="string" and text or nil end
    function api:SetLaneAdvice(text) state.advice=type(text)=="string" and text or nil end
    function api:SetCampMarker(position,text)
        state.camp_marker=position and {position=position,text=tostring(text or "Отвод: проверь состояние")} or nil
    end
    function api.Has(feature) return feature=="notify" or feature=="activity" or feature=="widgets" end
    function api.Notify(options)
        if type(options)~="table" or options.app~="Support Helper" then return nil,"unsupported app" end
        state.notice={title=tostring(options.title or ""),body=tostring(options.body or ""),expires=os.clock()+3}
        return 1
    end
    api.Widget={Register=function(options)
        if options.app~="Support Helper" then return nil,"unsupported app" end
        local widget={text=options.text or "OFF"}
        state.widget=widget
        return {Set=function(_,text) widget.text=tostring(text) end,
            Remove=function() if state.widget==widget then state.widget=nil end end}
    end}
    api.Activity={Start=function(options)
        if options.app~="Support Helper" then return nil,"unsupported app" end
        local activity={title=options.title or "Отвод",subtitle=options.subtitle or "",ended=false,
            touched=os.clock(),stale=options.staleAfter or 8,onEnd=options.onEnd}
        state.activity=activity
        return {IsActive=function() return not activity.ended end,
            Update=function(_,fields)
                if activity.ended then return false end
                if fields.subtitle~=nil then activity.subtitle=tostring(fields.subtitle) end
                activity.touched=os.clock(); return true
            end,
            End=function(_,fields)
                activity.ended=true
                if fields and (fields.after or 0)>0 then
                    activity.title=fields.title or activity.title
                    activity.subtitle=""; activity.expires=os.clock()+math.min(3,fields.after)
                elseif state.activity==activity then state.activity=nil end
            end}
    end}
    local function expire()
        local now=os.clock()
        if state.notice and now>=state.notice.expires then state.notice=nil end
        local activity=state.activity
        if activity and (activity.expires and now>=activity.expires
            or not activity.ended and now-activity.touched>activity.stale) then
            state.activity=nil; activity.ended=true
            if activity.onEnd then pcall(activity.onEnd,"stale") end
        end
    end
    local fit_cache,fit_count={},0
    local function fit(value,size,width)
        local str=tostring(value or "")
        if not Render.TextSize then return str end
        local key=tostring(size)..":"..tostring(width)..":"..str
        if fit_cache[key] then return fit_cache[key] end
        local result=""
        while #str>0 do
            local measured=Render.TextSize(state.font,size,str)
            if measured.x<=width then result=str; break end
            local offset=utf8 and utf8.offset(str,-1) or #str
            str=str:sub(1,(offset or #str)-1)
        end
        if fit_count>=128 then fit_cache={}; fit_count=0 end
        fit_cache[key]=result; fit_count=fit_count+1
        return result
    end
    local function draw_camp_choices(dt)
        state.camp_rects={}
        if type(Render.WorldToScreen)~="function" then return end
        local mx,my=Input.GetCursorPos()
        local active={}
        local flags=Enum.DrawFlags and Enum.DrawFlags.RoundCornersAll or 0
        for _,camp in ipairs(state.choices) do
            active[camp.id]=true
            local world=Vector(camp.position.x,camp.position.y,(camp.position.z or 0)+160)
            local point,visible=Render.WorldToScreen(world)
            if visible and point then
                local expansion=state.expansion[camp.id] or 0
                local old_width=32+208*expansion
                local hovered=mx>=point.x-old_width/2 and mx<=point.x+old_width/2
                    and my>=point.y-20 and my<=point.y+20+34*expansion
                expansion=expansion+((hovered and 1 or 0)-expansion)*math.min(1,dt*14)
                state.expansion[camp.id]=expansion
                local width,height=32+208*expansion,32+42*expansion
                local x,y=point.x-width/2,point.y-16
                Render.FilledRect(Vec2(x,y),Vec2(x+width,y+height),Color(16,22,30,240),16,flags)
                local color=camp.selected and Color(75,230,145,255) or Color(170,190,210,255)
                Render.Text(state.font,14,camp.selected and "+" or "o",Vec2(x+10,y+7),color)
                if camp.alert then
                    Render.Text(state.font,13,camp.alert,Vec2(x,y-19),camp.block and Color(255,180,62,255) or color)
                end
                if expansion>0.85 then
                    Render.Text(state.font,11,fit(camp.text or "Лагерь",11,width-45),Vec2(x+30,y+9),color)
                    Render.Text(state.font,12,"Выбрать лагерь",Vec2(x+12,y+43),Color(235,241,248,255))
                    Render.FilledRect(Vec2(x+width-52,y+39),Vec2(x+width-12,y+61),
                        camp.selected and Color(45,150,100,255) or Color(65,75,90,255),10,flags)
                    local knob=x+width-(camp.selected and 29 or 49)
                    Render.FilledRect(Vec2(knob,y+42),Vec2(knob+16,y+58),Color(235,241,248,255),8,flags)
                    state.camp_rects[#state.camp_rects+1]={x=x,y=y,w=width,h=height,
                        switch_y=y+34,toggle=camp.toggle}
                elseif hovered then
                    state.camp_rects[#state.camp_rects+1]={x=x,y=y,w=width,h=height}
                end
                if camp.selected and type(Render.Line)=="function" then
                    local box=camp.box
                    local z=camp.position.z or 0
                    local corners={Vector(box.min.x,box.min.y,z),Vector(box.max.x,box.min.y,z),
                        Vector(box.max.x,box.max.y,z),Vector(box.min.x,box.max.y,z)}
                    for i=1,4 do
                        local a,av=Render.WorldToScreen(corners[i])
                        local b,bv=Render.WorldToScreen(corners[i%4+1])
                        if av and bv then Render.Line(a,b,camp.block and Color(255,180,62,255) or Color(70,240,130,230),2) end
                    end
                end
            end
        end
        for id in pairs(state.expansion) do if not active[id] then state.expansion[id]=nil end end
    end
    local callbacks={}
    function callbacks.OnDraw()
        expire()
        if not state.widget and not state.activity and not state.notice and not state.camp_marker then state.rect=nil; return end
        local screen=Render.ScreenSize()
        local scale=math.max(0.6,math.min(1.3,screen.y/900))
        local width=math.min(420*scale,screen.x-20)
        local x,y=(screen.x-width)/2,18*scale
        local mx,my=Input.GetCursorPos()
        local hover=mx>=x and mx<=x+width and my>=y and my<=y+state.height
        local has_body=state.notice or state.activity and state.activity.subtitle~=""
        local has_details=state.hint or state.advice
        local target=has_details and (hover and 116 or 106)*scale
            or has_body and (hover and 82 or 65)*scale or 42*scale
        local now=os.clock()
        local dt=math.max(0,math.min(0.1,now-state.last)); state.last=now
        state.height=state.height+(target-state.height)*math.min(1,dt*14)
        state.rect={x=x,y=y,w=width,h=state.height}
        if not state.font then state.font=Render.LoadFont("Arial",Enum.FontCreate.FONTFLAG_ANTIALIAS,500) end
        local flags=Enum.DrawFlags and Enum.DrawFlags.RoundCornersAll or 0
        Render.FilledRect(Vec2(x,y),Vec2(x+width,y+state.height),Color(16,22,30,245),18*scale,flags)
        local label=state.widget and state.widget.text or "SUPPORT"
        local title=state.notice and state.notice.title or state.activity and state.activity.title or "Support Helper"
        local body=state.notice and state.notice.body or state.activity and state.activity.subtitle
        Render.Text(state.font,14*scale,fit(title,14*scale,width-150*scale),Vec2(x+16*scale,y+13*scale),Color(235,241,248,255))
        Render.Text(state.font,12*scale,label,Vec2(x+width-100*scale,y+14*scale),Color(118,224,176,255))
        if body and body~="" and state.height>55*scale then
            Render.Text(state.font,12*scale,fit(body,12*scale,width-32*scale),Vec2(x+16*scale,y+43*scale),Color(170,190,210,255))
        end
        local details_y=body and body~="" and 64 or 43
        if state.hint and state.height>(details_y+12)*scale then
            Render.Text(state.font,11*scale,fit(state.hint,11*scale,width-32*scale),Vec2(x+16*scale,y+details_y*scale),Color(130,205,235,255))
        end
        if state.advice and state.height>(details_y+28)*scale then
            Render.Text(state.font,10*scale,fit(state.advice,10*scale,width-32*scale),Vec2(x+16*scale,y+(details_y+17)*scale),Color(170,190,210,255))
        end
        draw_camp_choices(dt)
        local marker=state.camp_marker
        if marker and type(Render.WorldToScreen)=="function" then
            local ok,screen_pos,visible=pcall(Render.WorldToScreen,marker.position)
            if ok and visible and screen_pos and type(screen_pos.x)=="number" and type(screen_pos.y)=="number" then
                local label_text=fit(marker.text,12,width-24)
                local measured=Render.TextSize and Render.TextSize(state.font,12,label_text)
                local label_width=math.min(width-12,(measured and measured.x or 180)+20)
                local left=math.max(6,math.min(screen.x-label_width-6,screen_pos.x-label_width/2))
                local top=math.max(6,screen_pos.y-36)
                Render.FilledRect(Vec2(left,top),Vec2(left+label_width,top+26),Color(16,22,30,230),7,flags)
                Render.Text(state.font,12,fit(label_text,12,label_width-16),Vec2(left+8,top+6),Color(235,241,248,255))
            end
        end
    end
    function callbacks.OnKeyEvent(data)
        if type(data)~="table" or not Enum.EKeyEvent then return true end
        local x,y=Input.GetCursorPos()
        if data.event==Enum.EKeyEvent.EKeyEvent_KEY_UP and state.camp_pressed==data.key then
            state.camp_pressed=nil; return false
        end
        if data.key==Enum.ButtonCode.KEY_MOUSE1 or data.key==Enum.ButtonCode.KEY_MOUSE2 then
            for _,rect in ipairs(state.camp_rects) do
                if x>=rect.x and x<=rect.x+rect.w and y>=rect.y and y<=rect.y+rect.h then
                    if data.event==Enum.EKeyEvent.EKeyEvent_KEY_DOWN then
                        state.camp_pressed=data.key
                        if data.key==Enum.ButtonCode.KEY_MOUSE1 and rect.toggle and y>=rect.switch_y then
                            local ok,err=pcall(rect.toggle)
                            if not ok then
                                state.notice={title="Не удалось выбрать лагерь",body=tostring(err),expires=os.clock()+4}
                                if os.clock()>=(state.next_click_error or -math.huge) then
                                    state.next_click_error=os.clock()+5
                                    Log.Write("[Support Helper] Camp selection: "..tostring(err))
                                end
                            end
                        end
                    end
                    return false
                end
            end
        end
        local r=state.rect
        if not r then return true end
        local inside=x>=r.x and x<=r.x+r.w and y>=r.y and y<=r.y+r.h
        local mouse=data.key==Enum.ButtonCode.KEY_MOUSE1 or data.key==Enum.ButtonCode.KEY_MOUSE2
        if not mouse then return true end
        if data.event==Enum.EKeyEvent.EKeyEvent_KEY_UP and state.pressed==data.key then state.pressed=nil; return false end
        if not inside then return true end
        if data.event==Enum.EKeyEvent.EKeyEvent_KEY_DOWN then
            state.pressed=data.key
            if data.key==Enum.ButtonCode.KEY_MOUSE2 then
                if state.notice then state.notice=nil
                elseif state.activity then
                    local activity=state.activity; activity.ended=true; state.activity=nil
                    if activity.onEnd then pcall(activity.onEnd,"dismissed") end
                end
            end
        end
        return false
    end
    function callbacks.OnGameEnd() state.activity=nil; state.notice=nil; state.rect=nil; state.pressed=nil; state.hint=nil; state.advice=nil; state.camp_marker=nil; state.choices={}; state.camp_rects={}; state.expansion={}; state.camp_pressed=nil end
    function callbacks.OnPreReload() state.widget=nil; callbacks.OnGameEnd() end
    return api,callbacks
end

-- SECTION: DISPATCH
local owned_sdk
-- One Umbrella callback table for two isolated feature modules.
local function compose(support,island)
    local result={}
    local names={}
    for name,fn in pairs(support) do if type(fn)=="function" and name:sub(1,2)=="On" then names[name]=true end end
    for name,fn in pairs(island or {}) do if type(fn)=="function" and name:sub(1,2)=="On" then names[name]=true end end
    local logged={}
    local function call(module,name,...)
        if not module or type(module[name])~="function" then return true,nil end
        local ok,value=pcall(module[name],...)
        if not ok then
            local message=name..": "..tostring(value)
            local key=tostring(module)..":"..name
            local now=os.clock()
            if not logged[key] or now-logged[key]>=5 then
                logged[key]=now; Log.Write("[Support Bundle] "..message)
            end
            return false,nil
        end
        return true,value
    end
    for name in pairs(names) do
        local event=name
        result[event]=function(...)
            local input=event=="OnKeyEvent" or event=="OnPrepareUnitOrders" or event=="OnAddUnitOrder"
            if event=="OnScriptsLoaded" then
                local ok=call(island,event,...)
                if not ok and owned_sdk and SupportHelperIsland==owned_sdk then SupportHelperIsland=nil end
                return select(2,call(support,event,...))
            end
            local _,first=call(support,event,...)
            if input and first==false then return false end
            local _,second=call(island,event,...)
            if event=="OnPreReload" and owned_sdk and SupportHelperIsland==owned_sdk then SupportHelperIsland=nil end
            if input then return second~=false end
            if first~=nil then return first end
            return second
        end
    end
    return result
end

-- Check once per script load. The installed version runs until the next reload.
local function check_release()
    local current=RELEASE_VERSION
    local base="https://raw.githubusercontent.com/Senkav/support-toolkit/main/"
    if not (HTTP and HTTP.Request and debug and debug.getinfo and io and io.open and os and os.rename and load) then return end
    local source=debug.getinfo(1,"S").source
    local path=source and source:match("^@(.+%.lua)$")
    if not path then return end
    local function log(message)
        if Log and Log.Write then Log.Write("[Support Toolkit] "..message) end
    end
    local function fetch(file,callback)
        local ok,sent=pcall(HTTP.Request,"GET",base..file,{timeout=10},function(res)
            if res and tonumber(res.code)==200 and type(res.response)=="string" then
                local safe,err=pcall(callback,res.response)
                if not safe then log(tostring(err)) end
            end
        end,"support_toolkit_"..file)
        if not ok or sent==false then log("Проверка обновления недоступна") end
    end
    fetch("latest.txt",function(manifest)
        local version,size,checksum=manifest:match("^(%d+) (%d+) (%x%x%x%x%x%x%x%x)%s*$")
        version,size=tonumber(version),tonumber(size)
        if not version or version<=current or not size or size>2000000 then return end
        fetch("support_toolkit.lua",function(body)
            if #body~=size or tonumber(body:match("^%-%- Support Helper v(%d+):"))~=version then return end
            local hash=2166136261
            for i=1,#body do hash=((hash ~ body:byte(i))*16777619) & 0xffffffff end
            if string.format("%08x",hash)~=checksum or not load(body,"@support_toolkit","t",{}) then return end
            local old=io.open(path,"rb")
            if not old then return end
            local header=old:read("*l")
            old:close()
            if tonumber((header or ""):match("^%-%- Support Helper v(%d+):"))~=current then return end
            local tmp,backup=path..".tmp",path..".v"..current..".bak"
            local out=io.open(tmp,"wb")
            if not out then return end
            local written=out:write(body)
            local closed=out:close()
            if not written or not closed then os.remove(tmp); return end
            local original=io.open(path,"rb")
            local bytes=original and original:read("*a")
            if original then original:close() end
            local copy=bytes and io.open(backup,"wb")
            if not copy then os.remove(tmp); return end
            local saved=copy:write(bytes)
            local finished=copy:close()
            if not saved or not finished then os.remove(tmp); return end
            if not os.rename(tmp,path) then
                -- Some runtimes only support rename to an unused destination.
                local previous=backup..".pending"
                local pending=io.open(previous,"rb")
                if pending then pending:close() end
                if pending or not os.rename(path,previous) then
                    os.remove(tmp); log("Замена недоступна. Текущая версия сохранена."); return
                end
                if not os.rename(tmp,path) then
                    local restored=os.rename(previous,path)
                    os.remove(tmp)
                    log(restored and "Обновление отменено. Предыдущая версия восстановлена."
                        or "Не удалось восстановить файл. Резервная копия: "..backup)
                    return
                end
                os.remove(previous)
            end
            log("Установлена v"..version..". Вступит в силу при следующей загрузке скриптов.")
        end)
    end)
end
pcall(check_release)

local sdk,island_callbacks=create_support_island()
SupportHelperIsland=sdk
owned_sdk=sdk
local support_callbacks=load_support()
return compose(support_callbacks,island_callbacks)

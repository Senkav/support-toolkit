local widgets = {}
local group = {}
function group:Create() return self end
function group:Label() end
function group:Switch(name, default) local w={value=default}; function w:Get() return self.value end; function w:Set(v) self.value=v end; function w:ToolTip() end; widgets[name]=w; return w end
function group:Combo(name, items, default) local w={value=default}; function w:Get() return self.value end; function w:Set(v) self.value=v end; function w:Update() end; function w:ToolTip() end; widgets[name]=w; return w end
function group:Slider(name, a, b, default) return self:Combo(name, {}, default) end
function group:Bind(name) local w={down=false,pressed=false}; function w:IsDown() return self.down end; function w:IsPressed() local v=self.pressed; self.pressed=false; return v end; function w:ToolTip() end; widgets[name]=w; return w end
Menu={Create=function() return group end}
Enum={ButtonCode={KEY_NONE=0},UnitOrder={DOTA_UNIT_ORDER_CAST_TARGET=1,DOTA_UNIT_ORDER_CAST_POSITION=2,DOTA_UNIT_ORDER_CAST_NO_TARGET=3,DOTA_UNIT_ORDER_ATTACK_TARGET=4,DOTA_UNIT_ORDER_STOP=5},ModifierState={MODIFIER_STATE_INVULNERABLE=1,MODIFIER_STATE_MAGIC_IMMUNE=2,MODIFIER_STATE_DEBUFF_IMMUNE=3},DamageTypes={DAMAGE_TYPE_MAGICAL=1,DAMAGE_TYPE_PHYSICAL=2,DAMAGE_TYPE_PURE=3},PlayerOrderIssuer={DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY=1}}
local me={team=1,hp=1000}
local enemy,ally,player={team=2,hp=95},{team=1,hp=1000},{player=true}
local spell={owner=me,name='demo_bolt',damage=100}
Entity={IsEntity=function(e) return e~=nil end,IsHero=function(e) return e==me or e==enemy or e==ally end,IsAbility=function(e) return e==spell end,IsPlayer=function(e) return e==player end,IsAlive=function(e) return e.hp>0 end,IsSameTeam=function(a,b) return a.team==b.team end,GetIndex=function(e) return e==me and 1 or e==ally and 2 or 3 end,GetHealth=function(e) return e.hp end,GetAbsOrigin=function() return {Distance2D=function() return 100 end} end}
Entity.GetMaxHealth=function() return 1000 end
Entity.RecursiveGetOwner=function() return player end
NPC={IsIllusion=function() return false end,IsVisible=function() return true end,HasState=function() return false end,GetUnitName=function() return 'npc_dota_hero_test' end,GetHealthRegen=function() return 0 end,GetMagicalArmorDamageMultiplier=function() return 1 end,GetBarriers=function() return nil end,GetAbilityByIndex=function() return nil end}
NPC.IsMeepoClone=function() return false end
Hero={GetReplicatingOtherHeroModel=function() return nil end}
Heroes={GetAll=function() return {me,ally,enemy} end,GetLocal=function() return me end}
Players={GetLocal=function() return player end}
GameRules={GetGameTime=function() return 1 end}
Ability={GetOwner=function(a) return a.owner end,GetName=function(a) return a.name end,GetDamage=function(a) return a.damage end,GetDamageType=function() return 1 end,GetCastPoint=function() return 0.1 end,GetSpecialValueFor=function(a,key) return a[key] or 0 end}
Log={Write=print}
local events,clock={},620
GameRules.GetGameTime=function()return clock end
GameRules.GetDOTATime=GameRules.GetGameTime
os.clock=GameRules.GetGameTime
local fort={team=1,hp=1000,name="npc_dota_goodguys_fort"}
local wolf={team=2,hp=100,name="npc_dota_lycan_wolf1"}
NPCs={GetAll=function()return {fort,wolf}end}
Towers={GetAll=function()return {}end}
Entity.GetAbsOrigin=function(h)return {x=h==enemy and 8000 or 0,y=0,z=0}end
NPC.GetUnitName=function(h)return h.name or "npc_dota_hero_test" end
Player={GetTeamPlayer=function()return {networth=3000}end}
local bundle=assert(loadfile("support_toolkit.lua"))()
for name,w in pairs(widgets) do if type(w.value)=="boolean" then w.value=false end end
widgets["Post-lane map plan"].value=true
for name,w in pairs(widgets) do if name:lower():find("island") and type(w.value)=="boolean" then w.value=true end end
function SupportHelperIsland:SetSupportHint(x)events.hint=x end
function SupportHelperIsland:SetLaneAdvice(x)events.reason=x end
bundle.OnEntityHurt({source=wolf,target=fort,damage=31})
bundle.OnUpdate()
assert(events.hint=="Защищай трон" and events.reason=="Трон только что получил урон", tostring(events.hint).."/"..tostring(events.reason))
clock=clock+4;bundle.OnUpdate();assert(events.hint~="Защищай трон")
local scroll={name="item_tpscroll"}
local modifier,channel=false,false
NPC.HasModifier=function(h,name)return h==me and modifier and name=="modifier_teleporting" end
NPC.GetItemByIndex=function(h,slot)if h==me and slot==15 then return scroll end end
Ability.IsChannelling=function()return channel end
Ability.IsReady=function()return true end
Ability.IsCastable=function()return true end
Entity.GetAbsOrigin=function(h)return {x=h==me and 5000 or h==enemy and 9000 or 0,y=0,z=0}end
local checks=0
for _,name in ipairs({"npc_dota_goodguys_fort","npc_dota_goodguys_melee_rax_mid","npc_dota_goodguys_tower3_mid"}) do
    fort.name=name;Towers.GetAll=function()return name:find("_tower") and {fort} or {} end
    for _,pressured in ipairs({true,false}) do
        for mode=1,5 do
            clock=clock+5
            scroll.name=mode==4 and "item_other" or "item_tpscroll"
            modifier=mode==2 or mode==5
            channel=mode==3 or mode==4 or mode==5
            bundle.OnEntityHurt({source=wolf,target=fort,damage=21})
            if pressured then bundle.OnEntityHurt({source=enemy,target=me,damage=10}) end
            bundle.OnUpdate()
            local active=events.hint and events.hint:find("Идёт TP",1,true)~=nil
            assert(active==(mode==2 or mode==3 or mode==5),name.." / "..mode.." / "..tostring(events.hint))
            assert(events.reason and events.reason:find("урон"),tostring(events.reason))
            checks=checks+1
        end
    end
end
assert(checks==30)
bundle.OnGameEnd();assert(events.reason==nil and events.hint==nil)
print("Complete bundle: hurt -> update -> island -> expiry -> game end OK")

clock=clock+6
modifier=false;channel=false;NPCs.GetAll=function()return {}end;Towers.GetAll=function()return {}end
Entity.GetAbsOrigin=function(h)return {x=h==enemy and 500 or 0,y=0,z=0}end
local affected=ally
NPC.GetModifiers=function(h)return h==affected and {"modifier_abaddon_borrowed_time"} or {} end
Modifier={GetName=function(m)return m end}
bundle.OnUpdate();assert(events.hint=="Пока Абаддон впереди, прикрой второго союзника")
clock=clock+1;affected=enemy;bundle.OnUpdate();assert(events.hint=="Переключите урон с Абаддона на другую цель")
clock=clock+1;affected=nil;bundle.OnUpdate();assert(not (events.reason or ""):find("Borrowed Time"))
print("Complete bundle: visible effect -> ally/enemy island instructions -> removal OK")

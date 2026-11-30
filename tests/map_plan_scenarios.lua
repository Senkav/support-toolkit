local src=assert(io.open("support_toolkit.lua")):read("*a")
local code=assert(src:match("(%-%- Post%-lane map advice.-)local function island_update"))
local enabled,now=true,590
local function unit(x,team,name)return {x=x,y=0,team=team,name=name,live=true}end
local me=unit(0,1,"npc_dota_hero_oracle")
local carry=unit(2200,1,"npc_dota_hero_mars");carry.hero=true
local foe=unit(2500,2,"axe");foe.hero=true
local other=unit(2700,2,"lina");other.hero=true
local tower=unit(0,1,"npc_dota_goodguys_tower1_mid")
local a,b=unit(100,2,"wave"),unit(120,2,"wave");a.wave=true;b.wave=true
local rosh=unit(2200,3,"npc_dota_roshan")
local heroes={me,carry,foe,other}
local units={a,b};local towers={tower}
local function alive(u)return u and u.live end
local env={ui={},script={OnGameEnd=function()end},group={Switch=function()return {Get=function()return enabled end}end},
    optional=function(f,...)if f then return f(...) end end,alive=alive,valid=alive,pull_visible=function(u)return alive(u) and not u.hidden end,
    same=rawequal,pull_distance=function(p,q)return math.abs(p.x-q.x)end,
    Heroes={GetAll=function()return heroes end,GetLocal=function()return me end},GameRules={GetGameTime=function()return now end},
    NPCs={GetAll=function()return units end},Towers={GetAll=function()return towers end},
    Entity={GetAbsOrigin=function(u)return u end,IsSameTeam=function(x,y)return x.team==y.team end,IsHero=function(u)return u.hero end},
    NPC={GetUnitName=function(u)return u.name end,IsIllusion=function(u)return u.illusion or false end,IsLaneCreep=function(u)return u.wave end,
    GetAbilityByIndex=function(u,i)if i==0 then return u end end,GetMana=function()return 100 end},
    Ability={IsUltimate=function()return true end,IsPassive=function()return false end,IsCastable=function()return true end,IsReady=function(u)return u.ready end},
    chosen_carry=function()return carry end,update_roster=function()end,
    report_error=function(_,e)error(e)end}
local tick;env.register_update=function(_,f)tick=f end
local path_code=assert(src:match("(local function approach_time.-)local function tower_wave"))
local plan=assert(load(path_code..code.." return map_plan",nil,"t",setmetatable(env,{__index=_G})))()
local function step()now=now+1;tick();return plan.task and plan.task.key end
local function hurt(u)env.script.OnEntityHurt({source=carry,target=u,damage=20})end
assert(not step());now=601;assert(step()==tower.name)
carry.x=500;assert(step()=="standby")
tower.team=2;tower.name="npc_dota_badguys_tower2_mid";a.team=1;b.team=1;carry.x=1100;step()
carry.x=950;carry.ready=false;assert(step()=="standby")
carry.x=780;carry.ready=true;assert(step());assert(plan.task.score==62)
hurt(tower);assert(step() and plan.task.score>87)
hurt(rosh);assert(step()=="roshan")
tower.team=1;tower.name="npc_dota_goodguys_tower3_mid";a.team=2;b.team=2
assert(step()==tower.name and plan.task.score>=100)
towers={};carry.x=2300;hurt(a);assert(step()=="cover")
foe.hidden=true;other.hidden=true;foe.x=10000;assert(step()=="cover")
now=now+14;hurt(a);assert(step()=="standby")
units={a,b,unit(0,1,"npc_dota_goodguys_fort")};assert(step()=="throne")
env.Entity.IsAlive=function(h)return h.live end
env.NPC.GetItemByIndex=function(h,slot)return slot==0 and h.item or slot==15 and h.tp end
env.Ability.GetName=function(i)return i.name end
local friend=unit(300,1,"puck");friend.hero=true
local function item(name)return {name=name,ready=true}end
heroes={me,carry,friend,foe,other};carry.x=350;foe.live=false;other.live=false
tower.team=2;tower.name="npc_dota_badguys_tower2_mid";a.team=1;b.team=1;towers={tower};units={a,b}
assert(step():match("^window"))
rosh.x=200;units={rosh};assert(step()=="rosh_window")
local endfort=unit(50,2,"npc_dota_badguys_fort");units={a,endfort};assert(step()=="finish")
units={};towers={};foe.live=true;other.live=true;me.item=item("item_smoke_of_deceit");assert(step()=="smoke")
env.NPC.HasModifier=function(h)return h==me and me.smoked end;me.smoked=true;assert(step()=="smoked")
me.smoked=false;me.item=nil;foe.hidden=false;foe.x=800;foe.item=item("item_blink");friend.x=5000
a.team=2;hurt(a);assert(step()=="blink_threat")
env.script.OnEntityHurt({source=foe,target=carry,damage=20});assert(step()=="save_core")
now=now+6;friend.x=300
env.script.OnEntityHurt({source=foe,target=friend,damage=20});assert(step()=="fight")
carry.live=false;friend.live=false;assert(step()=="regroup")
local fort=unit(5000,1,"npc_dota_goodguys_fort");foe.x=5000;units={fort};assert(step()=="throne" and plan.task.reason:find("TP недоступен"))
me.tp=item("item_tpscroll");assert(step()=="throne" and plan.task.label:find("TP"))
units={};carry.live=true;friend.live=true;carry.x=4200;friend.x=4000
tower.team=1;tower.name="npc_dota_goodguys_tower1_mid";towers={tower}
a.team=2;b.team=2;units={a,b};foe.x=350;other.x=400;other.hidden=false
assert(step()=="yield"..tower.name)
carry.x=400;friend.x=450;assert(step()==tower.name)
env.Entity.GetHealth=function()return 200 end;env.Entity.GetMaxHealth=function()return 1000 end
assert(step()=="disengage")
-- A single hit is insufficient to redirect a TP; healing cancels the forecast.
env.Entity.GetHealth=function(u)return u.hp or 1000 end
tower.name="npc_dota_goodguys_tower3_mid";tower.x=5000;foe.x=5000
tower.hp=900;step();tower.hp=550;step();assert(not plan.task.label:find("отход"))
tower.hp=200;step();assert(plan.task.label:find("отход"))
tower.hp=250;step();assert(not plan.task.label:find("отход"))
-- Last sighting forbids a free wave until the short danger window expires.
tower.name="npc_dota_goodguys_tower1_mid";tower.x=0;foe.x=400;other.x=4000;carry.x=3000;friend.x=3000
step();foe.hidden=true;assert(step()~=tower.name);now=now+7;assert(step()==tower.name)
-- Arriving changes the action; small movement at the boundary keeps the current advice.
towers={};units={rosh};rosh.x=1700;carry.x=1700;hurt(rosh);assert(step()=="roshan" and not plan.task.at_goal)
me.x=550;assert(step()=="roshan" and plan.task.at_goal)
me.x=400;assert(step()=="roshan" and plan.task.at_goal)
me.x=250;assert(step()=="roshan" and not plan.task.at_goal)
me.live=false;assert(not step() and not next(plan.actions))
me.live=true
-- Roshan is possible, but the first tower hit commits the team to a real objective.
me.x=0;carry.x=120;friend.x=900;rosh.x=850
foe.live=false;other.live=false;tower.team=2;tower.name="npc_dota_badguys_tower3_mid"
tower.x=0;a.team=1;b.team=1;towers={tower};units={rosh,a,b}
assert(step()=="rosh_window")
hurt(tower);assert(step()~="rosh_window" and plan.task.reason:find("бьёт"))
-- A single split attacker at Roshan ties on count; a second attacker wins.
env.script.OnEntityHurt({source=friend,target=rosh,damage=20});step();assert(plan.task.reason:find("бьёт мид"))
local third=unit(900,1,"rubick");third.hero=true;heroes[#heroes+1]=third
env.script.OnEntityHurt({source=third,target=rosh,damage=20});assert(step()=="roshan")
-- Reviving removes the post-fight advantage even if the enemy respawns outside vision.
foe.live=true;foe.hidden=true;assert(step()=="return"..tower.name)
now=now+6;assert(step()~="return"..tower.name)
-- A visible threat changes the pit instruction and leaving the pit drops the stale hit.
towers={};carry.x=850;hurt(rosh);foe.hidden=false;foe.x=1000
assert(step()=="roshan" and plan.task.reason:find("виден враг"))
carry.x=1350;assert(step()~="roshan")
-- Core retreats while still well inside the tower radius, then commits again.
towers={tower};units={a,b};foe.live=false;carry.x=150;step();hurt(tower);step()
carry.x=500;assert(step()=="standby")
carry.x=300;assert(step():match("^window"))
-- Equal planar distances on opposite sides of the tower, variable ground heights.
tower.x=0;me.x=-300;carry.x=300;local heights={[0]=128,[-300]=0,[300]=128}
env.World={GetGroundZ=function(x,y)return heights[x] end}
hurt(tower);step();assert(plan.task.reason:find("ты ниже"))
heights[-300]=128;heights[300]=0;step();assert(plan.task.reason:find("снизу"))
heights[-300]=64;heights[300]=64;step();assert(plan.task.reason=="Союзник бьёт мид-Т3")
heights[300]=0/0;step();assert(plan.task.reason=="Союзник бьёт мид-Т3")
local target=me
env.Tower={GetAttackTarget=function(t)return target end}
units={};assert(step()=="aggro"..tower.name)
target=carry;assert(step()=="core_aggro"..tower.name)
target=a;assert(step()=="standby")
target=me;tower.hidden=true;assert(step()=="standby")
tower.hidden=false;env.Tower=nil;env.World=nil;assert(step()=="standby")
tower.name="npc_dota_badguys_tower4";env.Tower={GetAttackTarget=function()return me end}
assert(step():match("^aggro") and plan.task.reason:find("Т4"))
-- Actual path to a support position and the choice of teleport destination.
env.Tower=nil;env.World=nil;foe.live=true;foe.hidden=false;foe.x=5000;me.x=0
carry.x=1550;friend.x=5500;towers={};units={};me.tp=nil
env.NPC.GetMoveSpeed=function()return 300 end
env.GridNav={BuildPath=function(from,to)return {to} end}
local function hit_core()env.script.OnEntityHurt({source=foe,target=carry,damage=10})end
hit_core();assert(step()=="save_core" and plan.task.reason:find("3 с"))
env.GridNav.BuildPath=function(from,to)return {unit(-2000,1,""),to} end
assert(step()~="save_core")
env.GridNav.BuildPath=function()return {unit(100,1,"")} end
hit_core();assert(step()~="save_core")
carry.x=4900;me.tp=item("item_tpscroll");tower.team=1;tower.x=4900;tower.name="npc_dota_goodguys_tower1_top"
local farther=unit(4300,1,"npc_dota_goodguys_tower1_mid")
towers={farther,tower};hit_core();assert(step()=="tp_help"..tower.name)
tower.live=false;assert(step()=="tp_help"..farther.name)
me.tp.ready=false;assert(not step():match("^tp_help"));me.tp.ready=true
foe.x=500;hit_core();assert(not step():match("^tp_help"))
foe.x=5000;hit_core();assert(step()=="tp_help"..farther.name)
now=now+4;assert(not step():match("^tp_help"))
-- Quiet map: a core and ally move with a wave before it reaches the tower.
env.script.OnGameEnd();me.x=3800;carry.x=2200;friend.x=2100;third.x=7000
tower.live=true;tower.team=2;tower.x=0;tower.name="npc_dota_badguys_tower2_top"
foe.live=true;other.live=true;foe.x=8000;other.x=8000
towers={tower};a.team=1;b.team=1;a.x=1900;b.x=1600;units={a,b}
assert(step()=="standby")
carry.x=2040;assert(step()=="stage"..tower.name and not plan.task.at_goal)
me.x=2450;assert(step()=="stage"..tower.name and plan.task.at_goal)
carry.x=2220;assert(step()=="standby")
carry.x=2050;friend.x=4800;assert(step()=="standby")
friend.x=2100;carry.x=1900;units={a};assert(step()=="standby")
units={a,b};carry.x=1700;assert(step()=="stage"..tower.name)
now=now+4;assert(step()=="standby")
-- A wave has an owner before that core enters the old static radius.
env.script.OnGameEnd();tower.team=1;tower.name="npc_dota_goodguys_tower2_top"
me.x=700;carry.x=2350;friend.x=5500;third.x=6000
a.team=2;b.team=2;a.x=200;b.x=300;assert(step()==tower.name)
carry.x=2070;assert(step()=="standby")
carry.x=2290;assert(step()==tower.name)
-- Losing a fight redirects the support from Roshan to a concrete defensive task.
friend.live=false;third.live=false;carry.x=3500;rosh.x=3500;hurt(rosh)
assert(step()=="hold_wave"..tower.name)
me.x=2200;assert(step()=="regroup" and plan.task.label:find("mars"))
me.x=3400;assert(step()=="regroup" and plan.task.label:find("Держись"))
foe.x=3500;assert(step()=="regroup" and plan.task.label:find("башней"))
friend.live=true;third.live=true;hurt(rosh);assert(step()=="roshan")
-- Advance after a confirmed tower death only on the same lane and with a group.
env.script.OnGameEnd();me.x=1800;carry.x=2200;friend.x=2250;third.x=7000
foe.x=8000;other.x=8000;tower.team=2;tower.name="npc_dota_badguys_tower2_mid";tower.x=2100;tower.live=true
local next_tower=unit(0,2,"npc_dota_badguys_tower3_mid")
units={a,b};a.x=1850;b.x=1650;a.team=1;b.team=1
towers={tower,next_tower};hurt(tower);step()
tower.hidden=true;carry.x=2020;towers={next_tower};assert(step()~="stage"..next_tower.name)
tower.live=false;carry.x=1880;assert(step()=="stage"..next_tower.name and plan.task.label:find("Дождись пачки"))
carry.x=2100;assert(step()~="stage"..next_tower.name)
next_tower.name="npc_dota_badguys_tower3_top";carry.x=1950;assert(step()~="stage"..next_tower.name)
next_tower.name="npc_dota_badguys_tower3_mid";carry.x=1800;units={a};assert(step()~="stage"..next_tower.name)
units={a,b};now=now+19;carry.x=1650;assert(step()~="stage"..next_tower.name)
env.script.OnGameEnd();me.x=0;carry.x=300;friend.x=450;rosh.x=300
towers={};units={rosh};foe.x=8000;other.x=8000
env.Item={GetCurrentCharges=function(i)return i.charges end,GetSecondaryCharges=function(i)return i.secondary end}
env.Ability.GetToggleState=function(i)return i.mode end
me.item=item("item_ward_dispenser");me.item.mode=false;me.item.secondary=1
hurt(rosh);assert(step()=="roshan" and plan.task.label:find("обзор"))
local obs=unit(500,1,"npc_dota_observer_wards");units={rosh,obs}
assert(step()=="roshan" and not plan.task.label:find("обзор"))
obs.team=2;me.item.secondary=0;assert(step()=="roshan" and not plan.task.label:find("обзор"))
foe.x=500;hurt(rosh);carry.x=650;assert(step()=="pit_exit")
hurt(rosh);assert(step()=="roshan");carry.x=950;assert(step()=="pit_exit")
foe.x=6000;assert(step()~="pit_exit")
tower.live=true;tower.team=1;tower.name="npc_dota_goodguys_tower3_mid";tower.x=500
towers={tower};units={a,b};a.team=2;b.team=2;a.x=400;b.x=450
carry.x=500;friend.x=500;me.x=4200
assert(step()~=tower.name);friend.x=3500;assert(step()==tower.name)
friend.x=500;foe.x=550;assert(step()==tower.name)
env.script.OnGameEnd();tower.hidden=false;tower.team=2;tower.name="npc_dota_badguys_tower3_mid";tower.x=0
me.x=200;carry.x=620;friend.x=800;foe.x=5000;other.x=6000
units={a,b};a.team=1;b.team=1;a.x=1200;b.x=1400
assert(step()=="hg_wait"..tower.name)
units={a};assert(step()~="hg_wait"..tower.name)
units={a,b};a.x=300;b.x=250;carry.item=item("item_aegis");hurt(tower)
assert(step()=="aegis"..tower.name)
carry.item=nil;assert(step()~="aegis"..tower.name)
foe.x=1100;carry.x=980;assert(step()=="hg_exit"..tower.name)
me.x=1300;assert(step()~="hg_exit"..tower.name)
me.x=200;now=now+6;assert(step()~="hg_exit"..tower.name)
-- Ten smoke/vision regressions, with one changed input per assertion.
env.script.OnGameEnd();towers={};units={};me.x=0;carry.x=300;friend.x=400;third.x=6000
foe.x=5000;other.x=6000;me.item=item("item_smoke_of_deceit")
env.NPC.HasModifier=function(h)return h.smoked==true end
me.hp=300;assert(step()~="smoke") -- 1: low support HP
me.hp=1000;friend.hp=250;assert(step()~="smoke") -- 2: wounded partner
friend.hp=1000;assert(step()=="smoke");foe.x=800;step();foe.hidden=true
assert(step()~="smoke");now=now+6;assert(step()=="smoke") -- 3: fog memory expires
carry.smoked=true;assert(step()=="smoke_follow") -- 4: ally already used smoke
carry.smoked=false;me.smoked=true;carry.x=2000;friend.x=2400
assert(step()=="smoke_alone") -- 5: alone
carry.x=900;assert(step()=="smoke_gap") -- 6: group out of position
foe.hidden=false;foe.x=1100;assert(step()=="smoke_contact") -- 7: visible contact
me.item=item("item_ward_observer");me.item.charges=1;foe.x=5000;now=now+6
rosh.x=300;carry.x=300;units={rosh};hurt(rosh)
assert(step()=="roshan" and not plan.task.label:find("обзор")) -- 8: ward during smoke
me.smoked=false;me.hp=300;assert(step()=="roshan" and not plan.task.label:find("обзор")) -- 9: wounded warder
me.hp=1000;foe.x=500;step();foe.hidden=true;hurt(rosh)
assert(step()=="roshan" and not plan.task.label:find("обзор")) -- 10: recently contested pit
now=now+6;hurt(rosh);assert(step()=="roshan" and plan.task.label:find("обзор"))
-- Independent map snapshots for v62. Start with no cooldowns or inherited combat.
local function scene()
    env.script.OnGameEnd()
    me.hero=true;heroes={me,carry,friend,foe,other};units={};towers={}
    for _,h in ipairs(heroes) do
        h.hp=1000;h.mana=800;h.live=true;h.hidden=false;h.item=nil;h.tp=nil;h.buff=nil
    end
    me.x=0;carry.x=300;friend.x=500;foe.x=6000;other.x=7000
    env.Entity.GetHealth=function(h)return h.hp or 1000 end
    env.Entity.GetMaxHealth=function()return 1000 end
    env.NPC.GetMana=function(h)return h.mana end
    env.NPC.GetMaxMana=function()return 1000 end
    env.NPC.HasModifier=function(h,name)return h.buff==name end
    tower.live=true;tower.hidden=false;tower.hp=1000;tower.x=0;tower.team=1
    tower.name="npc_dota_goodguys_tower1_mid"
    a.x=200;b.x=300;a.team=2;b.team=2;rosh.x=350
end
local function damage(h)env.script.OnEntityHurt({source=foe,target=h,damage=20})end
scene();me.hp=300;me.item=item("item_flask");assert(step()=="heal_self")
me.buff="modifier_flask_healing";assert(step()=="heal_active")
scene();me.mana=100;me.item=item("item_clarity");assert(step()=="clarity_self")
me.buff="modifier_clarity_potion";assert(step()=="mana_active")
scene();carry.mana=100;me.mana=100;me.item=item("item_arcane_boots");assert(step()=="arcane_pair")
local function smoke()scene();me.item=item("item_smoke_of_deceit") end
smoke();me.mana=100;assert(step()~="smoke")
smoke();damage(me);assert(step()~="smoke")
smoke();carry.mana=100;assert(step()~="smoke")
smoke();damage(carry);assert(step()~="smoke")
scene();me.buff="modifier_smoke_of_deceit";carry.x=5000;friend.x=5000;foe.x=900
assert(step()=="smoke_solo_contact")
carry.x=300;other.x=800;local extra=unit(850,2,"lion");extra.hero=true;heroes[#heroes+1]=extra
assert(step()=="smoke_outnumbered")
scene();friend.live=false;third.live=false;heroes[#heroes+1]=third
carry.x=3300;foe.x=3300;step();foe.hidden=true;assert(step()=="regroup" and not plan.task.label:find("mars"))
scene();units={rosh};foe.x=350;step();foe.hidden=true;other.live=false
local dead=unit(0,2,"pugna");dead.hero=true;dead.live=false;heroes[#heroes+1]=dead
assert(step()~="rosh_window");now=now+6;assert(step()=="rosh_window")
me.hp=300;assert(step()~="rosh_window")
scene();units={rosh};me.x=4000;friend.x=5000;foe.x=500;other.x=600;hurt(rosh)
assert(step()=="roshan" and plan.task.reason:find("перевес"))
me.x=0;me.hp=300;assert(step()=="roshan" and plan.task.label:find("Отойди"))
scene();units={rosh};me.item=item("item_ward_observer");me.item.charges=1;damage(me);hurt(rosh)
assert(step()=="roshan" and not plan.task.label:find("обзор"))
local function teleport()
    scene();tower.x=5000;carry.x=5000;foe.x=5100;me.tp=item("item_tpscroll");towers={tower};damage(carry)
end
teleport();me.hp=300;assert(not step():match("^tp_help"))
teleport();damage(me);assert(not step():match("^tp_help"))
teleport();other.x=700;step();other.hidden=true;assert(not step():match("^tp_help"))
teleport();tower.hp=90;assert(not step():match("^tp_help"))
local function wave()
    scene();friend.x=5000;carry.x=4500;units={a,b};towers={tower};me.x=1900
end
wave();me.buff="modifier_smoke_of_deceit";assert(step()~=tower.name)
wave();damage(me);assert(step()~=tower.name)
wave();me.hp=300;assert(step()~=tower.name)
local function stage()
    scene();tower.team=2;tower.name="npc_dota_badguys_tower2_mid";towers={tower}
    a.team=1;b.team=1;a.x=1800;b.x=1600;units={a,b};carry.x=2300;friend.x=2100;step();carry.x=2050
end
stage();me.hp=300;assert(step()~="stage"..tower.name)
stage();me.mana=100;assert(step()~="stage"..tower.name)
stage();foe.x=400;other.x=650;assert(step()~="stage"..tower.name)
scene();tower.team=2;tower.name="npc_dota_badguys_tower2_mid";towers={tower}
a.team=1;b.team=1;units={a,b};foe.x=500;step();foe.hidden=true;other.live=false;heroes[#heroes+1]=dead
assert(not step():match("^window"));now=now+6;assert(step():match("^window"))
scene();local eft=unit(350,2,"npc_dota_badguys_fort");a.team=1;units={eft,a}
foe.x=300;other.x=500;extra.x=400;heroes[#heroes+1]=extra
for i=1,2 do local h=unit(0,2,"dead");h.hero=true;h.live=false;heroes[#heroes+1]=h end
assert(step()~="finish");extra.x=4000;assert(step()=="finish")
for _,name in ipairs({"item_overwhelming_blink","item_swift_blink","item_arcane_blink"}) do
    scene();friend.x=4000;foe.x=600;foe.item=item(name);a.team=2;hurt(a);assert(step()=="blink_threat")
end
scene();me.mana=50;me.item=item("item_clarity");units={unit(300,1,"npc_dota_goodguys_fort")};foe.x=300;assert(step()=="throne")
-- v63: ten independently varied situations for each of three map decisions.
local ward=unit(450,2,"npc_dota_observer_wards")
local function vision()
    scene();ward.hidden=false;ward.live=true;ward.team=2;ward.x=450;units={ward}
end
vision();assert(step()=="deward")
ward.hidden=true;assert(step()~="deward")
vision();ward.team=1;assert(step()~="deward")
vision();ward.x=1200;assert(step()~="deward")
vision();carry.x=3000;friend.x=4000;assert(step()~="deward")
vision();foe.x=550;step();foe.hidden=true;assert(step()~="deward")
vision();me.hp=300;assert(step()~="deward")
vision();me.buff="modifier_smoke_of_deceit";assert(step()~="deward")
vision();damage(me);assert(step()~="deward")
vision();tower.team=2;towers={tower};assert(step()~="deward")
local base=unit(5000,1,"npc_dota_goodguys_fort")
local function defense_scene()
    scene();base.hp=1000;a.x=5100;b.x=5200;foe.x=9000;other.x=9500;units={base,a,b}
end
defense_scene();me.x=5000;assert(step()=="throne" and plan.task.label:find("крипов"))
defense_scene();carry.x=5100;friend.x=5250;assert(step()~="throne")
base.hp=200;assert(step()=="throne" and plan.task.reason:find("четверть"))
defense_scene();units={base,a};base.hp=250;assert(step()=="throne")
base.hp=251;assert(step()~="throne")
defense_scene();carry.x=5200;friend.x=5300;foe.x=5100;assert(step()=="throne")
defense_scene();foe.x=5100;other.x=5200;me.x=5000;assert(step()=="throne" and plan.task.reason:find("перевес"))
defense_scene();me.tp=item("item_tpscroll");foe.x=350;assert(step()=="throne" and plan.task.label:find("укрытие"))
defense_scene();me.tp=item("item_tpscroll");damage(me);assert(step()=="throne" and plan.task.label:find("укрытие"))
defense_scene();carry.x=5200;friend.x=5300;units={base,a,b,unit(5100,2,"creep"),unit(5150,2,"creep")}
units[4].wave=true;units[5].wave=true;assert(step()=="throne")
local target=unit(0,2,"npc_dota_badguys_tower2_mid")
local enemy_wave=unit(5200,2,"wave");enemy_wave.wave=true
local function trade()
    scene();tower.x=5200;tower.name="npc_dota_goodguys_tower1_top";towers={tower,target}
    target.name="npc_dota_badguys_tower2_mid";foe.x=5200;other.x=5250
    a.team=1;b.team=1;units={a,b,enemy_wave};hurt(target)
end
local function trading()return step()=="trade"..target.name end
trade();assert(trading())
trade();tower.name="npc_dota_goodguys_tower1_mid";assert(not trading())
trade();other.x=8000;assert(not trading())
trade();units={a,b};assert(not trading())
trade();units={a,enemy_wave};assert(not trading())
trade();target.name="npc_dota_badguys_tower3_mid";assert(not trading())
trade();me.hp=300;assert(not trading())
trade();me.mana=100;assert(not trading())
trade();me.x=2600;assert(not trading())
trade();base.hp=120;units[#units+1]=base;assert(step()=="throne")
-- v64: event boundaries and clock discontinuities.
do
local function reset()
    scene();env.GameRules.IsPaused=nil;env.GameRules.GetDOTATime=nil
    env.NPC.IsMeepoClone=function(h)return h.clone end
    me.hero=true;carry.clone=false;foe.clone=false;carry.illusion=false;foe.illusion=false
end
local function event(a,b,d)env.script.OnEntityHurt({source=a,target=b,damage=d})end
for _,d in ipairs({0,-1,0/0,math.huge,-math.huge,"25",false}) do
    reset();event(foe,carry,d);assert(not plan.hits[carry])
end
for _,bad in ipairs({false,{},17,"hurt"}) do reset();env.script.OnEntityHurt(bad);assert(not next(plan.hits)) end
reset();env.GameRules.GetDOTATime=function()return 599 end;damage(carry);assert(not next(plan.hits))
reset();env.GameRules.GetDOTATime=function()return 600 end;damage(carry);assert(plan.hits[carry])
reset();env.GameRules.IsPaused=function()return true end;damage(carry);assert(not next(plan.hits))
reset();foe.clone=true;damage(carry);assert(not next(plan.hits))
reset();carry.clone=true;damage(carry);assert(not next(plan.hits))
reset();foe.illusion=true;damage(carry);assert(not next(plan.hits))
reset();carry.illusion=true;damage(carry);assert(not next(plan.hits))
reset();foe.live=false;damage(carry);assert(not next(plan.hits))
reset();carry.live=false;damage(carry);assert(not next(plan.hits))
reset();foe.hidden=true;damage(carry);assert(not next(plan.hits))
reset();event(a,carry,25);assert(not next(plan.hits))
reset();a.team=1;hurt(a);assert(not plan.actions[carry])
reset();tower.team=1;hurt(tower);assert(not plan.actions[carry])
reset();a.team=2;hurt(a);assert(plan.actions[carry].kind=="farm")
reset();hurt(rosh);assert(plan.actions[carry].kind=="roshan")
reset();damage(carry);step();now=now-20;step();assert(not next(plan.hits))
reset();damage(carry);step();me.live=false;step();assert(not plan.task and not next(plan.hits))
reset();damage(carry);step();enabled=false;step();assert(not plan.task and not next(plan.hits));enabled=true
reset();damage(carry);env.script.OnGameEnd();assert(not plan.task and not next(plan.hits))
reset();env.GameRules.GetDOTATime=function()return 0/0 end;step();assert(not plan.task)
reset()
end
-- v65: base pressure, attacker types, loss of evidence, and competing tasks.
do
local fort=unit(4400,1,"npc_dota_goodguys_fort")
local summon=unit(4300,2,"npc_dota_necronomicon_warrior_3")
local building=unit(4500,1,"")
local function strike(attacker,victim,amount)
    env.script.OnEntityHurt({source=attacker,target=victim,damage=amount or 30})
end
local function siege()
    scene();env.NPC.HasModifier=function(h,name)return h.buff==name end
    building.live=true;building.team=1;building.hp=1000
    building.name="npc_dota_goodguys_melee_rax_mid";summon.live=true;summon.hidden=false;summon.team=2
    fort.live=true;fort.hp=1000;foe.x=9000;other.x=9500;units={fort,building}
end
for _,lane in ipairs({"top","mid","bot"}) do
    for _,kind in ipairs({"melee","range"}) do
        siege();building.name="npc_dota_goodguys_"..kind.."_rax_"..lane;strike(summon,building)
        assert(step()=="rax"..building.name)
    end
end
siege();strike(summon,fort);assert(step()=="throne" and plan.task.reason:find("урон"))
siege();foe.illusion=true;strike(foe,fort);assert(step()=="throne");foe.illusion=false
siege();strike(summon,fort);carry.x=4400;friend.x=4400;assert(step()=="throne")
siege();strike(summon,fort);fort.hp=200;assert(step()=="throne" and plan.task.reason:find("четверть"))
siege();strike(summon,building);building.hp=349;assert(step()=="rax"..building.name and plan.task.score==116)
siege();strike(summon,building);strike(summon,fort);assert(step()=="throne")
siege();strike(summon,building);building.live=false;assert(not step():match("rax"))
siege();strike(summon,building);now=now+4;assert(not step():match("rax"))
siege();summon.team=1;strike(summon,building);assert(not step():match("rax"))
siege();building.team=2;strike(summon,building);assert(not step():match("rax"))
siege();summon.hidden=true;strike(summon,building);assert(not step():match("rax"))
siege();strike(summon,building,0);assert(not step():match("rax"))
siege();building.name="npc_dota_goodguys_melee_rax_unknown";strike(summon,building);assert(not step():match("rax"))
siege();strike(summon,fort);fort.live=false;assert(step()~="throne")
siege();strike(summon,fort);now=now+4;assert(step()~="throne")
siege();strike(summon,building);me.tp=item("item_tpscroll");assert(step() and plan.task.label:match("^TP"))
siege();strike(summon,fort);me.buff="modifier_teleporting";assert(step()=="throne" and plan.task.label:find("Идёт TP"))
siege();strike(summon,fort);me.buff="modifier_teleporting";me.tp=item("item_tpscroll");damage(me)
assert(step()=="throne" and plan.task.label:find("Идёт TP"))
siege();building.name="npc_dota_goodguys_tower3_bot";towers={building};strike(summon,building);assert(step()==building.name)
siege();building.name="npc_dota_goodguys_tower4";towers={building};strike(summon,building);assert(step():match("tower4"))
siege();building.name="npc_dota_goodguys_tower1_bot";towers={building};strike(summon,building);assert(step()~=building.name)
siege();strike(summon,building);me.buff="modifier_teleporting";assert(step() and plan.task.label:find("Идёт TP"))
siege();strike(summon,building);env.script.OnGameEnd();assert(not next(plan.building_hits))
siege();strike(summon,fort);enabled=false;step();enabled=true;assert(not next(plan.building_hits))
end
-- v66: compare item-slot coverage, cache lifetime and actual native call counts.
do
local previous=env.NPC.GetItemByIndex
local reads,slots
local function farm()
    scene();foe.x=600;friend.x=5000;a.team=2;hurt(a)
    reads=0;slots={}
    env.NPC.GetItemByIndex=function(h,index)
        if h==foe then reads=reads+1;return slots[index] end
        return previous(h,index)
    end
end
for _,name in ipairs({"item_blink","item_swift_blink","item_arcane_blink","item_overwhelming_blink"}) do
    for slot=0,5 do
        farm();slots[slot]=item(name);assert(step()=="blink_threat" and reads==7)
    end
end
farm();slots[6]=item("item_blink");assert(step()~="blink_threat" and reads==7)
farm();slots[8]=item("item_swift_blink");assert(step()~="blink_threat" and reads==7)
farm();assert(step()~="blink_threat" and reads==7)
farm();slots[0]=item("item_blink");slots[0].ready=false;slots[5]=item("item_blink")
assert(step()=="blink_threat" and reads==7)
slots[5]=nil;assert(step()~="blink_threat" and reads==14)
slots[0].ready=true;assert(step()=="blink_threat" and reads==21)
env.NPC.GetItemByIndex=previous
end
enabled=false;step();assert(not next(plan.seen) and not next(plan.actions))
env.script.OnGameEnd();assert(not plan.task)
print("Post-lane map planner: all scenario assertions passed")

-- Acceptance catalog: both team branches and disappearance for every new effect.
do
local cases={
    {"modifier_sven_gods_strength","Оставь Свену первый удар, прикрой подход сбоку","Разойдитесь с кором, чтобы Свен не бил обоих"},
    {"modifier_ursa_enrage","Подготовь контроль к концу ярости Урсы","Растяни драку, пока Урса под Enrage"},
    {"modifier_troll_warlord_battle_trance","Подготовь сейв к концу транса","Уводи союзников от цели Тролля"},
    {"modifier_juggernaut_blade_fury","Подстрахуй выход Джаггернаута из вращения","Отойди от вращения, сохрани дистанцию"},
    {"modifier_life_stealer_rage","Прикрой отход Найкса после Rage","Придержи контроль без пробития Rage"},
    {"modifier_abaddon_borrowed_time","Пока Абаддон впереди, прикрой второго союзника","Переключите урон с Абаддона на другую цель"},
    {"modifier_dazzle_shallow_grave","Готовь лечение или путь отхода для цели Grave","Придержи добивающий удар до конца Grave"},
    {"modifier_oracle_false_promise_timer","Помоги лечением цели False Promise","Проверь, кого ещё можно выключить рядом с целью Oracle"},
    {"modifier_omninight_guardian_angel","Прикрой защищённого союзника от магического урона","Перенеси физический урон с защищённой цели"},
    {"modifier_winter_wyvern_cold_embrace","Прикрой неподвижного союзника от заклинаний","Сохрани физический урон до конца Cold Embrace"},
    {"modifier_ursa_overpower","Удержи цель рядом с Урсой для серии атак","Разорви дистанцию, пока у Урсы заряды Overpower"},
    {"modifier_terrorblade_metamorphosis","Держись за Террорблейдом, прикрой его фланг","Не стой перед Террорблейдом в открытой линии"},
    {"modifier_dragon_knight_dragon_form","Поддержи давление за спиной дракона","Прикрой отход от дальних атак дракона"},
    {"modifier_lycan_shapeshift","Следи за тылом, пока Ликан обходит противника","Вернись поближе к союзнику с контролем"},
    {"modifier_alchemist_chemical_rage","Дай Алхимику вести затяжную драку","Избегай долгого размена с Алхимиком"},
    {"modifier_death_prophet_exorcism","Прикрой Death Prophet, пока духи наносят урон","Уведи драку подальше от духов"},
    {"modifier_razor_eye_of_the_storm","Держи противников рядом с союзным Рейзором","Разорви дистанцию с Рейзором"},
    {"modifier_leshrac_pulse_nova","Прикрой Лешрака, пока он держится рядом с врагом","Выйди из зоны Pulse Nova"},
    {"modifier_dark_seer_ion_shell","Помоги носителю щита удержать ближнюю дистанцию","Держись подальше от носителя Ion Shell"},
    {"modifier_ember_spirit_flame_guard","Поддержи Эмбера из второй линии","Разойдись с союзником от горящего Эмбера"},
    {"modifier_windrunner_windrun","Прикрой Виндраннер от заклинаний","Придержи обычные атаки без точности"},
    {"modifier_pugna_decrepify","Прикрой эфирного союзника от магии","Перейди на заклинания против эфирной цели"},
    {"modifier_lich_frost_shield","Играй за союзником со щитом Лича","Отойди от пульсаций Frost Shield"},
    {"modifier_legion_commander_press_the_attack","Поддержи союзника после снятия контроля","Дай новый контроль после очищения"},
    {"modifier_bloodseeker_bloodrage","Прикрой усиленного союзника, пока он атакует","Не дай усиленному герою бить твоего кора"},
    {"modifier_bane_fiends_grip","Найди Бейна и прерви удержание союзника","Прикрой союзного Бейна от сбивания канала"},
    {"modifier_bane_nightmare","Прикрой спящего союзника с безопасной позиции","Оставь спящую цель для продолжения контроля"},
    {"modifier_riki_smoke_screen","Помоги союзнику выйти из дыма Рики","Держи противника в союзном дыме"},
    {"modifier_disruptor_thunder_strike","Отойди от союзника с Thunder Strike","Следи за перемещением цели Thunder Strike"},
    {"modifier_disruptor_static_storm","Прикрой выход союзника из Static Storm","Удержи противника внутри Static Storm"},
    {"modifier_tidehunter_ravage","Прикрой оглушённого союзника после Ravage","Подготовь продолжение контроля после Ravage"},
    {"modifier_magnataur_reverse_polarity_stun","Отойди от стянутых союзников и прикрой их","Добавь урон по стянутым врагам"},
    {"modifier_slardar_amplify_damage","Прикрой отмеченного кора от физических атак","Помоги сфокусировать отмеченного врага"},
    {"modifier_bounty_hunter_track","Не веди помеченного союзника к скрытой группе","Держи контакт с видимой целью Track"},
    {"modifier_bloodseeker_rupture","Прикрой союзника на месте под Rupture","Отрежь помощь неподвижной цели Rupture"},
    {"modifier_doom_bringer_doom","Прикрой отход союзника под Doom","Перекрой путь помощи цели под Doom"},
    {"modifier_silencer_global_silence","Прикрой союзника предметами во время сайленса","Используй окно тишины для входа союзного кора"},
    {"modifier_silencer_last_word","Прикрой союзника на время Last Word","Подготовь продолжение после Last Word"},
    {"modifier_skywrath_mage_ancient_seal","Прикрой союзника от магического прокаста","Дай магический урон в цель под печатью"},
    {"modifier_crystal_maiden_frostbite","Останься рядом с обездвиженным союзником","Держи дистанцию и бей цель под Frostbite"},
    {"modifier_treant_overgrowth","Прикрой союзнику выход из корней","Помоги кору добраться до цели в корнях"},
    {"modifier_naga_siren_ensnare","Защити союзника, пока он в сетке","Сохрани следующий контроль до конца сетки"},
    {"modifier_rod_of_atos_debuff","Прикрой союзника, зафиксированного Atos","Подведи кора к цели под Atos"},
    {"modifier_orchid_malevolence_debuff","Подготовь сейв на союзника под Orchid","Продолжи фокус, пока цель под Orchid"},
    {"modifier_bloodthorn_debuff","Сбей темп атак по цели под Bloodthorn","Помоги кору атаковать цель под Bloodthorn"},
    {"modifier_heavens_halberd_debuff","Прикрой разоружённого кора","Держи позицию, пока враг разоружён"},
    {"modifier_item_nullifier_mute","Помоги союзнику позицией и контролем преследователя","Поддержи фокус цели под Nullifier"},
    {"modifier_item_spirit_vessel_damage","Прикрой отход союзника под Vessel","Продолжи давление, пока лечение врага ослаблено"},
    {"modifier_ice_blast","Уведи просевшего союзника из-под урона","Сфокусируй просевшего врага под Ice Blast"},
    {"modifier_shadow_demon_disruption","Прикрой точку возвращения союзника","Подготовь контроль к выходу врага из Disruption"},
}
enabled=true
env.Modifier={GetName=function(m)return m.name end}
env.NPC.GetModifiers=function(h)return h.active_mods end
for _,case in ipairs(cases) do
    for side=2,3 do
        scene();carry.x=300;foe.x=450
        local h=side==2 and carry or foe
        h.active_mods={{name=case[1]}}
        step();assert(plan.task and plan.task.label==case[side],case[1].." side "..side)
        h.hidden=true;step();assert(not plan.task or not plan.task.key:match("^effect_"))
        h.hidden=false;h.active_mods=nil;step();assert(not plan.task or not plan.task.key:match("^effect_"))
    end
end
scene();foe.x=450;carry.active_mods={{name=cases[1][1]}};units={unit(400,1,"npc_dota_goodguys_fort")}
assert(step()=="throne");carry.active_mods=nil
env.Modifier=nil;env.NPC.GetModifiers=nil
print("100 fight-effect rules: target, visibility, expiry and throne priority OK")
end

-- Run from the project root: texlua tests/map_plan_scenarios.lua --random [first_seed] [count]
if arg[1]~="--random" then return end
local first_seed=tonumber(arg[2]) or 1
local sequences=tonumber(arg[3]) or 1000
local totals={}
local sample_effects={"modifier_ursa_overpower","modifier_dazzle_shallow_grave","modifier_item_spirit_vessel_damage","modifier_bane_nightmare"}
env.Modifier={GetName=function(m)return m.name end}
env.NPC.GetModifiers=function(h)return h.active_mods end
local function random_sequence(seed)
    local state=seed
    local function pick(n)
        state=(state*48271)%2147483647
        return 1+state%n
    end
    enabled=true;now=700;scene()
    rosh.x=350;me.tp=nil;tower.name="npc_dota_goodguys_tower3_mid"
    for _,h in ipairs({me,carry,friend,foe,other,a,b,rosh,tower}) do h.y=0;h.hidden=false;h.illusion=false;h.clone=false end
    local movers={me,carry,friend,foe,other,a,b,rosh,tower}
    for i=1,6 do
        local h=unit(pick(5000),i<=2 and 1 or 2,"npc_dota_hero_test"..i)
        h.hero=true;h.hp=1000;h.mana=500
        if i==6 then h.illusion=true end
        heroes[#heroes+1]=h;movers[#movers+1]=h
    end
    env.pull_distance=function(p,q)
        return math.sqrt((p.x-q.x)^2+(p.y-q.y)^2)
    end
    env.GameRules.IsPaused=nil;env.GameRules.GetDOTATime=nil
    env.Tower={GetAttackTarget=function()return nil end}
    env.NPC.IsMeepoClone=function(h)return h.clone==true end
    local fort=unit(0,1,"npc_dota_goodguys_fort")
    local pet=unit(100,2,"wolf")
    local rax=unit(800,1,"npc_dota_goodguys_melee_rax_mid")
    local obs=unit(1200,2,"npc_dota_observer_wards")
    local units_by_type={fort,rax,rosh,obs,a,b}
    movers[#movers+1]=obs
    carry.active_mods=nil;foe.active_mods=nil
    local last_hit,last_rax
    local function hit(source,target)
        env.script.OnEntityHurt({source=source,target=target,damage=pick(80)})
    end
    for frame=1,100 do
        local event=pick(17)
        now=now+pick(4)
        if event==1 then me.live=false
        elseif event==2 then enabled=false
        elseif event==3 then foe.hidden=not foe.hidden
        elseif event==4 then foe.live=not foe.live
        elseif event==5 then carry.live=not carry.live
        elseif event==6 then me.tp=pick(2)==1 and item("item_tpscroll") or nil
        elseif event==7 then me.buff=pick(2)==1 and "modifier_teleporting" or nil
        elseif event==8 then hit(foe,carry)
        elseif event==9 then hurt(rosh)
        elseif event==10 then me.item=item("item_ward_observer");me.item.charges=pick(2)-1
        elseif event==11 then obs.hidden=not obs.hidden
        elseif event==12 then
            env.script.OnGameEnd();last_hit=nil;last_rax=nil
        elseif event==13 then
            now=now-12;last_hit=nil;last_rax=nil
        elseif event==14 then a.team=3-a.team;b.team=a.team
        elseif event==15 then tower.team=3-tower.team
        elseif event==16 then pet.hidden=not pet.hidden
        else me.hp=pick(1000) end
        if event~=1 and pick(3)==1 then me.live=true end
        if event~=2 and pick(3)==1 then enabled=true end
        for _,h in ipairs(movers) do
            if pick(3)==1 then h.x=pick(6500)-2600;h.y=pick(3400)-1700 end
        end
        local affected=pick(2)==1 and carry or foe
        affected.active_mods=pick(3)==1 and {{name=sample_effects[pick(#sample_effects)]}} or nil
        fort.hp=pick(1000);rax.hp=pick(1000);units=units_by_type;towers={tower}
        if pick(5)==1 and event~=13 then
            hit(pet,fort)
            if enabled and me.live and not pet.hidden then last_hit=now end
        end
        if pick(5)==1 and event~=13 then
            hit(pet,rax)
            if enabled and me.live and not pet.hidden then last_rax=now end
        end
        tick()
        local function check(tag,condition)
            assert(condition,("seed=%d frame=%d event=%d invariant=%s task=%s"):format(seed,frame,event,tag,tostring(plan.task and plan.task.key)))
            totals[tag]=(totals[tag] or 0)+1
        end
        if not enabled or not me.live then
            last_hit=nil;last_rax=nil;check("inactive",not plan.task)
        else
            if last_hit and now-last_hit<=3 then
                check("direct_throne",plan.task and plan.task.key=="throne")
                if me.buff=="modifier_teleporting" then check("tp_active",plan.task.label:find("Идёт TP",1,true)) end
            end
            if last_rax and now-last_rax<=3 then
                check("rax_priority",plan.task and plan.task.score>=111)
            elseif plan.task then
                check("expired_rax",not plan.task.key:match("^rax"))
            end
            if obs.hidden and plan.task then check("hidden_ward",plan.task.key~="deward") end
            if plan.task then check("readable",#plan.task.label>0 and #plan.task.reason>0 and plan.task.score==plan.task.score) end
            for _,hit_record in pairs(plan.hits) do check("fresh_hit",now-hit_record.at<=3 and now>=hit_record.at) end
        end
    end
end
for seed=first_seed,first_seed+sequences-1 do random_sequence(seed) end
local keys={};for key in pairs(totals) do keys[#keys+1]=key end;table.sort(keys)
for _,key in ipairs(keys) do print(key,totals[key]) end
print(("Seeds %d..%d: %d sequences, %d simulated updates"):format(first_seed,first_seed+sequences-1,sequences,sequences*100))

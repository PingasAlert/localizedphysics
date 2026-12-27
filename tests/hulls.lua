-- Simulate placement and teardown with rotating props and failed spawns.
local function noop() end
local count=0
local function expect(v,m) count=count+1; assert(v,m or "failed test #"..count) end
local function near(x,y) return math.abs(x-y)<1e-3 end
local mt={}
mt.__index=mt
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},mt) end
function mt.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function mt.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function mt.__unm(a) return Vector(-a.x,-a.y,-a.z) end
function mt.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function mt:Length() return math.sqrt(self.x^2+self.y^2+self.z^2) end
function mt:DistToSqr(other) return (self-other):Length()^2 end
function mt:Distance(other) return (self-other):Length() end
function mt:Rotate(a)
  local c,s=math.cos(math.rad(a)),math.sin(math.rad(a))
  self.x,self.y=c*self.x - s*self.y,s*self.x + c*self.y
end
function mt:Angle() return 0 end
vector_origin=Vector(); angle_zero=0
function LocalToWorld(v,a,origin,ang) local q=v*1; q:Rotate(ang); return q + origin, a + ang end
function WorldToLocal(v,a,origin,ang) local q=v-origin; q:Rotate(-ang); return q, a-ang end
local tick,ticks=1,0
engine={TickCount=function() ticks=ticks+1; return tick end}
function math.Clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
bit={bor=function(x,y) return x+y end}
CONTENTS_EMPTY=0 CONTENTS_WATER=2 CONTENTS_TESTFOGVOLUME=4 MASK_SOLID=1 MOVETYPE_VPHYSICS=6
util={IsInWorld=function() return true end,PointContents=function() return 0 end}
local hooks={}
hook={Call=noop,Add=function(_,name,fn) hooks[name]=fn end}
function IsValid(e) return type(e)=='table' and e.valid end
local copyCount,failedAt,throwAt,validAfterSpawn=0,nil,nil,true
local traces,blocked,trace,clientAdds,errors=0,false,nil,0,0
function ErrorNoHalt(s)
 assert(s:find('simulated broken spawn'), s)
 errors=errors+1
end
local prop={}
prop.__index=prop
function prop:GetClass() return self.kind or 'prop_physics' end
function prop:IsMarkedForDeletion() return self.removed end
function prop:GetModel() return 'plate' end
function prop:GetMoveType() return MOVETYPE_VPHYSICS end
function prop:GetPhysicsObjectCount() return 1 end
function prop:GetPhysicsObject() return self.phys end
function prop:GetCollisionGroup() return 0 end
function prop:GetRealPos() return self.pos end
function prop:GetRealAngles() return self.ang end
function prop:RealWorldToLocal(v) return WorldToLocal(v,0,self.pos,self.ang) end
function prop:RealWorldToLocalAngles(a) return a-self.ang end
function prop:AlignAngles() return 0 end
function prop:GetCollisionBounds() return -self.half,self.half end
function prop:SetRealPos(v) self.pos=v end
function prop:SetAngles(a) self.ang=a end
function prop:Spawn()
 if throwAt and copyCount==throwAt then error('simulated broken spawn') end
 self.phys.valid=validAfterSpawn
end
function prop:Remove()
 self.removed=true
 hooks.SLDestroyShip(self)
 self.valid=false
end
prop.SetModel=noop; prop.SetCollisionGroup=noop; prop.DrawShadow=noop
local function make(x,y,angle)
 return setmetatable({valid=true,pos=Vector(x,y,0),ang=angle or 0,half=Vector(5,10,3),phys={valid=true,EnableMotion=noop,SetMass=noop,IsCollisionEnabled=function() return true end}},prop)
end
local function weld(a,b)
 local c=make(); c.kind='phys_constraint'; c.Ent1=a; c.Ent2=b
 a.Constraints={c}; b.Constraints={c}
end
local copies={}
ents={Create=function()
 copyCount=copyCount+1
 if failedAt and copyCount==failedAt then return nil end
 local e=make(); copies[#copies+1]=e; return e
end}
local function empty()
 expect(not next(GravHull.SHIPS),'registered ship')
 expect(not next(GravHull.HULLS),'registered hull')
 expect(not next(GravHull.GHOSTS),'registered ghost')
 for _,c in ipairs(copies) do expect(c.removed,'leaked entity') end
end
GravHull={SHIPS={},GHOSTS={},HULLS={},PHYSGHOSTS={},copyValues={},
 TraceHull=function(t) traces=traces+1; trace=t; return {Hit=blocked} end,
 ShipObject=noop, ClientGhost=function(root,c,p) clientAdds=clientAdds+1 end,
 SetHullCollision=function(e,root) e.collision=root end,
 ConstrainedEntities=function(root) return {[root]=root} end
}
local gh=GravHull
local modifiers={}
duplicator={
 RegisterEntityModifier=function(key,callback) modifiers[key]=callback end,
 StoreEntityModifier=function(ent,key,settings)
  ent.EntityMods=ent.EntityMods or {}
  ent.EntityMods[key]=settings
 end,
 ClearEntityModifier=function(ent,key) if ent.EntityMods then ent.EntityMods[key]=nil end end
}
dofile('lua/gravityhull/sv_duplication.lua')
dofile("lua/gravityhull/sv_lifecycle.lua")
dofile("lua/gravityhull/sv_placement.lua")
local root,wall=make(400,100,90),make(900,100,90)
weld(root,wall)
local data=gh.RegisterHull(root,5,80)
expect(data.FloorDist==5 and data.Gravity==80)
local ok,err=gh.UpdateHull(root,1)
expect(ok,err)
expect(near(trace.maxs.y,262) and near(trace.maxs.x,7),'wrong box extents')
expect(near(root.Ghost.pos.y,250) and near(wall.Ghost.pos.y,-250),'bad root pivot')
expect(near(data.Center.y,-250),'bad center')
expect(clientAdds==2)
local before=root.Ghost
expect(gh.UpdateHull(root))
expect(root.Ghost==before and wall.Ghost and data.Hull[wall]==wall,'rebuild lost a weld')
expect(clientAdds==2)
blocked=true
expect(not gh.UpdateHull(root))
expect(root.valid and wall.valid and root.Ghost==nil and wall.Ghost==nil)
empty()
traces=0; ticks=0
tick=tick+1
for i=1,3 do
 expect(gh.RegisterHull(root))
 expect(not gh.UpdateHull(root,1))
 empty()
end
expect(traces<=256 and traces>0 and ticks==257,'budget: '..traces)
tick=tick+1
blocked=false
local inWorld=util.IsInWorld
util.IsInWorld=function(pos)
 return math.abs(pos.x-root.pos.x)<=2048 and math.abs(pos.y-root.pos.y)<=2048 and pos.z>500 and pos.z<3200
end
local smallMapSpot=gh.FindNowhere(50,Vector(10,20,30),root:GetRealPos())
expect(smallMapSpot and util.IsInWorld(smallMapSpot),'missed small map')
util.IsInWorld=inWorld
local old=copyCount
root.half=Vector(20000,5,5)
expect(gh.RegisterHull(root))
expect(not gh.UpdateHull(root,1)); empty()
expect(copyCount==old)
root.half=Vector(5,10,3)
root.phys.valid=false
expect(gh.RegisterHull(root))
expect(not gh.UpdateHull(root,1)); empty()
root.phys.valid=true
failedAt=copyCount+2
expect(gh.RegisterHull(root))
expect(not gh.UpdateHull(root,1)); empty()
failedAt=nil
throwAt=copyCount+2
expect(gh.RegisterHull(root))
expect(not gh.UpdateHull(root,1)); empty()
expect(errors==1)
throwAt=nil
validAfterSpawn=false
expect(gh.RegisterHull(root))
expect(not gh.UpdateHull(root,1)); empty()
expect(clientAdds==2)
validAfterSpawn=true
expect(gh.RegisterHull(root))
expect(gh.UpdateHull(root,0))
expect(root.Ghost and not wall.Ghost)
expect(gh.UpdateHull(root))
expect(root.Ghost and not wall.Ghost)
gh.UnHull(root); gh.UnHull(root)
empty()
local commands={}
TOOL={}; table.Merge=noop; concommand={Add=function(id,fn) commands[id]=fn end}
dofile("lua/weapons/gmod_tool/stools/localphysics.lua")
local messages={}
local owner={ChatPrint=function(_,msg) messages[#messages+1]=msg end}
local actions={}
undo={Create=noop,SetPlayer=noop,AddFunction=function(cb) actions[#actions+1]=cb end,SetCustomUndoText=noop,Finish=noop}
TOOL.GetOwner=function() return owner end
TOOL.GetClientNumber=function(_,key) return key=='contraption' and 1 or 0 end
local t={Entity=root}
blocked=true; tick=tick+1
expect(not TOOL:LeftClick(t)); expect(#actions==0); empty()
blocked=false; tick=tick+1
expect(TOOL:LeftClick(t)); expect(#actions==1)
expect(TOOL:RightClick({Entity=wall})); empty()
expect(TOOL:LeftClick(t)); expect(#actions==2)
actions[1]()
expect(gh.SHIPS[root] and root.Ghost,'old undo affected new designation')
actions[2]()
empty()

-- Load the actual server paths alongside placement and the tool. Simulate
-- engine removal callbacks, a moving room, an occupied ship and a hinged door.
SERVER=true
NULL={}
function include(name) dofile('lua/gravityhull/'..name) end
cvars={AddChangeCallback=noop}
util.AddNetworkString=noop
net={Start=noop,WriteVector=noop,Send=noop}
local pendingTimers={}
timer={
 Create=function(name,_,_,fn) pendingTimers[name]=fn end,
 Remove=function(name) pendingTimers[name]=nil end
}
local function no() return false end
local function yes() return true end
function Angle() return 0 end
function CurTime() return tick end
function table.Count(t) local n=0 for _ in pairs(t) do n=n+1 end return n end
local function link(a,b)
 local hinge=make()
 hinge.Ent1,hinge.Ent2,hinge.kind=a,b,'phys_ballsocket'
 a.Constraints={hinge}
 b.Constraints={hinge}
end
local nextIndex=0
function prop:EntIndex()
 if not self.index then nextIndex=nextIndex+1; self.index=nextIndex end
 return self.index
end
function prop:Remove()
 assert(not self.removed,'double removal')
 self.removed=true
 hooks.GHCancelPaste(self)
 hooks.SLDestroyShip(self)
 hooks.GHForgetCollision(self)
 self.valid=false
end
prop.IsWorld=no
prop.IsPlayer=no
prop.IsNPC=no
prop.IsVehicle=no
prop.GetParent=noop
prop.GetMoveParent=noop
prop.GetVehicle=noop
prop.GetChildren=function() return {} end
prop.GetPhysicsAttacker=noop
prop.GetOwner=noop
prop.SetOwner=noop
prop.GetSolid=noop
prop.SetSolid=noop
prop.SetMoveType=noop
prop.SetRenderMode=noop
prop.SetMaxHealth=noop
prop.SetHealth=noop
prop.RealSetColor=noop
prop.RealSetMaterial=noop
prop.GetPos=prop.GetRealPos
prop.GetAngles=prop.GetRealAngles
prop.IsConstrained=no
function prop:GetPhysicsObjectNum(i) if i==0 then return self.phys end end
function prop:GetCustomCollisionCheck() return self.custom or false end
function prop:SetCustomCollisionCheck(value) self.custom=value end
function prop:CollisionRulesChanged() self.refreshes=(self.refreshes or 0)+1 end
function prop:RealLocalToWorld(v) return LocalToWorld(v,0,self.pos,self.ang) end
prop.LocalToWorld=prop.RealLocalToWorld
function prop:RealLocalToWorldAngles(a) return a+self.ang end
function prop:GetVelocity() return Vector() end
prop.GetRealVelocity=prop.GetVelocity
function Color() return {} end
function prop:Spawn()
 self.phys.IsValid=yes
 self.phys.SetMass=function(self,mass) self.mass=mass end
 self.phys.EnableGravity=noop
 self.phys.EnableCollisions=noop
end
gh.TraceLine=function(tr) return {HitPos=tr.endpos} end
dofile('lua/gravityhull/sh_collision.lua')
dofile('lua/gravityhull/sv_main.lua')
local col=hooks.SLShipCollide
local function playerObject()
 local pl=make(700,0)
 pl.kind='player'
 pl.IsPlayer=yes
 pl.Alive=yes
 pl.InVehicle=no
 pl.OBBCenter=function() return Vector(0,0,36) end
 pl.OBBMaxs=function() return Vector(16,16,72) end
 pl.GetGravity=function(self) return self.gravity end
 pl.SetGravity=function(self,v) assert(type(v)=='number'); self.gravity=v end
 pl.EyeAngles=pl.GetRealAngles
 pl.SetEyeAngles=pl.SetAngles
 pl.SetLocalVelocity=noop
 pl.IsFrozen=function(self) return self.frozen end
 pl.Freeze=function(self,v) self.frozen=v end
 pl.nw={}
 function pl:SetNW2Entity(key,value) assert(value==NULL or IsValid(value)); self.nw[key]=value end
 function pl:SetNW2Vector(key,value) assert(getmetatable(value)==mt); self.nw[key]=value end
 function pl:SetNW2Int(key,value) assert(type(value)=='number'); self.nw[key]=value end
 pl.gravity=0.7
 return pl
end
local other=make()
local world=make()
world.IsWorld=yes
local function pair(a,b,expected)
 expect(col(a,b)==expected and col(b,a)==expected, 'asymmetric or wrong collision result')
end

-- The rigid copy has already spawned when the moving part fails.
do
 local ship,door=make(650,0),make(690,0)
 link(ship,door)
 failedAt=copyCount+2
 expect(gh.RegisterHull(ship))
 local success,message=gh.UpdateHull(ship,1)
 expect(not success and message:find('moving%-part'))
 failedAt=nil
 expect(ship.valid and door.valid and not ship.Ghost and not door.SLMyGhost)
 expect(not next(gh.PHYSGHOSTS))
 empty()
end

-- Removing a secondary room copy should preserve both original props.
do
 local state=gh.RegisterHull(root)
 expect(gh.UpdateHull(root,1))
 local originalCopy=root.Ghost
 pair(originalCopy,wall.Ghost,false)
 wall.Ghost:Remove()
 expect(state.NeedsRebuild and root.valid and wall.valid and not wall.Ghost)
 expect(gh.UpdateHull(root))
 expect(wall.Ghost and root.Ghost==originalCopy)
 gh.UnHull(root)
 empty()
end

-- When leaving a nested ship, clear the old binding even if a closing
-- parent rejects the transfer. A successful transfer must select the parent.
for _,closing in ipairs({true,false}) do
 local parent=make(1000,0)
 local outer=gh.RegisterHull(parent)
 expect(gh.UpdateHull(parent,0))
 expect(gh.RegisterHull(root))
 expect(gh.UpdateHull(root,0))
 local pl=playerObject()
 local binding
 gh.ShipObject=function(subject,present,_,ship)
  if subject==pl then binding=present and ship or nil end
 end
 root.InShip=parent
 expect(gh.ShipEat(root,pl))
 expect(binding==root)
 outer.Closing=closing
 gh.ShipSpit(root,pl)
 expect(pl.InShip==binding)
 if closing then
  expect(not binding and not gh.HasHullCollision(pl))
 else
  expect(binding==parent)
  pair(pl,parent.Ghost,nil)
  pair(pl,root.Ghost,false)
 end
 outer.Closing,root.InShip=nil,nil
 gh.UnHull(root)
 gh.UnHull(parent)
 gh.ShipObject=noop
 expect(not binding and not pl.InShip)
 empty()
end

for i=1,20 do
 tick=tick+1
 local ship,door=make(650,0),make(690,0)
 door.phys.GetMass=function() return 75 end
 door.phys.IsMoveable=yes
 link(ship,door)
 local pl=playerObject()
 local shipData=gh.RegisterHull(ship,50,25)
 local ok,why=gh.UpdateHull(ship,1)
 expect(ok,why)
 local copy,proxy=ship.Ghost,door.SLMyGhost
 expect(proxy and proxy.Permanent and proxy.phys.mass==75)
 if i==1 then
  proxy:Remove()
  expect(shipData.NeedsRebuild and door.valid and not door.SLMyGhost)
  expect(not gh.PHYSGHOSTS[door] and not gh.HasHullCollision(proxy))
  expect(gh.UpdateHull(ship))
  expect(ship.Ghost==copy and door.SLMyGhost and door.SLMyGhost~=proxy)
  proxy=door.SLMyGhost
 end
 expect(gh.HasHullCollision(copy) and gh.HasHullCollision(proxy))
 gh.ShipEat(ship,pl)
 expect(pl.InShip==ship and near(pl.gravity,0.25))
 expect(near(pl.pos.x,copy.pos.x + 50))
 expect(pl.refreshes==1 and pl.custom)
 pair(pl,copy,nil)
 pair(pl,proxy,nil)
 pair(copy,other,false)
 pair(pl,other,false)
 pair(pl,world,nil)
 pair(door,ship,nil)
 gh.SetHullCollision(other,door,false)
 pair(pl,other,false)
 gh.SetHullCollision(other,nil)
 expect(not other.custom and pl.refreshes==1)
 ship.pos=Vector(800,0,0)
 gh.PulseFreeze(pl)
 expect(pl.frozen)
 if i%4==0 then
  hooks.GHRemoveShips()
 elseif i%4==1 then
  copy:Remove()
 elseif i%4==2 then
  ship:Remove()
 else
  gh.UnHull(ship)
 end
 gh.UnHull(ship)
 expect(pl.InShip==nil and not pl.frozen and not next(pendingTimers))
 expect(near(pl.gravity,0.7) and near(pl.pos.x,850))
 expect(not pl.custom and pl.refreshes==2)
 expect(not next(shipData.Contents) and not next(shipData.Ghosts))
 expect(not gh.HasHullCollision(copy) and not gh.HasHullCollision(proxy))
 expect(not gh.HasHullCollision(pl) and not next(gh.PHYSGHOSTS))
 expect(door.valid and not door.SLMyGhost and not door.SLHull)
 expect(not ship.Ghost and ship.valid==(i%4~=2))
 expect(not gh.TryEat(ship,{valid=false},shipData))
end
empty()

-- Existing custom checks must survive hull cleanup. A disconnected player
-- must stop participating even if a delayed thaw is still pending.
local pl=playerObject()
pl.custom=true
local state=gh.RegisterHull(root,32,50)
expect(gh.UpdateHull(root,0))
gh.ShipEat(root,pl,true)
gh.PulseFreeze(pl)
hooks.GHDiscardPlayer(pl)
expect(pl.custom and not pl.frozen and not pl.InShip and not next(state.Contents))
expect(not gh.HasHullCollision(pl) and not next(pendingTimers))
gh.UnHull(root)
empty()

-- Respawn has already placed the player at a world spawn point.
pl=playerObject()
state=gh.RegisterHull(root,32,50)
expect(gh.UpdateHull(root,0))
gh.ShipEat(root,pl)
pl:SetRealPos(Vector(42,0,0))
hooks.GHResetSpawn(pl)
expect(not pl.InShip and not next(state.Contents) and not pl.AntiTeleportPos)
expect(near(pl.gravity,0.7) and near(pl.pos.x,42) and not gh.HasHullCollision(pl))
gh.UnHull(root)
empty()

-- Missing coordinate frames fall back to the saved entry transform.
pl=playerObject()
state=gh.RegisterHull(root,32,50)
expect(gh.UpdateHull(root,0))
gh.ShipEat(root,pl)
root.Ghost.valid=false
root.Ghost.removed=true
gh.UnHull(root)
expect(not pl.InShip and near(pl.gravity,0.7) and near(pl.pos.x,700))
empty()
print('PASS  placement budgets, rollback, edits, undo, collision pairs, transfers, 20 teardown cycles, respawn, disconnect and recovery')

-- Rebuild after replacing a panel, re-welding the same members in a new
-- pose and converting a rigid panel to a hinged door on a rotated ship.
do
 local ship,a,b=make(200,0),make(220,0),make(200,40,90)
 weld(ship,a)
 local state=gh.RegisterHull(ship)
 expect(gh.UpdateHull(ship,1))
 expect(not gh.HullChanged(ship,state))
 local original=ship.Ghost
 state.Volume.occupied=true
 ship.ang=90
 ship.AlignAngles=function() error("floor direction lost") end
 weld(ship,b)
 expect(gh.HullChanged(ship,state))
 expect(gh.UpdateHull(ship))
 expect(not a.Ghost and a.valid and b.Ghost and ship.Ghost==original)
 expect(near(b.Ghost.pos.x-original.pos.x,40) and near(b.Ghost.pos.y,original.pos.y))
 expect(not state.Volume.occupied and state.RefreshNearby and not gh.HullChanged(ship,state))
 local copy=b.Ghost
 b.pos=Vector(200,60,0)
 weld(ship,b)
 expect(gh.HullChanged(ship,state) and gh.UpdateHull(ship))
 expect(copy==b.Ghost and near(copy.pos.x-original.pos.x,60))
 b.phys.GetMass=function() return 47 end
 b.phys.IsMoveable=yes
 link(ship,b)
 expect(gh.HullChanged(ship,state) and gh.UpdateHull(ship))
 expect(not b.Ghost and b.SLMyGhost.Permanent)
 weld(ship,b)
 expect(gh.HullChanged(ship,state) and gh.UpdateHull(ship))
 expect(b.Ghost and not b.SLMyGhost and not next(gh.PHYSGHOSTS))
 ship.Constraints=nil
 expect(gh.HullChanged(ship,state) and gh.UpdateHull(ship))
 expect(not b.Ghost and b.valid)
 local fresh=make(1000,0)
 gh.RegisterHull(fresh)
 expect(type(fresh.SLLastFind)=='table')
 local passenger=playerObject()
 gh.ShipEat(ship,passenger)
 gh.ShipSpit(ship,passenger)
 expect(not passenger.InShip)
 gh.UnHull(fresh)
 gh.UnHull(ship)
 empty()
end

local delayed={}
timer.Simple=function(_,fn) delayed[#delayed+1]=fn end
local function flush()
 local old=delayed
 delayed={}
 for _,fn in ipairs(old) do fn() end
end
sound={Play=noop}
gamemode={Call=function(name) expect(name=='PlayerUse') return true end}
do
 local ship,seat,outside=make(150,0),make(165,0),make(170,0)
 local passenger=playerObject()
 local state=gh.RegisterHull(ship,100,0)
 expect(gh.UpdateHull(ship,0))
 passenger.frozen=true
 gh.ShipEat(ship,passenger)
 expect(passenger.gravity>0 and passenger.gravity<0.0001)
 expect(not hooks.CanPlayerEnterVehicle and hooks.SLVehicleEnterFix==gh.SyncDriver)
 local before=passenger.pos
 seat.InShip=ship
 outside.IsVehicle=yes
 outside.GetDriver=noop
 local aim=outside
 passenger.GetEyeTrace=function(self) return {Entity=aim,HitPos=self.pos} end
 local attempts=0
 passenger.EnterVehicle=function() attempts=attempts+1 end -- Sandbox denied it.
 commands.sl_external_use(passenger)
 flush()
 expect(attempts==1 and passenger.InShip==ship and passenger.pos==before)
 commands.sl_external_use(passenger)
 aim=seat
 flush()
 expect(attempts==1,'delayed use ignored a changed target')
 aim=outside
 commands.sl_external_use(passenger)
 passenger.InVehicle=yes
 hooks.SLVehicleEnterFix(passenger,seat)
 expect(not passenger.AntiTeleportPos and passenger.InShip==ship)
 hooks.SLVehicleEnterFix(passenger,outside)
 flush()
 expect(attempts==1 and not passenger.InShip and not state.Contents[passenger])
 expect(passenger.frozen and near(passenger.gravity,0.7) and passenger.pos==before)
 passenger.AntiTeleportPos=Vector(20000,0,0)
 hooks.SLVehicleEnterFix(passenger,outside)
 expect(not passenger.AntiTeleportPos)
 passenger.InVehicle=no
 hooks.SLVehicleFix(passenger,seat)
 expect(passenger.InShip==ship and passenger.GHGravityBefore==0.7)
 passenger.frozen=false
 gh.PulseFreeze(passenger)
 passenger.Alive=no
 hooks.SLDeath(passenger)
 flush()
 expect(not passenger.InShip and not passenger.frozen and near(passenger.gravity,0.7))
 expect(not passenger.AntiTeleportPos and not next(pendingTimers))
 passenger.Alive=yes
 gh.AntiTeleport(passenger,Vector(15000,0,0))
 tick=tick+2
 local spawn=passenger.pos
 commands.sl_antiteleport(passenger)
 expect(passenger.pos==spawn and not passenger.AntiTeleportPos)
 hooks.SLVehicleFix(passenger,seat)
 gh.UnHull(ship)
 expect(not passenger.InShip and near(passenger.gravity,0.7))
 empty()
end
print('PASS  replacement panels, hinge changes, re-welds, seat denial, delayed use, zero gravity, freeze and death')

-- Both duplicators copy EntityMods before creating constraints. Only AD2's
-- queued path can yield between the modifier and the last constraint.
do
 local key='GravityHullDesignator'
 local apply=assert(modifiers[key])
 local oldGM=gamemode
 local owner=playerObject()
 local tool={Allowed=yes}
 local allow,messages,checks=true,0,0
 owner.GetTool=function(_,mode) expect(mode=='localphysics'); return tool end
 owner.ChatPrint=function() messages=messages+1 end
 gamemode={Call=function(name,who,tr,mode,obj,button)
  expect(name=='CanTool' and who==owner and mode=='localphysics' and obj==tool and button==1)
  expect(IsValid(tr.Entity) and tr.Hit and near(tr.HitNormal:Length(),1))
  checks=checks+1
  return allow
 end}
 tick=tick+1
 local original,wall=make(300,0),make(325,0)
 weld(original,wall)
 original.EntityMods={other=true}
 -- The fixture normally models yaw only. Give the hidden room one
 -- tilted frame whose world up lies along the original prop's local X.
 local transform,tilt=WorldToLocal,37
 original.AlignAngles=function() return tilt end
 WorldToLocal=function(v,a,origin,angle)
  if origin==vector_origin and angle==tilt and v.x==0 and v.y==0 and v.z==1 then
   return Vector(1,0,0),0
  end
  return transform(v,a,origin,angle)
 end
 gh.RegisterHull(original,47,0)
 expect(gh.UpdateHull(original,1))
 WorldToLocal=transform
 local saved=assert(original.EntityMods[key])
 expect(saved.X==1 and saved.Y==0 and saved.Z==0)
 expect(saved.Contraption and saved.Gravity==0 and saved.FloorDist==47)
 expect(not wall.EntityMods and original.Ghost.DoNotDuplicate and wall.Ghost.DoNotDuplicate)
 for _,value in pairs(saved) do expect(type(value)=='number' or type(value)=='boolean') end
 local function paste(root,changes)
  local data={}
  for k,v in pairs(saved) do data[k]=v end
  for k,v in pairs(changes or {}) do data[k]=v end
  root.EntityMods={other=true,[key]=data}
  apply(owner,root,data)
  return data
 end
 gh.UnHull(original)
 expect(original.EntityMods.other and not original.EntityMods[key])
 empty()

 local root,part,door=make(500,0),make(530,0),make(540,0)
 local job={Player=owner,CreatedEntities={}}
 hooks.GHQueuePaste(owner,job)
 job.CreatedEntities[17],job.CreatedEntities[4],job.CreatedEntities[7]=root,part,door
 local data=paste(root)
 apply(owner,root,data)
 flush()
 expect(not root.Ghost and not gh.SHIPS[root])

 -- The same player's stock paste must not wait for the queued build.
 local single,extra=make(800,0,90),make(800,20)
 paste(single,{Contraption=false,Gravity=200})
 local align=single.AlignAngles
 local oldAngle=mt.Angle
 mt.Angle=function(v) if near(v.y,1) then return 90 end return 0 end
 single.AlignAngles=function(self,from,to)
  expect(from==90 and to==0,'the chosen floor did not rotate on paste')
  return align(self,from,to)
 end
 weld(single,extra)
 flush()
 mt.Angle=oldAngle
 expect(gh.SHIPS[single].Gravity==200 and not gh.SHIPS[single].Contraption and not extra.Ghost)
 single:Remove()
 empty()
 weld(root,part)
 local constraint=root.Constraints[1]
 link(root,door)
 table.insert(root.Constraints,constraint)
 door.phys.GetMass=function() return 55 end
 door.phys.IsMoveable=yes
 hooks.GHFinishPaste({job},1)
 hooks.GHFinishPaste({job},1)
 flush()
 expect(checks==2 and messages==0 and table.Count(gh.SHIPS)==1)
 local hull=gh.SHIPS[root]
 expect(hull.Gravity==0 and hull.FloorDist==47 and hull.Contraption and hull.Hull[part]==part)
 expect(root.Ghost.DoNotDuplicate and part.Ghost.DoNotDuplicate and door.SLMyGhost.DoNotDuplicate)
 expect(root.EntityMods.other and root.EntityMods[key] and not part.EntityMods and not door.EntityMods)
 expect(table.Count(gh.GHOSTS)==2 and table.Count(gh.PHYSGHOSTS)==1)
 root:Remove()
 expect(not door.SLMyGhost and not next(gh.PHYSGHOSTS))
 empty()

 -- Invalid input, permission failures, undo, cleanup and failed placement
 -- must not create a delayed hull or leave a stale modifier behind.
 for _,bad in ipairs({{Version=2},{Gravity=0/0},{FloorDist=301},{Contraption=1},{X=0},{X=math.huge}}) do
  local invalid=make()
  paste(invalid,bad)
  flush()
  expect(not invalid.EntityMods[key] and invalid.EntityMods.other and checks==2)
 end
 allow=false
 local denied=make()
 paste(denied)
 flush()
 expect(not denied.EntityMods[key] and messages==1)
 allow,tool.Allowed=true,no
 paste(make())
 flush()
 tool.Allowed=yes
 expect(messages==2 and checks==3)
 local removed=make()
 paste(removed)
 removed:Remove()
 flush()
 paste(make())
 hooks.GHClearPastes()
 flush()
 expect(checks==3)
 blocked=true
 local failed=make()
 paste(failed)
 flush()
 blocked=false
 expect(messages==3 and not failed.EntityMods[key] and failed.valid)
 gamemode=oldGM
 empty()
 tick=tick+1
end
print('PASS  stock and queued pastes, floor rotation, permissions, rollback, cancel and undo')

-- An in-hull beam needs the physical impact in the held prop's local frame.
-- A missed trace must not break the real hold or attach to a different prop.
do
 local ship,barrel,ply=make(100,0),make(810,123,90),playerObject()
 gh.RegisterHull(ship)
 expect(gh.UpdateHull(ship,0))
 local oldTrace=gh.TraceLine
 gh.TraceLine=function() error('ordinary prop pickup traced for a hull beam') end
 hooks.GHBeginHold(ply,barrel)
 expect(ply.GHHolding==barrel and barrel.GHHeldBy==ply)
 hooks.GHEndHold(ply,barrel)
 expect(not next(ply.nw) and not ply.GHHolding)

 ply.InShip,barrel.InShip=ship,ship
 local start,hit=Vector(710,121,3),other
 ply.RealShootPos=function() return start end
 ply.RealAimVector=function() return Vector(1,0,0) end
 gh.TraceLine=function(q)
  expect(q.filter==ply and q.start:Distance(start)<0.001)
  expect(q.endpos.x>810 and near(q.endpos.y,121) and near(q.endpos.z,3))
  return {Hit=true,Entity=hit,PhysicsBone=0,HitPos=Vector(806,121,3)}
 end
 hooks.GHBeginHold(ply,barrel)
 expect(ply.GHHolding==barrel and not next(ply.nw),'an unrelated hit supplied a beam anchor')
 hooks.GHEndHold(ply,barrel)
 hit=barrel
 hooks.GHBeginHold(ply,barrel)
 expect(ply.nw.GHBeamTarget==barrel and ply.nw.GHBeamBone==-1)
 expect(ply.nw.GHBeamOffset:Distance(Vector(-2,4,3))<0.001,'wrong prop-local beam offset')
 hooks.GHEndHold(ply,other)
 expect(ply.GHHolding==barrel and ply.nw.GHBeamTarget==barrel,'stale drop cleared the current beam')
 ply.InShip=nil
 hooks.GHEndHold(ply,barrel)
 expect(ply.nw.GHBeamTarget==NULL and not ply.GHHolding,'beam survived a drop after crossing')
 gh.TraceLine=oldTrace
 gh.UnHull(ship)
 empty()
end
print('PASS  physical beam anchor, ordinary pickup, missed trace and drop after crossing')

-- A bad bone in a ragdoll does not keep the other bones from syncing.
do
 local function bone(mass,x)
  local obj={valid=true,mass=mass,pos=Vector(x,0,0),angle=0,sleep=true,
   motion=true,collide=true,vel=Vector(),spin=Vector(),writes=0}
  function obj:GetPos() return self.pos end
  function obj:GetAngles() return self.angle end
  function obj:GetVelocity() return self.vel end
  function obj:GetAngleVelocity() return self.spin end
  function obj:GetMass() return self.mass end
  function obj:IsCollisionEnabled() return self.collide end
  function obj:IsMoveable() return self.motion end
  function obj:IsAsleep() return self.sleep end
  function obj:Sleep() self.sleep=true end
  function obj:Wake() self.sleep=false end
  function obj:SetMass(m) self.mass=m end
  function obj:EnableMotion(v) self.motion=v end
  function obj:EnableCollisions(v) self.collide=v end
  function obj:SetPos(v) self.pos=v end
  function obj:SetAngles(v) self.angle=v end
  function obj:SetVelocity(v) self.vel=v; self.writes=self.writes+1 end
  function obj:AddAngleVelocity(v) self.spin=self.spin+v end
  return obj
 end
 local ship,original=make(100,0),make(120,0)
 local owner=playerObject()
 link(ship,original)
 original.phys=bone(57,120)
 local state=gh.RegisterHull(ship)
 expect(gh.UpdateHull(ship,1))
 local proxy=original.SLMyGhost
 local bones={original.phys,{valid=false},bone(250,110)}
 local copies={bone(10,20),bone(5,40),bone(101,20)}
 bones[1].collide=false
 bones[1].motion=false
 original.GetPhysicsObjectCount=function() return 3 end
 proxy.GetPhysicsObjectCount=original.GetPhysicsObjectCount
 original.GetPhysicsObjectNum=function(_,idx) return bones[idx+1] end
 proxy.GetPhysicsObjectNum=function(_,idx) return copies[idx+1] end
 original.GetUnFreezable=no
 gh.PhysGhostTick(original,proxy)
 expect(not copies[1].collide and not copies[1].motion and copies[1].mass==57)
 expect(copies[3].mass==250 and bones[3].sleep and bones[3].writes==0)
 expect(hooks.NoGrab(owner,proxy)==false and not proxy.GHHeldBy)
 owner.InShip=ship
 owner.GetActiveWeapon=noop
 local allow=false
 gamemode={Call=function(name,a,b,c,d)
  if name=='PhysgunPickup' then
   expect(a==owner and b==original and hooks.NoGrab(a,b)==nil)
   return allow
  elseif name=='OnPhysgunFreeze' then
   expect(b==bones[3] and c==original and d==owner)
   if allow then b:EnableMotion(false) end
  elseif name=='CanPlayerUnfreeze' then
   expect(a==owner and b==original and c==bones[3])
   return allow and hooks.NoUnfreeze(a,b,c)~=false
  elseif name=='PlayerUnfrozeObject' then
   expect(c==bones[3] and c:IsMoveable() and not c:IsAsleep())
   hooks.PhysGhostUnfreeze(a,b,c)
  else error(name) end
 end}
 expect(hooks.NoGrab(owner,proxy)==false and not proxy.GHHeldBy)
 allow=true
 expect(hooks.NoGrab(owner,proxy)==nil and not proxy.GHHeldBy)
 owner.RealShootPos=owner.GetRealPos
 owner.RealAimVector=function() return Vector(1,0,0) end
 local oldTrace=gh.TraceLine
 copies[3]:SetAngles(90)
 local function hitBone()
  return {Hit=true,Entity=proxy,PhysicsBone=2,HitPos=copies[3]:GetPos()+Vector(-4,2,1)}
 end
 gh.TraceLine=hitBone
 hooks.GHBeginHold(owner,proxy)
 gh.TraceLine=oldTrace
 expect(owner.GHHolding==proxy and proxy.GHHeldBone==2)
 expect(owner.nw.GHBeamTarget==proxy and owner.nw.GHBeamBone==2)
 expect(owner.nw.GHBeamOffset:Distance(Vector(2,4,1))<0.001,'wrong proxy bone-local beam offset')
 copies[3].vel=Vector(12,0,0)
 gh.PhysGhostTick(original,proxy)
 expect(bones[1].writes==0 and bones[3].writes==1 and near(bones[3].vel.x,12))
 expect(bones[1].mass==57 and bones[3].mass==250)
 hooks.GHEndHold(owner,proxy)
 expect(not owner.GHHolding and not proxy.GHHeldBy and not proxy.GHHeldBone)
 expect(owner.nw.GHBeamTarget==NULL)
 allow=false
 copies[3]:EnableMotion(false)
 hooks.PhysGhostFreeze(owner,proxy,copies[3])
 expect(bones[3].motion,'a denied freeze propagated')
 allow=true
 hooks.PhysGhostFreeze(owner,proxy,copies[3])
 expect(not bones[3].motion and not bones[1].collide)
 copies[3]:EnableMotion(true)
 allow=false
 hooks.PhysGhostUnfreeze(owner,proxy,copies[3])
 expect(not bones[3].motion)
 allow=true
 hooks.PhysGhostUnfreeze(owner,proxy,copies[3])
 expect(bones[3].motion and not bones[1].motion)
 gh.TraceLine=hitBone
 hooks.GHBeginHold(owner,proxy)
 gh.TraceLine=oldTrace
 expect(owner.nw.GHBeamTarget==proxy)
 hooks.GHDiscardPlayer(owner)
 expect(not proxy.GHHeldBy and not proxy.GHHeldBone and not owner.GHHolding)
 expect(owner.nw.GHBeamTarget==NULL,'disconnect left a beam on the proxy')
 local temporary=make(320,0)
 temporary.phys=bone(13,320)
 local oldFrame=gh.PhysGhost(ship,temporary)
 expect(gh.ShipEat(ship,temporary,true))
 gh.PhysGhostTick(temporary,oldFrame)
 expect(not temporary.SLMyGhost and not gh.PHYSGHOSTS[temporary] and oldFrame.removed)
 gh.UnHull(ship)
 expect(not original.SLMyGhost and not next(gh.PHYSGHOSTS))
 empty()
end
print('PASS  ragdoll bones, mass, sleep, collisions, pickup, freeze, drop and disconnect')

-- Exercise the actual tool value, placement and transfers. GMod treats a
-- multiplier of zero as the engine default, so 0% must stay slightly positive.
do
 local previous=TOOL.GetClientNumber
 for _,percent in ipairs({0,100,200}) do
  tick=tick+1
  local ship,passenger,npc,loose=make(650,0),playerObject(),make(675,0),make(660,0)
  TOOL.GetClientNumber=function(_,name) return name=='gravity' and percent or 0 end
  expect(TOOL:LeftClick({Entity=ship}))
  expect(gh.SHIPS[ship].Gravity==percent)
  npc.kind='npc_citizen'
  npc.IsNPC=yes
  npc.OBBCenter=passenger.OBBCenter
  npc.SetLocalVelocity=noop
  loose.phys.GetVelocity=prop.GetVelocity
  loose.phys.SetVelocity=noop
  for _,ent in ipairs({npc,loose}) do
   ent.SetGravity=function() error('player multiplier applied to '..ent:GetClass()) end
   ent.phys.EnableGravity=function() error('unexpected gravity toggle for '..ent:GetClass()) end
  end
  for _,ent in ipairs({passenger,npc,loose}) do
   expect(gh.ShipEat(ship,ent) and ent.InShip==ship)
  end
  if percent==0 then
   expect(passenger.gravity>0 and passenger.gravity<0.0001)
  else
   expect(near(passenger.gravity,percent/100))
  end
  expect(near(passenger.GHGravityBefore,0.7) and not npc.GHGravityBefore and not loose.GHGravityBefore)
  for _,ent in ipairs({passenger,npc,loose}) do
   gh.ShipSpit(ship,ent)
   expect(not ent.InShip and not ent.GHGravityBefore)
  end
  expect(near(passenger.gravity,0.7))
  actions[#actions]()
  empty()
 end
 TOOL.GetClientNumber=previous
end
print('PASS  player gravity at 0%, 100% and 200%, prior gravity restored, NPCs and props unchanged')

-- Preserve credit only for RPGs whose owner we temporarily cleared. Other
-- addons may put identically named fields on their own weapons or projectiles.
do
 local owner,rocket,other=playerObject(),make(),make()
 local credit,changes=nil,0
 local dmg={GetInflictor=function(self) return self.source end,
  SetAttacker=function(_,ent) credit=ent; changes=changes+1 end,
  SetInflictor=function() error('unexpected inflictor rewrite') end}
 rocket.GetOwner=function(self) return self.owner end
 rocket.SetOwner=function(self,ent) self.owner=ent end
 rocket.owner,rocket.InShip=owner,make()
 gh.Transition.rpg_missile(rocket)
 expect(not IsValid(rocket.owner) and gh.ROCKETHAX[rocket]==owner)
 other.Attacker,other.Inflictor=owner,rocket
 dmg.source=other
 hooks.SLInflictorFix(nil,dmg)
 expect(changes==0)
 dmg.source=rocket
 hooks.SLInflictorFix(nil,dmg)
 expect(changes==1 and credit==owner)
 rocket.InShip=nil
 gh.Transition.rpg_missile(rocket)
 expect(rocket.owner==owner and not gh.ROCKETHAX[rocket])
 hooks.SLInflictorFix(nil,dmg)
 expect(changes==1)
end
print('PASS  guided RPG owner credit and isolation of unrelated damage')

-- Count actual work performed by the hooks under a fixed simulated load.
-- No synthetic wall-clock numbers are treated as game frame or tick times.
do
 local scans,rays,lists,views=0,0,0,0
 local passengers={}
 player={GetAll=function() lists=lists+1; return passengers end}
 ents.RealFindInSphere=function() scans=scans+1; return {} end
 util.TraceLine=function(tr) rays=rays+1; return {HitPos=tr.endpos} end
 local physicalTrace=gh.TraceLine
 gh.TraceLine=util.TraceLine
 prop.WaterLevel=function() return 0 end
 prop.TestPVS=no
 function AddOriginToPVS(v) views=views+1 end
 local viewer=playerObject()
 viewer.pos=Vector(5000,0,0)
 local function run(n)
  for i=1,n do
   tick=tick+1
   hooks.SLShipTick()
   hooks.SLShipVis(viewer)
  end
 end
 for _,n in ipairs({0,1,5}) do
  local ships={}
  for i=1,n do
   local ship=make(i*100,0)
   local passenger=playerObject()
   passenger.pos=ship.pos+Vector(5,0,0)
   passenger.EyePos=passenger.GetRealPos
   passenger.RealAimVector=function() return Vector(1,0,0) end
   passenger.phys.IsValid=yes
   passenger.phys.IsAsleep=yes
   ships[i],passengers[i]=ship,passenger
   gh.RegisterHull(ship)
   expect(gh.UpdateHull(ship,0))
   expect(gh.ShipEat(ship,passenger))
  end
  scans,rays,lists,views=0,0,0,0
  run(60)
  expect(rays==120*n and views==0 and gh.FailedUpdates==0)
  expect(table.Count(gh.GHOSTS)==n and not next(gh.PHYSGHOSTS))
  if n==0 then
   expect(lists==0 and scans==0)
  else
   expect(lists==60 and scans<=11*n)
   viewer.TestPVS=function(_,ent) return ent==ships[1] end
   hooks.SLShipVis(viewer)
   expect(views==1,'viewer did not receive just the visible room')
   viewer.TestPVS=no
   hooks.SLShipVis(viewer,passengers[1])
   expect(views>=3,'occupied ship missing from its own PVS')
  end
  print(('PASS  occupied hulls=%d, 60 simulated updates, eye rays=%d, sphere queries=%d, rigid copies=%d'):format(n,rays,scans,table.Count(gh.GHOSTS)))
  for _,ship in ipairs(ships) do gh.UnHull(ship) end
  passengers={}
  empty()
 end
 gh.TraceLine=physicalTrace
 -- Inject an error into one object's entry check, then a second one into
 -- the same hull. Both other objects and the neighboring hull still run.
 local left,right=make(200,0),make(500,0)
 local failed,good=gh.RegisterHull(left),gh.RegisterHull(right)
 expect(gh.UpdateHull(left,0) and gh.UpdateHull(right,0))
 local oldTry,oldError,processed,reports=gh.TryEat,ErrorNoHalt,0,0
 local bad=make()
 gh.TryEat=function(root,p)
  if root==left and p==bad then error('bad candidate') end
  processed=processed+1
 end
 ErrorNoHalt=function(msg) assert(msg:find('bad candidate'),msg); reports=reports+1 end
 ents.RealFindInSphere=function() return {bad,make()} end
 run(2)
 expect(processed==6 and reports==1)
 expect(failed.FailedUpdates==2 and good.FailedUpdates==0 and gh.FailedUpdates==2)
 gh.TryEat,ErrorNoHalt=oldTry,oldError
 gh.UnHull(left)
 gh.UnHull(right)
 empty()
end
print('PASS  idle fast path, visibility, isolated failures and throttled diagnostics')

-- Use different physical and public positions so a second offset or a
-- wrapped ray inside the hidden room cannot pass by coincidence.
do
 local ship,passenger=make(650,0),playerObject()
 gh.RegisterHull(ship)
 expect(gh.UpdateHull(ship,0))
 local delta=Vector(27648,0,0)
 local original=gh.GetUnwrappedPos
 gh.GetUnwrappedPos=prop.GetRealPos
 MapRepeat={
  CelledEnts={[ship]='1 0 0'},
  SetCell=function(ent,cell) MapRepeat.CelledEnts[ent]=cell end,
  CellToPos=function(v,cell) expect(cell=='1 0 0'); return v+delta end,
 }
 ship.GetPos=function(self) return self.pos+delta end
 passenger.RealEyePos=passenger.GetRealPos
 passenger.EyePos=ship.GetPos
 passenger.RealAimVector=function() return Vector(1,0,0) end
 expect(gh.ShipEat(ship,passenger))
 expect(MapRepeat.CelledEnts[passenger]=='1 0 0')
 ship.pos=Vector(800,0,0)
 expect(near(gh.GetExteriorEyeTrace(passenger).HitPos.x,850+4096+delta.x))
 expect(near(gh.GetInteriorEyeTrace(ship,passenger).HitPos.x,passenger.pos.x+4096))
 gh.ShipSpit(ship,passenger,nil,true,true,true)
 expect(not passenger.InShip and near(passenger.pos.x,850))
 gh.UnHull(ship)
 MapRepeat,gh.GetUnwrappedPos=nil,original
 empty()
end
print('PASS  aiming and leaving a moving hull in a nonzero repeat cell')

-- Simulate a framework that attaches passenger pods to a vehicle, switches
-- seats via the stock hooks and can finish an old exit after the new entry.
do
 local ship,chassis,mount,pod=make(400,0),make(420,0),make(422,0),make(423,0)
 local otherSeat=make(100,0)
 local driver,passenger,gunner=playerObject(),playerObject(),playerObject()
 local oldPlayers=player
 player={GetAll=function() return {driver,passenger,gunner} end}
 local seats={[driver]=chassis,[passenger]=pod,[gunner]=chassis}
 for ply in pairs(seats) do
  ply.InVehicle=function(self) return IsValid(seats[self]) end
  ply.GetVehicle=function(self) return seats[self] end
 end
 local driverPos,passengerPos=driver.pos,passenger.pos
 chassis.IsVehicle,pod.IsVehicle,otherSeat.IsVehicle=yes,yes,yes
 chassis.phys.GetVelocity,chassis.phys.SetVelocity=prop.GetVelocity,noop
 chassis.GetChildren=function() return {mount} end
 chassis.GetDriver=function() return driver end
 mount.GetParent=function() return chassis end
 pod.GetMoveParent=function() return mount end
 local data=gh.RegisterHull(ship,0,200)
 expect(gh.UpdateHull(ship,0))
 expect(gh.ShipEat(ship,chassis))
 expect(not pod.InShip and passenger.InShip==ship and driver.InShip==ship and gunner.InShip==ship)
 expect(passenger.pos==passengerPos and driver.pos==driverPos and near(passenger.gravity,2))
 seats[passenger]=otherSeat
 hooks.SLVehicleEnterFix(passenger,otherSeat)
 hooks.SLVehicleFix(passenger,pod)
 expect(not passenger.InShip and near(passenger.gravity,0.7) and not data.Contents[passenger])
 seats[passenger]=pod
 hooks.SLVehicleEnterFix(passenger,pod)
 hooks.SLVehicleFix(passenger,otherSeat)
 expect(passenger.InShip==ship and near(passenger.GHGravityBefore,0.7))
 seats[passenger]=nil
 hooks.SLVehicleFix(passenger,pod)
 expect(passenger.InShip==ship and passenger.pos==passengerPos)
 seats[passenger]=pod
 hooks.SLVehicleEnterFix(passenger,pod)
 gh.ShipSpit(ship,chassis,nil,true,true,true)
 expect(near(chassis.pos.x,420))
 for ply in pairs(seats) do
  expect(not ply.InShip and not data.Contents[ply] and near(ply.gravity,0.7))
 end
 -- A malformed parent chain must terminate without inventing membership.
 mount.GetParent=function() return pod end
 hooks.SLVehicleEnterFix(passenger,pod)
 expect(not passenger.InShip and passenger.pos==passengerPos)
 gh.UnHull(ship)
 player=oldPlayers
 empty()
end
print('PASS  parented seats, multi-role vehicles, overlapping seat switches and gravity recovery')

-- A third-party PlayerUse hook can deny use, or choose a passenger pod
-- itself. Neither case should cause a second activation from the command.
do
 local ship,seat,passenger=make(150,0),make(155,0),playerObject()
 gh.RegisterHull(ship)
 expect(gh.UpdateHull(ship,0) and gh.ShipEat(ship,passenger))
 seat.IsVehicle,seat.GetDriver=yes,noop
 local oldGamemode,used,checks=gamemode,0,0
 passenger.GetEyeTrace=function(self) return {Entity=seat,HitPos=self.pos} end
 passenger.EnterVehicle=function() used=used+1 end
 local chassis=make(155,0)
 seat.GetMoveParent=function() return chassis end
 seat.GetOwner=seat.GetMoveParent
 chassis.InShip=ship
 hooks.SLSpawn(seat)
 gamemode={Call=function() checks=checks+1 end}
 commands.sl_external_use(passenger)
 flush()
 expect(not seat.InShip and used==0 and checks==0)
 chassis.InShip=nil
 commands.sl_external_use(passenger)
 chassis.InShip=ship
 flush()
 expect(used==0 and checks==1 and passenger.InShip==ship)
 chassis.InShip=nil
 checks=0
 gamemode={Call=function(name,ply,ent)
  expect(name=='PlayerUse' and ply==passenger and ent==seat)
  checks=checks+1
  if checks==1 then return false end
  ply.InVehicle=yes
  hooks.SLVehicleEnterFix(ply,seat)
 end}
 commands.sl_external_use(passenger)
 flush()
 expect(used==0 and checks==1 and passenger.InShip==ship)
 commands.sl_external_use(passenger)
 flush()
 expect(used==0 and checks==2 and not passenger.InShip and near(passenger.gravity,0.7))
 gamemode=oldGamemode
 gh.UnHull(ship)
 empty()
end
print('PASS  external use honors denial and framework seat selection')

-- A level ray through a barrel standing on the far end of a rotated
-- open floor misses every visible panel. Only the hidden room contains
-- the actual body. Fractions can extend outside either end of the ray.
do
 local oldSphere,oldTrace,oldGM,oldVisible=util.IntersectRayWithSphere,gh.TraceLine,gamemode,util.TraceLine
 local function dot(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end
 util.IntersectRayWithSphere=function(start,delta,center,radius)
  local gap=start-center
  local a,b,c=dot(delta,delta),dot(gap,delta),dot(gap,gap)-radius*radius
  local d=b*b-a*c
  if d>=0 then return (-b-math.sqrt(d))/a,(-b+math.sqrt(d))/a end
 end
 prop.IsWeapon=no
 local rooms={}
 local function floorAt(x,y,occupied)
  local root=make(x,y-68,90)
  root.WorldToLocal=root.RealWorldToLocal
  root.half=Vector(80,40,3)
  gh.RegisterHull(root,72,100)
  expect(gh.UpdateHull(root,0))
  if occupied then
   local barrel=make()
   barrel.pos=root.Ghost:RealLocalToWorld(Vector(68,0,28))
   barrel.phys.GetVelocity,barrel.phys.SetVelocity=prop.GetVelocity,noop
   barrel.phys.GetMass=function() return 50 end
   barrel.phys.IsAsleep,barrel.phys.IsMoveable=yes,yes
   expect(gh.ShipEat(root,barrel,true))
   rooms[root]=barrel
   return root,barrel
  end
  return root
 end
 local floor,barrel=floorAt(1170,0,true)
 local far,other=floorAt(1650,0,true)
 local behind=floorAt(100,0,true)
 local off=floorAt(1150,1300,true)
 local vacant=floorAt(910,0,false)
 local viewer=playerObject()
 viewer.pos=Vector(700,0,28)
 viewer.GetShootPos=viewer.GetRealPos
 viewer.GetAimVector=function() return Vector(1,0,0) end
 local limit,blocker
 util.TraceLine=function(q)
  expect(q.start==viewer.pos and near(q.endpos.x,viewer.pos.x+4096))
  expect(not q.filter(viewer) and q.filter(floor) and not q.filter(barrel) and not q.filter(floor.Ghost))
  if blocker and q.filter(blocker) then return {HitPos=Vector(limit,0,28),Entity=blocker} end
  return {HitPos=q.endpos}
 end
 local wall,raw=false,0
 gh.TraceLine=function(q)
  raw=raw+1
  expect(q.ignoreworld and not q.filter(viewer))
  local room
  for r in pairs(gh.SHIPS) do
   if q.filter(r.Ghost) then expect(not room); room=r end
  end
  expect(room==floor or room==far,'traced an empty room or one outside the segment')
  local prop=rooms[room]
  expect(q.filter(prop) and not q.filter(room==floor and other or barrel))
  local a,b=room.Ghost:RealWorldToLocal(q.start),room.Ghost:RealWorldToLocal(q.endpos)
  expect(near(a.x,68) and near(b.x,68) and near(a.z,28) and near(b.z,28) and b.y<a.y)
  local fraction=a.y/(a.y-b.y)
  if fraction<0 or fraction>1 then return {Fraction=1} end
  return {Entity=wall and room.Ghost or prop,Fraction=fraction}
 end
 local function aim(x,hit)
  limit,blocker=x,hit
  gh.PlayerEyeGhosts(viewer)
 end
 aim(780,world)
 expect(raw==0,'a near obstruction should prune the entire ray')
 aim(1130,world)
 expect(raw==1 and not next(gh.PHYSGHOSTS),'reached through a solid obstruction')
 wall=true
 aim(1300)
 expect(not next(gh.PHYSGHOSTS),'reached through a hidden wall')
 wall=false
 for _,kind in ipairs({'IsPlayer','IsNPC','IsWeapon'}) do
  barrel[kind]=yes
  aim(1300)
  expect(not next(gh.PHYSGHOSTS),'copied '..kind)
  barrel[kind]=nil
 end
 -- Even if the previous Think used another direction, the first attack
 -- command needs the right copy before the native physgun trace.
 local weapon=make()
 weapon.kind='weapon_physgun'
 viewer.GetActiveWeapon=function() return weapon end
 local forward=viewer.GetAimVector
 local cmd={KeyDown=yes,GetViewAngles=function() return {Forward=forward} end}
 viewer.GetAimVector=function() return Vector(-1,0,0) end
 hooks.GHPreparePickup(viewer,nil,cmd)
 viewer.GetAimVector=forward
 local proxy=gh.PHYSGHOSTS[barrel]
 expect(IsValid(proxy) and not proxy.InShip and not gh.PHYSGHOSTS[other])
 expect(proxy.pos:Distance(Vector(1170,0,28))<0.01 and proxy.GHProxyRoot==floor)
 for i=1,4 do
  tick=tick+0.25
  aim(1160,proxy)
  expect(gh.PHYSGHOSTS[barrel]==proxy and proxy.Expire>tick and not gh.PHYSGHOSTS[proxy])
 end
 local rear=gh.PhysGhost(far,other)
 rear.Expire=tick
 aim(1640,rear)
 expect(rear.Expire==tick and proxy.Expire>tick,'stale rear copy masked nearer cargo')
 expect(hooks.NoGrab(viewer,rear)==false,'picked through nearer cargo')
 aim(1130,world)
 expect(hooks.NoGrab(viewer,proxy)==false,'picked through the world with a stale copy')
 aim(1160,proxy)
 local allowed=false
 gamemode={Call=function(name,ply,ent)
  expect(name=='PhysgunPickup' and ply==viewer and ent==barrel)
  return allowed
 end}
 expect(hooks.NoGrab(viewer,proxy)==false and not viewer.GHHolding)
 allowed=true
 expect(hooks.NoGrab(viewer,proxy)==nil and not viewer.GHHolding)
 hooks.GHBeginHold(viewer,proxy)
 expect(viewer.GHHolding==proxy and proxy.GHHeldBy==viewer)
 hooks.GHEndHold(viewer,proxy)
 expect(not next(viewer.nw),'outside proxy pickup replaced a native beam')
 tick=tick+1
 gh.PhysGhostTick(barrel,proxy)
 gh.PhysGhostTick(other,rear)
 expect(not IsValid(proxy) and not next(gh.PHYSGHOSTS) and not viewer.GHHolding)
 -- Start inside the bounding sphere and end at a solid surface behind the barrel.
 viewer.pos=Vector(1120,0,28)
 aim(1200,floor)
 expect(IsValid(gh.PHYSGHOSTS[barrel]))
 for _,r in ipairs({floor,far,behind,off,vacant}) do gh.UnHull(r) end
 util.IntersectRayWithSphere,gh.TraceLine,gamemode,util.TraceLine=oldSphere,oldTrace,oldGM,oldVisible
 empty()
end
print('PASS  resting cargo pickup, clipped sight lines, rotated floors, proxy refresh and expiry')

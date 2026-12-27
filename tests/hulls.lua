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
 hooks.SLDestroyShip(self)
 hooks.GHForgetCollision(self)
 self.valid=false
end
prop.IsWorld=no
prop.IsPlayer=no
prop.IsNPC=no
prop.IsVehicle=no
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
 gh.TraceLine=function() return {Entity=proxy,PhysicsBone=2} end
 hooks.GHBeginHold(owner,proxy)
 gh.TraceLine=oldTrace
 expect(owner.GHHolding==proxy and proxy.GHHeldBone==2)
 copies[3].vel=Vector(12,0,0)
 gh.PhysGhostTick(original,proxy)
 expect(bones[1].writes==0 and bones[3].writes==1 and near(bones[3].vel.x,12))
 expect(bones[1].mass==57 and bones[3].mass==250)
 hooks.GHEndHold(owner,proxy)
 expect(not owner.GHHolding and not proxy.GHHeldBy and not proxy.GHHeldBone)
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
 gh.TraceLine=function() return {Entity=proxy,PhysicsBone=2} end
 hooks.GHBeginHold(owner,proxy)
 gh.TraceLine=oldTrace
 hooks.GHDiscardPlayer(owner)
 expect(not proxy.GHHeldBy and not proxy.GHHeldBone and not owner.GHHolding)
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

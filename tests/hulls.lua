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
 return setmetatable({valid=true,pos=Vector(x,y,0),ang=angle or 0,half=Vector(5,10,3),phys={valid=true,EnableMotion=noop,SetMass=noop}},prop)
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
TOOL={}; table.Merge=noop; concommand={Add=noop}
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

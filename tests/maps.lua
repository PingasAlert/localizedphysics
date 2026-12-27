local mode=arg[2]
SERVER=arg[1]=="server"
CLIENT=not SERVER
local function nop() end
ErrorNoHalt=error
unpack=table.unpack
local function count(t) local n=0 for k in pairs(t) do n=n+1 end return n end
local function copy(t) local c={} for k,v in pairs(t) do c[k]=v end return c end
table.Copy=copy
table.Count=count
function string.Explode(sep,s) local t={} for item in s:gmatch("%S+") do t[#t+1]=item end return t end
function Vector(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
function Entity(i) return _G.byID[i] end
local hooks,nets,msgs,delay={},{},{},{}
local chosen, current, index,info
hook={Add=function(e,id,fn) hooks[id]=fn end,Remove=function(e,id) hooks[id]=nil end}
local vals={-13824,13824,-13824,13824,-13824,13824}
if mode=="invalid" then vals[1]=0 end
index=1
net={Start=function(n) msgs[#msgs+1]=n current=n end,Receive=function(n,fn) nets[n]=fn end,Send=nop,SendToServer=nop,Broadcast=nop,WriteInt=nop,WriteString=nop,WriteBool=nop,WriteFloat=nop, ReadFloat=function() index=index+1 return vals[index-1] end}
timer={Simple=function(_,fn) delay[#delay+1]=fn end}
local lastTrace,roof
local function raw(tr)
 lastTrace=tr
 local output=tr.output or {}
 if roof then
  output.Hit,output.Fraction=true,(tr.start.z-roof)/(tr.start.z-tr.endpos.z)
  output.HitPos,output.StartPos=Vector(tr.start.x,0,roof),tr.start
  return output
 end
 output.Entity,output.HitPos,output.StartPos=chosen,Vector(tr.endpos.x),tr.start
 return output
end
local function hull(tr) return raw(tr) end
file={Find=function() return {'sh_collision.lua','sh_entityoverrides.lua','sh_playeroverrides.lua'} end}
local entity={IsWorld=function() return false end,IsMarkedForDeletion=function() return false end,
 SetPos=nop, IsPlayer=function(self) return self.id==3 end, GetCreationID=function(self) return self.id*10 end,
 GetClass=function(self) return "object"..self.id end,GetMoveType=function() return 6 end,
 GetCustomCollisionCheck=function(self) return self.enabled end,SetCustomCollisionCheck=function(self,want) self.enabled=want end,
 CollisionRulesChanged=function(self) self.changed=(self.changed or 0)+1 end,EntIndex=function(self) return self.id end}
function IsValid(e) return type(e)=="table" and not e.invalid end
function IsEntity(e) return type(e)=="table" and e.id~=nil end
byID={}
local function ent(id)
 local e=setmetatable({id=id},{__index=entity})
 byID[id]=e; return e
end
local metas={Player={},Vehicle={},Entity=entity,PhysObj={},Vector={}}
function FindMetaTable(v) return metas[v] end
function AddCSLuaFile() end
function CreateConVar() end
function CurTime() return 1 end
game={CleanUpMap=nop}
concommand={Add=nop}
util={TraceLine=raw,TraceHull=hull,TraceEntity=raw,AddNetworkString=nop}
ents={GetAll=function() return {} end, FindByClass=function() return info and {info} or {} end}
function include(path) return dofile(path) end
function WorldToLocal(pt,ang,origin,rot) return Vector(pt.x-origin.x) end
function LocalToWorld(pt,ang,origin,rot) return Vector(pt.x+origin.x) end
dofile("autorun/gravityhull_init.lua")
assert(GravHull.TraceLine==raw and GravHull.TraceHull==hull)
assert(not MapRepeat and util.TraceHull==hull and util.TraceLine~=raw)
local core=util.TraceLine
local h=ent(1)
local g=ent(2)
local p=ent(3)
function LocalPlayer() return p end
local other=ent(4)
local function trace(x) return util.TraceLine{start=Vector(x-1),endpos=Vector(x)}.HitPos.x end
h.GetPos=function() return Vector(100) end
h.GetAngles=nop
g.GetRealPos=function() return Vector(50) end
g.GetRealAngles=nop
p.InShip=h
GravHull.SHIPS={[h]={MainGhost=g}}
GravHull.SHIPCONTENTS={[p]={S=h,G=g}}
chosen=p; assert(trace(55)==105)
chosen=nil; assert(trace(55)==55)
if mode~="disabled" then dofile("maprepeat/init.lua") end
-- StormFox 2 caches the hull function during autorun. A rain sample can
-- start beyond the boundary even while the viewer is still in cell zero.
local rainHull=util.TraceHull
local rain={start=Vector(14000,0,4090),endpos=Vector(14000,0,4090-262144^2),
 mins=Vector(-3,-3,0),maxs=Vector(3,3,4),mask=78,filter=p,output={}}
local function checkRain(active)
 roof=512
 local hit=rainHull(rain)
 roof=nil
 assert(hit==rain.output and hit.HitPos.x==14000 and hit.HitPos.z==512)
 assert(math.abs(hit.Fraction-(4090-512)/262144^2)<1e-12)
 assert(rain.start.x==14000 and rain.filter==p and lastTrace.mask==rain.mask)
 if active then
  assert(lastTrace.start.x==-13648 and not lastTrace.filter(p) and lastTrace.filter(g))
 else
  assert(lastTrace==rain)
 end
end
checkRain(false)
local afterShutdown=hull
if mode=="active" and CLIENT then
 -- A later addon may wrap the saved dispatcher. It must remain installed
 -- and see just one conversion, even when the map shuts down.
 afterShutdown=function(q) return rainHull(q) end
 util.TraceHull=afterShutdown
end
ENT={}
dofile("entities/info_maprepeat/init.lua")
if mode~="plain" then
 info=setmetatable({}, {__index=ENT})
 for i,k in ipairs({'left','right','top','bottom','down','up'}) do info:KeyValue(k,tostring(vals[i])) end
end
ENT={}
dofile("entities/func_maprepeat/init.lua")
local br=setmetatable({SetTrigger=function(_, state) assert(state) end}, {__index=ENT})
br:KeyValue("direction","x");br:KeyValue("in","13824");br:KeyValue("out","-13824")
br:Initialize();br:StartTouch(p);br:Touch(p)
assert(#delay==0 and not MapRepeat)
if mode~='disabled' then
 if CLIENT or mode~='active' then
  hooks.MR_TraceReady()
  assert(util.TraceHull==afterShutdown)
 end
 if SERVER then
  hooks.MR_CollectKeys(h,'cell1','0 0 0')
  hooks.MR_CollectKeys(h,'cell2','1 0 0')
  hooks.MR_DetectMap()
  assert(not hooks.MR_CollectKeys)
  nets.maprepeat_ready(0,p)
  local sent=#msgs; nets.maprepeat_ready(0,p); assert(#msgs==sent)
 else
  hooks.MR_Ready()
  assert(current=='maprepeat_ready')
  if mode~='plain' then
   local fields={0,1,3,30}
   local bits={true,false,true}
   net.ReadUInt=function() return table.remove(fields,1) end
   net.ReadBool=function() return table.remove(bits,1) end
   net.ReadInt=function() return 0 end
   net.ReadString=function() return "0 0 0" end
   nets.maprepeat_sync()
  end
 end
end
assert(not hooks.MR_TraceReady)
if mode~='active' then
 assert(not MapRepeat and util.TraceHull==hull)
 assert(not hooks.SL_MRCollide and not hooks.SL_MRScene)
 br:StartTouch(p);br:Touch(p);assert(#delay==0)
else
 assert(MapRepeat and MapRepeat.Sync.left==-13824)
 assert(util.TraceLine==core)
 ents.GetAll=function() error("trace enumerated the whole map") end
 assert(trace(27750)==27750)
 local cell="1 0 0"
 if CLIENT then MapRepeat.SetRules(h,{{"0","0","0"},{"1","0","0"}}) end
 MapRepeat.SetCell(g,cell)
 checkRain(true)
 checkRain(true)
 local query={start=Vector(27650),endpos=Vector(27700),mask=41,collisiongroup=4,output={}}
 for _,run in ipairs({util.TraceLine,util.TraceHull,util.TraceEntity}) do
  query.filter,query.whitelist=nil,nil
  local result=run(query,g)
  assert(result==query.output and result.StartPos.x==27650 and result.HitPos.x==27700)
  assert(lastTrace.mask==41 and lastTrace.collisiongroup==4)
  assert(lastTrace.filter(h) and lastTrace.filter(g) and not lastTrace.filter(other))
  query.filter=h
  run(query,g)
  assert(not lastTrace.filter(h) and lastTrace.filter(g))
  query.filter={h}
  run(query,g)
  assert(not lastTrace.filter(h) and lastTrace.filter(g))
  query.filter,query.whitelist={h:GetClass()},true
  run(query,g)
  assert(lastTrace.filter(h) and not lastTrace.filter(g))
  query.filter,query.whitelist=function(e) return e==g end,nil
  run(query,g)
  assert(not lastTrace.filter(h) and lastTrace.filter(g))
  assert(query.start.x==27650 and query.endpos.x==27700)
 end
 if SERVER then
  assert(MapRepeat.InCell(h,"0 0 0"))
  br:StartTouch(p);br:StartTouch(p);assert(#delay==1)
 end
 local previous=p.changed or 0
 MapRepeat.SetCell(p,'1 0 0')
 MapRepeat.SetCell(other,'0 0 0')
 local should=hooks.SL_MRCollide
 assert(should(p,other)==nil)
 hooks.MR_CollisionRefresh()
 assert(should(p,other)==false and should(other,p)==false)
 assert(p.enabled and p.changed==previous+1)
 MapRepeat.SetCell(other,'1 0 0')
 assert(should(p,other)==false)
 hooks.MR_CollisionRefresh()
 assert(should(p,other)==nil and other.changed==2)
 MapRepeat.SetCell(other,'0 0 0')
 hooks.MR_CollisionRefresh()
 GravHull.SetHullCollision(p,h,false)
 assert(should(p,other)==nil)
end
chosen=p; assert(trace(55)==105)
chosen=nil; assert(trace(55)==55)
if MapRepeat then
 MapRepeat.Shutdown()
 assert(not MapRepeat and util.TraceHull==afterShutdown and util.TraceEntity==raw)
 assert(not hooks.SL_MRCollide and not hooks.MR_CollisionRefresh and not hooks.SL_MRScene)
 assert(p.enabled and not other.enabled)
 GravHull.SetHullCollision(p,nil)
 assert(not p.enabled and not p.Cells and not p.CellStr)
 assert(util.TraceLine==core and trace(27750)==27750)
end
checkRain(false)
print("Map gate + core trace + collision checks OK",arg[1],mode)

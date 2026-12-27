local mode=arg[2]
SERVER=arg[1]=="server"
CLIENT=not SERVER
local function nop() end
unpack=table.unpack
local function count(t) local n=0 for k in pairs(t) do n=n+1 end return n end
local function copy(t) local c={} for k,v in pairs(t) do c[k]=v end return c end
table.Copy=copy
table.Count=count
function string.Explode(sep,s) local t={} for item in s:gmatch("%S+") do t[#t+1]=item end return t end
function Vector(x) return {x=x,y=0,z=0} end
function Entity(i) return _G.byID[i] end
local hooks,nets,msgs,delay={},{},{},{}
local chosen, current, index,info
hook={Add=function(e,id,fn) hooks[id]=fn end,Remove=function(e,id) hooks[id]=nil end}
local vals={-13824,13824,-13824,13824,-13824,13824}
if mode=="invalid" then vals[1]=0 end
index=1
net={Start=function(n) msgs[#msgs+1]=n current=n end,Receive=function(n,fn) nets[n]=fn end,Send=nop,SendToServer=nop,Broadcast=nop,WriteInt=nop,WriteString=nop,WriteBool=nop,WriteFloat=nop, ReadFloat=function() index=index+1 return vals[index-1] end}
timer={Simple=function(_,fn) delay[#delay+1]=fn end}
local function raw(tr)
 return {Entity=chosen,HitPos=Vector(tr.endpos.x),StartPos=tr.start}
end
local function hull() end
file={Find=function() return {'sh_collision.lua','sh_playeroverrides.lua'} end}
local entity={IsWorld=function() return false end,IsMarkedForDeletion=function() return false end,
 GetCustomCollisionCheck=function(self) return self.enabled end,SetCustomCollisionCheck=function(self,want) self.enabled=want end,
 CollisionRulesChanged=function(self) self.changed=(self.changed or 0)+1 end,EntIndex=function(self) return self.id end}
function IsValid(e) return type(e)=="table" and not e.invalid end
function IsEntity(e) return type(e)=="table" end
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
util={TraceLine=raw,TraceHull=hull,AddNetworkString=nop}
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
ENT={}
dofile("entities/info_maprepeat/init.lua")
if mode~="plain" then
 info=setmetatable({}, {__index=ENT})
 for i,k in ipairs({'left','right','top','bottom','down','up'}) do info:KeyValue(k,tostring(vals[i])) end
end
ENT={}
dofile("entities/func_maprepeat/init.lua")
local br=setmetatable({}, {__index=ENT})
br:KeyValue("direction","x");br:KeyValue("in","13824");br:KeyValue("out","-13824")
br:Initialize();br:StartTouch(p);br:Touch(p)
assert(#delay==0 and not MapRepeat and util.TraceHull==hull)
if mode~='disabled' then
 if SERVER then
  hooks.MR_CollectKeys(h,'cell1','0 0 0')
  hooks.MR_DetectMap()
  assert(not hooks.MR_CollectKeys)
  nets.maprepeat_ready(0,p)
  local sent=#msgs; nets.maprepeat_ready(0,p); assert(#msgs==sent)
 else
  hooks.MR_Ready()
  assert(current=='maprepeat_ready')
  if mode~='plain' then nets.maprepeat_install() end
 end
end
if mode~='active' then
 assert(not MapRepeat and util.TraceHull==hull)
 assert(not hooks.SL_MRCollide and not hooks.SL_MRScene)
 br:StartTouch(p);br:Touch(p);assert(#delay==0)
else
 assert(MapRepeat and MapRepeat.Sync.left==-13824)
 assert(util.TraceLine==core)
 assert(trace(27750)==27750)
 if SERVER then
  assert(MapRepeat.InCell(h,"0 0 0"))
  br:StartTouch(p);br:StartTouch(p);assert(#delay==1)
 end
 MapRepeat.QueueCellCollision(p,'1 0 0',true)
 MapRepeat.QueueCellCollision(other,'0 0 0',true)
 local should=hooks.SL_MRCollide
 assert(should(p,other)==nil)
 hooks.MR_CollisionRefresh()
 assert(should(p,other)==false and should(other,p)==false)
 assert(p.enabled and p.changed==1)
 MapRepeat.QueueCellCollision(other,'1 0 0',true)
 assert(should(p,other)==false)
 hooks.MR_CollisionRefresh()
 assert(should(p,other)==nil and other.changed==2)
 MapRepeat.QueueCellCollision(other,'0 0 0',true)
 hooks.MR_CollisionRefresh()
 GravHull.SetHullCollision(p,h,false)
 assert(should(p,other)==nil)
end
chosen=p; assert(trace(55)==105)
chosen=nil; assert(trace(55)==55)
print("Map gate + core trace + collision checks OK",arg[1],mode)

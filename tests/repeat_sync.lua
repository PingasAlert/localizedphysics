-- Exercise real server/client initialization with isolated globals and a
-- typed FIFO standing in for the reliable network channel.
local function nop() end
local function realm(server, id)
	local env = setmetatable({SERVER=server, CLIENT=not server, MOVETYPE_NONE=0, MOVETYPE_VPHYSICS=6,
		objects={}, hooks={}, receivers={}, packets={}}, {__index=_G})
	env._G = env
	function env.include(path) return assert(loadfile("lua/"..path, "t", env))() end
	env.AddCSLuaFile, env.ErrorNoHalt = nop, error
	env.IsEntity = function(ent) return type(ent)=="table" and ent.index~=nil end
	env.IsValid = function(ent) return env.IsEntity(ent) and not ent.removed end
	env.Entity = function(index) return env.objects[index] end
	env.LocalPlayer = function() return env.objects[id] end
	env.Vector = function(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
	env.EyePos = function() return env.Vector() end
	local meta = {SetRealPos=nop, EyePos=env.EyePos}
	local metas = {Entity=meta, Vehicle={}, PhysObj={}, Vector={ToScreen=nop}}
	env.FindMetaTable = function(name) return metas[name] end
	function meta:EntIndex() return self.index end
	function meta:GetCreationID() return self.creation end
	function meta:GetClass() return self.class end
	function meta:IsWorld() return false end
	function meta:IsPlayer() return self.class=="player" end
	function meta:IsVehicle() return false end
	function meta:IsNPC() return false end
	function meta:IsWeapon() return false end
	function meta:GetMoveType() return self.class=="prop" and 6 or 0 end
	function meta:GetPhysicsObjectCount() return #self.bones end
	function meta:GetPhysicsObjectNum(i) return self.bones[i+1] end
	function meta:GetGravity() return self.gravity end
	function meta:SetGravity(v) self.gravity=v end
	function meta:Spawn() error("extra spawn") end
	function env.create(index, class, creation)
		local ent = setmetatable({index=index, class=class, creation=creation or index+500,
			gravity=0.65, bones={}}, {__index=meta})
		env.objects[index]=ent
		return ent
	end
	env.hook = {
		Add=function(event,key,fn) env.hooks[key]={event,fn} end,
		Remove=function(event,key) env.hooks[key]=nil end
	}
	function env.fire(event,...)
		local callbacks = {}
		for _,entry in pairs(env.hooks) do
			if entry[1]==event then callbacks[#callbacks+1]=entry[2] end
		end
		for _,fn in ipairs(callbacks) do fn(...) end
	end
	env.ents = {
		GetAll=function() return env.objects end,
		FindByClass=function() return env.info and {env.info} or {} end
	}
	env.GravHull = {SetCellCollision=function(ent,v) ent.collision=v end,
		HasHullCollision=function() return false end, TraceLine=nop, SHIPS={}}
	env.util = {AddNetworkString=nop, TraceHull=nop, TraceEntity=nop, CRC=function() return "12" end}
	env.game = {CleanUpMap=function(skip,filters,callback)
		assert(skip and #filters==1)
		env.fire("PreCleanupMap")
		env.fire("PostCleanupMap")
		callback()
		return "clean"
	end}
	local output, input, cursor
	local net = {}
	env.net=net
	function net.Receive(channel,fn) env.receivers[channel]=fn end
	function net.Start(channel,unreliable)
		assert(not unreliable and not output)
		output={channel=channel}
	end
	function net.Send(ply)
		assert(server and env.IsValid(ply))
		local list=env.packets[ply] or {}
		env.packets[ply]=list
		list[#list+1]=output
		output=nil
	end
	function net.SendToServer()
		assert(not server and output.channel=="maprepeat_ready")
		output=nil
	end
	for _,kind in ipairs({"UInt","Int","Float","Bool","String"}) do
		net["Write"..kind]=function(value,bits)
			assert(value~=nil)
			output[#output+1]={kind,bits,value}
		end
		net["Read"..kind]=function(bits)
			cursor=cursor+1
			local field=input[cursor]
			assert(field and kind==field[1] and bits==field[2],"wire type")
			return field[3]
		end
	end
	function env.receive(packet)
		input, cursor=packet, 0
		env.receivers[packet.channel]()
		assert(cursor==#packet)
	end
	env.include("maprepeat/init.lua")
	return env
end

local s,a,b=realm(true),realm(false,1),realm(false,2)
for _,env in ipairs({s,a,b}) do
	for i=1,3 do env.create(i,"player") end
	for i=4,77 do env.create(i,"prop") end
	env.create(78,"brush")
end
local first,second,leaving=s.Entity(1),s.Entity(2),s.Entity(3)
local brush=s.Entity(78)
s.info={MapRepeatBounds={left=-13824,right=13824,top=-13824,bottom=13824,down=-13824,up=13824,space=10}}
for i=1,35 do s.fire("EntityKeyValue",brush,"cell"..i,"? "..i.." 0") end
-- The info entity already parsed space, even if no key hook saw it.
s.fire("InitPostEntity")
a.fire("InitPostEntity")
b.fire("InitPostEntity")
local map=s.MapRepeat
assert(map.Installed and map.Space==10 and #map.RGen[brush]==35)
local function ready(ply) s.receivers.maprepeat_ready(0,ply) end
ready(first)
ready(first)
ready(leaving)
local function deliver(ply,client)
	local packet=table.remove(s.packets[ply],1)
	assert(packet and packet.channel=="maprepeat_sync")
	client.receive(packet)
end
s.fire("Tick")
deliver(first,a)
assert(not a.MapRepeat and a.util.TraceHull==nop and not a.hooks.SL_MRCollide)
s.fire("PlayerDisconnected",leaving)
-- This traffic never drains while the snapshot is in flight. Initial
-- activation must still complete when the original rows have been sent.
for frame=1,3 do
	for i=4,77 do map.SetCell(s.Entity(i),frame.." 0 0") end
	s.fire("Tick")
	deliver(first,a)
end
assert(a.MapRepeat and a.MapRepeat.Installed and #s.packets[leaving]==1)
assert(a.MapRepeat.Space==10 and #a.MapRepeat.RGen[a.Entity(78)]==35)
assert(a.util.TraceHull~=nop and a.hooks.SL_MRCollide)
-- A slow LocalPlayer and a reusable slot outside PVS.
local me=b.objects[2]
b.objects[2]=nil
b.objects[76]=nil
ready(second)
for i=1,4 do s.fire("Tick") end
local function drain(ply,client)
	while #s.packets[ply]>0 do deliver(ply,client) end
end
drain(first,a)
drain(second,b)
assert(not b.MapRepeat and b.hooks.MR_WaitForPlayer)
b.objects[2]=me
b.fire("Think")
assert(b.MapRepeat and b.MapRepeat.Installed)
for _,client in ipairs({a,b}) do
	local mr=client.MapRepeat
	assert(mr.CelledEnts[client.Entity(5)]=="3 0 0")
	mr.GenCell("-2 34 0")
	assert(mr.InCell(client.Entity(78),"-2 34 0"))
end
local wrong=b.create(76,"prop",99999)
b.fire("NetworkEntityCreated",wrong)
b.fire("Think")
assert(not b.MapRepeat.CelledEnts[wrong])
local right=b.create(76,"prop")
b.fire("NetworkEntityCreated",right)
b.fire("Think")
assert(b.MapRepeat.CelledEnts[right]=="3 0 0")
s.fire("EntityRemoved",s.Entity(76))
s.objects[76]=nil
s.fire("Tick")
deliver(second,b)
assert(not b.MapRepeat.CelledEnts[right])

-- Gravity survives a multi-digit coordinate change and a hull crossing.
local function bone(enabled)
	return {index=900, enabled=enabled, IsGravityEnabled=function(self) return self.enabled end,
		EnableGravity=function(self,value) self.enabled=value end}
end
local prop=s.Entity(6)
prop.bones={bone(true),bone(false)}
for _,ent in ipairs({first,prop}) do map.SetCell(ent,"10 10 9"); map.SetCell(ent,"10 10 10") end
assert(first.gravity==0.0001 and not prop.bones[1].enabled and not prop.bones[2].enabled)
for _,ent in ipairs({first,prop}) do map.SetCell(ent,"-10 -20 11"); map.SetCell(ent,"10 10 9") end
assert(first.gravity==0.65 and prop.bones[1].enabled and not prop.bones[2].enabled)
first.GHGravityBefore,first.gravity=0.65,0.3
map.SetCell(first,"10 10 10")
assert(first.GHGravityBefore==0.0001 and first.gravity==0.3)
map.SetCell(first,"10 10 9")
assert(first.GHGravityBefore==0.65 and first.gravity==0.3)
first.GHGravityBefore,first.gravity=nil,0.65
map.SetCell(first,"10 10 10")
s.fire("Tick")
drain(first,a)
assert(a.LocalPlayer().CellStr=="10 10 10")

local callbacks=0
local function cleanup()
	local filters={"func_brush"}
	local result=s.game.CleanUpMap(true,filters,function() callbacks=callbacks+1 end)
	assert(result=="clean" and #filters==1)
end
s.info.MapRepeatBounds.space=0
cleanup()
assert(callbacks==1 and s.MapRepeat and not s.MapRepeat.Space and first.gravity==0.65)
for i=1,4 do s.fire("Tick") end
drain(first,a)
assert(a.MapRepeat and not a.MapRepeat.Space)
s.info=nil
cleanup()
drain(first,a)
assert(callbacks==2 and not s.MapRepeat and not a.MapRepeat)
assert(a.util.TraceHull==nop and s.util.TraceHull==nop and not s.hooks.MR_Send)
assert(not first.Cells and not a.LocalPlayer().CellStr and not a.hooks.SL_MRScene)
print("PASS  reliable join under load, slow client, disconnect, PVS, gravity, cleanup callbacks and deactivation")

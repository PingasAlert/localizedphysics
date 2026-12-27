-- Run the actual trace and coordinate adapters around a deterministic
-- engine stand-in. The bundled map repeats every 27,648 units per axis.
local vector = {}
vector.__index = vector
function Vector(x,y,z) return setmetatable({x=x or 0, y=y or 0, z=z or 0}, vector) end
function vector.__add(a,b) return Vector(a.x+b.x, a.y+b.y, a.z+b.z) end
function vector.__sub(a,b) return Vector(a.x-b.x, a.y-b.y, a.z-b.z) end
function vector.__mul(a,b) return Vector(a.x*b, a.y*b, a.z*b) end
function WorldToLocal(v, _, origin) return v-origin end
function LocalToWorld(v, _, origin) return v+origin end
function IsEntity(e) return type(e)=="table" and e.class ~= nil end
function IsValid(e) return IsEntity(e) end

local function object(name, cell)
	return {class=name, cell=cell, GetClass=function(self) return self.class end}
end
local function near(a,b) assert(math.abs(a-b)<0.00001, a.." expected "..b) end
local function exercise(server)
	SERVER, CLIENT = server, not server
	local player = {}
	function FindMetaTable(name) assert(name=="Player") return player end
	local mr = {Cells={}, Sync={left=-13824,right=13824,top=-13824,bottom=13824,down=-13824,up=13824}}
	function mr.InCell(e,cell)
		assert(mr.Cells[cell] and mr.Cells[cell].gen)
		return e.cell==cell
	end
	function mr.Override(tbl,key,fn) tbl[key]=fn end
	function mr.ForgetGenerated(key) mr.Cells[key]=nil end
	MapRepeat=mr
	dofile("lua/maprepeat/sh_cells.lua")
	local swept = object("swept","0 0 0")
	local a = object("door","0 0 0")
	local b = object("wall","1 0 0")
	local chosen, frac, solid, calls, last
	local function raw(query, subject)
		calls=calls+1
		last=query
		if subject then assert(subject==swept) end
		local hit=chosen and query.filter(chosen) or false
		local output=query.output or {}
		output.Entity=hit and chosen or nil
		output.Hit=hit
		output.Fraction=hit and frac or 1
		output.StartSolid=hit and solid or false
		output.FractionLeftSolid=output.StartSolid and 0.2 or 0
		output.StartPos=query.start
		output.HitPos=query.start+(query.endpos-query.start)*output.Fraction
		output.PhysicsBone=4
		return output
	end
	util={TraceLine=raw,TraceHull=raw,TraceEntity=function(q,e) assert(e==swept) return raw(q,e) end}
	function util.QuickTrace(origin,dir,filter)
		return util.TraceLine({start=origin,endpos=origin+dir,filter=filter})
	end
	local ship, ghost = {}, {}
	function ship:GetPos() return Vector(27648+400) end
	function ghost:GetRealPos() return Vector(-13824) end
	function ship:GetAngles() return 0 end
	function ghost:GetRealAngles() return 0 end
	GravHull={TraceLine=raw, HullFrame=function(ent) if ent.occupant then return ship,ghost end end}
	dofile("lua/gravityhull/sh_playeroverrides.lua")
	dofile("lua/maprepeat/sh_traces.lua")
	local spec={start=Vector(13814),endpos=Vector(13854),mins=Vector(0,-1),maxs=Vector(0,2),
		mask=7,collisiongroup=5,ignoreworld=true,hitclientonly=true,output={},custom="retained"}
	for _,run in ipairs({util.TraceLine,util.TraceHull,util.TraceEntity}) do
		for _=1,2 do
			chosen,frac,solid,calls=b,0.5,false,0
			local tr=run(spec,swept)
			assert(calls==2 and tr==spec.output and tr.Hit and tr.Entity==b and tr.PhysicsBone==4)
			near(tr.StartPos.x,13814)
			near(tr.HitPos.x,13839)
			near(tr.Fraction,0.625)
			assert(spec.start.x==13814 and spec.endpos.x==13854 and spec.filter==nil)
			assert(last.start.x==-13824 and last.endpos.x==-13794 and last.output==spec.output)
			assert(last.hitclientonly and last.ignoreworld and last.collisiongroup==5 and last.mask==7)
			assert(last.custom=="retained" and last.mins==spec.mins and last.maxs==spec.maxs)
		end
		-- A hit in the starting cell stops traversal and preserves native data.
		chosen,frac,calls=a,0.5,0
		local tr=run(spec,swept)
		assert(calls==1 and tr.Entity==a)
		near(tr.Fraction,0.125)
		near(tr.HitPos.x,13819)
		chosen=b
		for _,filter in ipairs({b,{b},{"wall"},{a,"wall"}}) do
			spec.filter=filter
			assert(not run(spec,swept).Hit and spec.filter==filter)
			spec.whitelist=true
			assert(run(spec,swept).Hit==(filter~=b))
			spec.whitelist=nil
		end
		local candidates=0
		spec.filter=function(ent) candidates=candidates+1 return ent==b end
		assert(run(spec,swept).Hit and candidates==1)
		spec.filter=nil
		b.occupant=true
		near(run(spec,swept).HitPos.x,27648+415)
		b.occupant=nil
		frac,solid=0,true
		tr=run(spec,swept)
		near(tr.Fraction,0.25)
		assert(not tr.StartSolid and tr.FractionLeftSolid==0)
		solid=false
	end
	chosen,frac=b,0.5
	local edge={start=Vector(13800),endpos=Vector(13820),mins=Vector(-10),maxs=Vector(10)}
	function swept:GetCollisionBounds() return edge.mins,edge.maxs end
	for _,run in ipairs({util.TraceHull,util.TraceEntity}) do
		local hit=run(edge,swept)
		assert(hit.Entity==b)
		near(hit.Fraction,0.85)
		near(hit.HitPos.x,13817)
	end
	assert(not util.TraceLine(edge).Hit)
	-- The shape is wholly in cell 1 even though its pivot is in cell 0.
	edge.mins,edge.maxs=Vector(30),Vector(40)
	near(util.TraceEntity(edge,swept).HitPos.x,13810)
	-- Preserve the first hit if the second overlapping cell misses and
	-- writes a new result into the same caller-provided output table.
	edge.mins,edge.maxs,edge.output=Vector(-10),Vector(10),{tag="keep"}
	chosen,frac=a,0.95
	local best=util.TraceHull(edge)
	assert(best==edge.output and best.tag=="keep" and best.Entity==a)
	near(best.HitPos.x,13819)
	chosen,frac=b,0.5
	assert(not util.TraceLine({start=Vector(0/0)}))
	assert(not util.TraceLine({endpos=Vector(math.huge)}))
	assert(not util.QuickTrace(spec.start,spec.endpos-spec.start,b).Hit)
	assert(util.QuickTrace(spec.start,spec.endpos-spec.start,a).Entity==b)
	for _,axis in ipairs({"x","y","z"}) do
		for _,sign in ipairs({1,-1}) do
			local start,stop=Vector(),Vector()
			start[axis],stop[axis]=sign*13814,sign*13834
			local target=mr.PosToCell(stop)
			chosen,calls=object("panel",target),0
			local tr=util.TraceLine({start=start,endpos=stop})
			assert(calls==2 and tr.Entity==chosen)
			near(tr.HitPos[axis],sign*13829)
			near(tr.Fraction,0.75)
		end
	end
	chosen,calls=object("edge","1 -1 1"),0
	local tr=util.TraceLine({start=Vector(),endpos=Vector(27648,-27648,27648)})
	assert(calls==2 and tr.Entity==chosen)
	near(tr.Fraction,0.75)
	chosen,calls=nil,0
	tr=util.TraceLine({start=Vector(-13824),endpos=Vector(-27648*3+10)})
	assert(calls==3 and not tr.Hit and tr.Fraction==1)
	near(tr.StartPos.x,-13824)
	near(tr.HitPos.x,-27648*3+10)
	tr=util.TraceHull({start=Vector(27650),endpos=Vector(27650)})
	near(tr.HitPos.x,27650)
	near(tr.StartPos.x,27650)
end
exercise(true)
exercise(false)
print("PASS  line, hull, entity and quick traces, filters, output reuse, six faces, corners, skipped cells and hull hits")

-- Exercise the shipped map's actual entities and cell key order.
local dir = arg[0]:match("^(.*[/\\])")
local bsp = assert(io.open(dir .. "../maps/gm_flatinfinite.bsp", "rb"))
assert(bsp:read(4) == "VBSP")
bsp:seek("set", 8)
local start, length = string.unpack("<I4I4", bsp:read(8))
bsp:seek("set", start)
local lump = bsp:read(length)
bsp:close()

local function count(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end
local vector = {}
vector.__index = vector
function Vector(x, y, z) return setmetatable({x=x or 0, y=y or 0, z=z or 0}, vector) end
function vector.__sub(a,b) return Vector(a.x-b.x, a.y-b.y, a.z-b.z) end
function vector:ToScreen() return self end
function IsValid(e) return type(e) == "table" and e.index end
function IsEntity(e) return IsValid(e) end
function LocalPlayer() return nil end
local function entity(id)
	local e = {index=id, draws=0}
	function e:EntIndex() return self.index end
	function e:IsWorld() return false end
	function e:IsWeapon() return false end
	function e:GetRenderMode() return 0 end
	function e:GetNoDraw() return self.hidden end
	function e:SetNoDraw(value) self.hidden = value end
	function e:DrawModel()
		self.draws = self.draws + 1
		if self.broken then error("broken model") end
	end
	return e
end

-- A stable test double models util.CRC without using the Lua random stream.
util = {CRC = function(key)
	local n = 0
	for i=1,#key do n = (n * 31 + key:byte(i)) % 4294967296 end
	return tostring(n)
end}
local named, bounds, keys = {}, {}, {}
for block in lump:gmatch("%b{}") do
	local name = block:match('"targetname" "([^"]+)"')
	local info = block:find('"classname" "info_maprepeat"',1,true)
	if name or info then
		local ent = entity(count(named) + 1)
		named[name or "info"] = ent
		for k,v in block:gmatch('"([^"]+)" "([^"]*)"') do
			if info then bounds[k] = tonumber(v) end
			keys[#keys+1] = {ent,k,v}
		end
	end
end
assert(bounds.left == -13824 and bounds.right == 13824 and bounds.space == 10)

local function realm(server)
	SERVER, CLIENT = server, not server
	local mr = {Sync=bounds, Cells={}, CelledEnts={}}
	MapRepeat = mr
	function mr.AddHook() end
	function mr.OnShutdown() end
	dofile("lua/maprepeat/sh_cells.lua")
	dofile("lua/maprepeat/sh_main.lua")
	return mr
end
local sv = realm(true)
for _,key in ipairs(keys) do sv.ApplyKeyValue(table.unpack(key)) end
sv.FinalizeRules()
assert(#sv.RGen[named.road_x] == 3 and #sv.RGen[named.road_y] == 3)
assert(#sv.RGen[named.asteroids] == 7 and sv.Space == 10)
for _,axis in ipairs({-20,0,20}) do
	assert(sv.GenCell("42 "..axis.." 0")[named.road_x])
	assert(sv.GenCell(axis.." -42 0")[named.road_y])
end
assert(not sv.GenCell("0 -21 0")[named.road_x])
assert(sv.GenCell("10 10 9")[named.platform] and not sv.GenCell("10 10 10")[named.platform])
assert(sv.GenCell("0 0 30")[named.asteroids])
local obj = entity(999)
sv.ApplyKeyValue(obj,"cell2","? -4 1")
sv.ApplyKeyValue(obj,"ref","1 2 3")
sv.ApplyKeyValue(obj,"cell1","0 1 2")
sv.ApplyKeyValue(obj,"cell3","bad ? 3")
sv.ApplyKeyValue(obj,"cell4","%101 ? 3")
sv.FinalizeRules()
assert(#sv.RGen[obj]==2 and sv.GenCell("-12 -2 4")[obj] and sv.GenCell("1 3 5")[obj])

local p = sv.CellToArray(" +20 -3 10 ")
assert(p[1]==20 and p[2]==-3 and p[3]==10)
assert(sv.CellKey(-0.0,10.0,-12)=="0 10 -12")
for _,bad in ipairs({"1", "9 10", "1 a 3", "1 2 3 4", "0 0 1.5", "1 2 2147483648", {}}) do
	assert(not sv.CellToArray(bad) and not sv.GenCell(bad))
end
local a, b = Vector(13824, -13824, -13825), Vector(13825, -13824, -13830)
local cell, first, last = sv.PosToCell(a,b)
assert(cell=="1 0 -1" and first.x==-13824 and first.y==-13824 and first.z==13823)
assert(last.x==-13823 and last.z==13818 and a.x==13824 and b.x==13825)
local back = sv.CellToPos(first,cell)
assert(back.x==a.x and back.y==a.y and back.z==a.z and first.x==-13824)

-- Replay a late snapshot against cells already visited in a different order.
local cl = realm(false)
cl.GenCell("10 10 9")
for ent,rules in pairs(sv.RGen) do cl.SetRules(ent,rules) end
assert(cl.InCell(named.platform,"10 10 9"))
local pinned = entity(1000)
cl.SetCell(pinned,"0 0 0")
for x=150,-150,-1 do
	local key = x.." 0 0"
	assert(cl.GenCell(key)[named.house1] == sv.GenCell(key)[named.house1])
end
assert(count(cl.Cells)<=128 and count(sv.Cells)<=128 and cl.InCell(pinned,"0 0 0"))
assert(cl.GenCell("10 10 9")[named.platform])
for i=1,140 do cl.SetCell(entity(2000+i),i.." 10 10") end
assert(count(cl.Cells)>128)
local release = {}
for ent, cellKey in pairs(cl.CelledEnts) do
	if type(cellKey)=="string" and ent~=pinned then release[#release+1]=ent end
end
for _,ent in ipairs(release) do cl.ClearCells(ent) end
cl.GenCell("150 20 0")
assert(count(cl.Cells)<=128 and cl.InCell(pinned,"0 0 0"))

-- The client must draw one complete neighboring layer per color pass.
local hooks, offsets, errors, cameras, starts = {}, {}, 0, 0, 0
function cl.AddHook(name, id, fn) hooks[name] = fn end
function cl.OnShutdown(fn) hooks.shutdown = fn end
function cl.Override(t,k,f) t[k]=f end
function FindMetaTable() return vector end
function EyePos() return Vector(0,0,10) end
function RenderAngles() return 0 end
function ErrorNoHalt(msg) assert(msg:find("broken model")); errors=errors+1 end
local occupant = entity(1201)
GravHull = {HasHullCollision=function(ent) return ent==occupant end}
cam = {
	Start3D=function(pos)
		cameras=cameras+1
		local key = cl.CellKey(-pos.x/27648,-pos.y/27648,(10-pos.z)/27648)
		assert(offsets[key] and key~="0 0 0")
		starts=starts+1
	end,
	End3D=function() cameras=cameras-1 end
}
local ply = entity(1001)
function LocalPlayer() return ply end
function ply:GetViewEntity() return self end
cl.SetCell(ply,"10 10 10")
cl.SetCell(occupant,"10 10 9")
dofile("lua/maprepeat/cl_main.lua")
local drawCell=cl.DrawCell
function cl.DrawCell(x,y,z,center)
	local key=cl.CellKey(x,y,z)
	assert(not offsets[key] and key~="0 0 0")
	assert(math.abs(x)<=1 and math.abs(y)<=1 and math.abs(z)<=1)
	offsets[key]=true
	drawCell(x,y,z,center)
end
local position = Vector(11*27648,10*27648,10*27648)
assert(position:ToScreen().x==27648 and position.x==11*27648 and EyePos().z==10*27648+10)
named.fort.hidden=true
named.platform.broken=true
hooks.RenderScene()
assert(named.platform.hidden and not ply.hidden)
hooks.PostDrawOpaqueRenderables(true,false,false)
hooks.PostDrawOpaqueRenderables(false,true,false)
assert(count(offsets)==0)
hooks.PostDrawOpaqueRenderables(false,false,false)
assert(count(offsets)==26 and starts==1 and cameras==0 and errors==1 and named.platform.draws==1)
assert(not occupant.hidden and occupant.draws==0)
hooks.PostRender()
assert(not named.platform.hidden and named.fort.hidden)
hooks.RenderScene()
hooks.shutdown()
assert(not named.platform.hidden and named.fort.hidden)
-- Other addons may keep references to the old wrappers after unloading.
MapRepeat = nil
assert(EyePos().z==10 and position:ToScreen()==position)
print("PASS  bundled gm_flatinfinite rules, signed coordinates, bounded cache, late replay, 26 neighbors and balanced drawing")

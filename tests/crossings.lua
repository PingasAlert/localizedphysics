-- Exercise the actual six brush definitions and bounds in gm_flatinfinite.
local here = arg[0]:match("^(.*[/\\])")
local map = assert(io.open(here .. "../maps/gm_flatinfinite.bsp", "rb"))
assert(map:read(4) == "VBSP")
map:seek("set", 8)
local offset, size = string.unpack("<I4I4", map:read(8))
map:seek("set", offset)
local entities = map:read(size)
map:close()
ENT = {SetTrigger = function(self, state) self.trigger = state end}
dofile("lua/entities/func_maprepeat/init.lua")
local bounds, faces = {}, {}
for block in entities:gmatch("{([^}]+)}") do
	local kv = {}
	for key, value in block:gmatch('"([^"]+)"%s+"([^"]*)"') do kv[key] = value end
	if kv.classname == "func_maprepeat" then
		local brush = setmetatable({valid = true}, {__index = ENT})
		for key, value in pairs(kv) do brush:KeyValue(key, value) end
		brush:Initialize()
		assert(brush.trigger and brush.Dir and brush.Out == -brush.In)
		faces[#faces + 1] = brush
	elseif kv.classname == "info_maprepeat" then
		for key, value in pairs(kv) do bounds[key] = tonumber(value) end
	end
end
assert(#faces == 6 and bounds.left == -13824 and bounds.right == 13824)

local vec = {}
vec.__index = vec
function Vector(x,y,z) return setmetatable({x=x or 0, y=y or 0, z=z or 0},vec) end
function vec.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function vec.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function vec.__eq(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
function vec:DistToSqr(other)
	local d = self - other
	return d.x^2 + d.y^2 + d.z^2
end
vector_origin = Vector()
SERVER = true
MOVETYPE_NONE, MOVETYPE_PUSH, MOVETYPE_VPHYSICS = 0, 7, 6
local time, tasks = 1, {}
function CurTime() return time end
timer = {Simple = function(delay, fn) assert(delay == 0) tasks[#tasks + 1] = fn end}
local function flush()
	for _, task in ipairs(tasks) do task() end
	tasks = {}
end

local ent, phys, people = {}, {}, {}
ent.__index, phys.__index = ent, phys
local metas = {Entity=ent, Vehicle={}, PhysObj=phys}
function FindMetaTable(name) return metas[name] end
function IsValid(obj) return obj and obj.valid end
player = {GetAll = function() return people end}
local key = 0
local function make(kind, pos)
	key = key + 1
	return setmetatable({kind=kind, valid=true, id=key, pos=pos or Vector(), angle=123, moves=0,
		cellsSet=0, bones={}, wheels={}, children={}, weapons={}, vel=Vector(57,32,100)}, ent)
end
function ent:EntIndex() return self.id end
function ent:IsMarkedForDeletion() return false end
function ent:IsEFlagSet() return self.serverOnly end
function ent:IsWorld() return false end
function ent:IsPlayer() return self.kind == "player" end
function ent:IsNPC() return self.kind == "npc" end
function ent:IsVehicle() return self.kind == "jeep" or self.kind == "seat" end
function ent:IsWeapon() return self.kind == "weapon" end
function ent:GetClass() return self.kind end
function ent:InVehicle() return self.car ~= nil end
function ent:GetVehicle() return self.car end
function ent:GetOwner() return self.owner end
function ent:GetDriver() return self.driver end
function ent:GetWeapons() return self.weapons end
function ent:GetMoveParent() return self.parent end
function ent:GetParent() return nil end
function ent:GetChildren() return self.children end
function ent:IsConstrained() return self.group ~= nil end
function ent:GetMoveType() return self.parent and MOVETYPE_NONE or 6 end
function ent:GetRealPos() return self.pos end
function ent:GetRealAngles() return self.angle end
function ent:GetVelocity() return self.vel end
function ent:SetAngles(a) self.angle = a end
function ent:SetAbsVelocity(v) self.vel = v end
function ent:SetPos(pos, touch) return pos, touch end
function ent:GetPhysicsObjectCount() return #self.bones end
function ent:GetPhysicsObjectNum(i) return self.bones[i+1] end
function ent:GetWheelCount() return #self.wheels end
function ent:GetWheel(i) return self.wheels[i+1] end
function ent:SetRealPos(p, touch)
	assert(touch == false)
	self.moves = self.moves + 1
	self.pos, self.angle, self.vel = p, 0, Vector()
	if self.bones[1] then self.bones[1].pos = p end
	for _, po in ipairs(self.bones) do po.vel, po.spin = Vector(), Vector() end
end
local function body(obj, pos)
	return setmetatable({valid=true, ent=obj, pos=pos, angle=76, vel=Vector(54,0,1),
		spin=Vector(1,2,3), moves=0, collide=false}, phys)
end
function phys:GetEntity() return self.ent end
function phys:GetPos() return self.pos end
function phys:SetPos(v, teleport)
	self.moves, self.pos, self.flag, self.collide = self.moves+1, v, teleport, true
	return "moved"
end
function phys:GetVelocity() return self.vel end
function phys:GetAngleVelocity() return self.spin end
function phys:GetAngles() return self.angle end
function phys:IsAsleep() return false end
function phys:IsCollisionEnabled() return self.collide end
function phys:EnableCollisions(v) self.collide = v end
function phys:SetVelocityInstantaneous(v) self.vel = v end
function phys:SetAngleVelocityInstantaneous(v) self.spin = v end
function phys:LocalToWorld(pos) return self.pos + pos end
function phys:WorldToLocal(pos) return pos - self.pos end

GravHull = {SHIPS={}, ConstrainedEntities=function(e) return e.group end,
	AntiTeleport=function(p, pos) p.lastPos = pos end}
local mr = {Sync=bounds, PosWrap=0, Transition={}, Cells={}}
MapRepeat = mr
local hooks, restore = {}, {}
function mr.AddHook(event, id, fn) hooks[event] = fn end
function mr.Override(t, name, value)
	local old = t[name]
	t[name] = value
	restore[#restore + 1] = function() t[name] = old end
end
local previous = function() error("unexpected vehicle override") end
metas.Vehicle.SetPos = previous
function mr.SetCell(e, cell)
	e.Cells, e.cellsSet = {cell}, e.cellsSet+1
end
dofile("lua/maprepeat/sh_cells.lua")
dofile("lua/maprepeat/sv_crossings.lua")
assert(metas.Vehicle.SetPos == ent.SetPos)

local function trip(face)
	time = time + 1
	local start, delta = Vector(31, 82, 210), Vector()
	local sign = face.In > 0 and 1 or -1
	start[face.Dir], delta[face.Dir] = face.In + 7*sign, face.Out-face.In
	local axis = Vector()
	axis[face.Dir] = sign
	local dest = mr.CellKey(axis.x, axis.y, axis.z)
	local jeep, cargo, seat = make("jeep", start), make("cargo", start+Vector(5,8,12)), make("seat")
	local driver, passenger, extra = make("player"), make("player"), make("player")
	local room, gun, child = make("player"), make("weapon"), make("prop")
	local nearby = make("jeep", start)
	local parts = {[cargo]=cargo,[jeep]=jeep}
	jeep.group, cargo.group = parts, parts
	seat.parent, jeep.children = jeep, {seat}
	child.parent, seat.children = seat, {child}
	jeep.driver, driver.car = driver, jeep
	seat.driver, passenger.car, extra.car = passenger, seat, jeep
	passenger.weapons, gun.owner = {gun}, passenger
	room.InShip = jeep
	GravHull.SHIPS[jeep] = {Contents={[room]=room}}
	people = {driver,passenger,extra,room}
	jeep.bones = {body(jeep,start)}
	jeep.wheels = {body(jeep,start+Vector(13,0,0))}
	cargo.bones = {body(cargo,cargo.pos),body(cargo,cargo.pos+Vector(18,0,0))}
	local attached = {driver,passenger,extra,seat,child,room,gun}
	for _, e in ipairs({seat,cargo,jeep,driver,nearby}) do
		face:StartTouch(e)
		face:Touch(e)
	end
	assert(jeep.moves == 0 and #tasks == 5)
	flush()
	for _, e in ipairs({jeep,cargo,nearby}) do
		assert(e.moves == 1 and e.cellsSet == 1 and e.Cells[1] == dest)
		assert(e.angle == 123)
	end
	for _, e in ipairs(attached) do
		assert(e.moves == 0 and e.cellsSet == 1 and e.Cells[1] == dest)
	end
	assert(jeep.pos == start+delta and jeep.wheels[1].pos == jeep.pos + Vector(13,0,0))
	assert(jeep.bones[1].moves == 0 and jeep.bones[1].vel == Vector(54,0,1))
	assert(jeep.bones[1].spin == Vector(1,2,3))
	assert(cargo.bones[2].moves == 1 and cargo.bones[2].flag and not cargo.bones[2].collide)
	assert(cargo.bones[2]:GetPos() == start + Vector(23,8,12))
	face:Touch(jeep)
	assert(#tasks == 0)
	local opposite
	for _, other in ipairs(faces) do
		if other.Dir == face.Dir and other.In == face.Out then opposite = other end
	end
	time = time + 1
	opposite:Touch(cargo)
	flush()
	assert(jeep.moves == 1, "trailer pulled vehicle back")
	jeep.pos[face.Dir] = face.Out - 5*sign
	opposite:Touch(cargo)
	flush()
	assert(jeep.moves == 2 and jeep.Cells[1] == "0 0 0")
	for _, e in ipairs(attached) do assert(e.moves == 0 and e.Cells[1] == "0 0 0") end
end
for _, face in ipairs(faces) do trip(face) end

local owner, car, seat, child = make("player"), make("jeep"), make("seat"), make("prop")
owner.Cells = {"-10 13 9"}
car.children, seat.parent, seat.children, child.parent = {seat}, car, {child}, seat
mr.AssignSpawn(car, owner)
assert(child.Cells[1] == "-10 13 9" and seat.Cells[1] == car.Cells[1])
local late = make("seat")
late.parent = car
mr.AssignSpawn(late)
assert(late.Cells[1] == "-10 13 9")
local rider, weapon = make("player"), make("weapon")
rider.car, rider.weapons, weapon.owner = late, {weapon}, rider
hooks.PlayerEnteredVehicle(rider, late)
assert(weapon.Cells[1] == "-10 13 9" and rider.Cells[1] == late.Cells[1])
local orphan = make("npc")
mr.AssignSpawn(orphan)
assert(orphan.Cells[1] == "0 0 0")
local static = make("brush")
static.Cells, mr.RGen[static] = {"0 0 9"}, {{"?","?","9"}}
mr.AssignSpawn(static, owner)
assert(static.cellsSet == 0 and body(static, Vector()):GetPos() == Vector())
local hidden = make("prop")
hidden.SLIsGhost = true
mr.AssignSpawn(hidden, owner)
assert(not hidden.Cells)
local effect = make("effect")
effect.serverOnly = true
mr.AssignSpawn(effect, owner)
assert(not effect.Cells)

local po = body(car, Vector())
local point = Vector(27648+13822, 0, 0)
assert(po:SetPos(point, false) == "moved" and po.flag == false and point.x == 41470)
assert(po:GetPos() == point and po:RealGetPos().x == 13822)
assert(po:SetPos(Vector(0/0,0,0)) == nil and po.moves == 1)
local anchor = point + Vector(10,0,0)
assert(po:WorldToLocal(anchor).x == 10 and po:LocalToWorld(Vector(10,0,0)) == anchor)
mr.PosWrap = 1
po:SetPos(Vector(24,0,0),true)
assert(po.flag and po:GetPos().x == 24 and car.Cells[1] == "1 0 0")
mr.PosWrap = 0

local walker = make("player",Vector(13820,0,0))
local plusX
for _, face in ipairs(faces) do if face.Dir == "x" and face.In > 0 then plusX = face end end
plusX:StartTouch(walker)
flush()
assert(walker.moves == 0)
walker.pos.x = 13825
plusX:Touch(walker)
flush()
assert(walker.pos.x == -13823 and walker.lastPos == walker.pos and walker.vel == Vector(57,32,100))
local cancelled = make("jeep",Vector(14000,0,0))
plusX:StartTouch(cancelled)
MapRepeat = nil
flush()
assert(cancelled.moves == 0)
for i = #restore,1,-1 do restore[i]() end
assert(metas.Vehicle.SetPos == previous and not phys.RealGetPos and not phys.RealSetPos)
print("PASS  six BSP faces, two vehicles, return trips, seats, drivers, weapons, cargo, hulls, wheels and physics anchors")

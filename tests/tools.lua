-- Simulate the Sandbox SWEP contract with a flipped room and one bone.
unpack = table.unpack
local function noop() end
local metas = {Entity = {}, PhysObj = {}}
function FindMetaTable(name) return metas[name] end
function IsValid(ent) return type(ent) == "table" and ent.valid end
local function entity(props)
	local ent = props or {}
	ent.valid = true
	function ent:IsMarkedForDeletion() return self.removing end
	return ent
end
local root, ghost, player, ordinary = entity({x = 100}), entity(), entity(), entity()
function root:GetPos() return self.x end
function root:LocalToWorld(x) return self.x - x end
function root:WorldToLocal(x) return self.x - x end
function ghost:GetRealPos() return 1000 end
function ghost:RealLocalToWorld(x) return x + 1000 end
function ghost:RealWorldToLocal(x) return x - 1000 end

local real, phys = entity({InShip = root}), entity()
local proxy = entity({SLIsGhost = true, SLMyGhost = real})
local companion = entity({InShip = root})
local insideProxy = entity({SLIsGhost = true, SLMyGhost = ordinary, InShip = root})
function phys:WorldToLocal(x) return x - 1006 end
function phys:LocalToWorld(x) return x + 1006 end
local ship = {MainGhost = ghost, Ghosts = {[ghost] = root}}
root.Ghost, ghost.MyShip = ghost, root
local GH = {
	SHIPS = {[root] = ship},
	PHYSGHOSTS = {[real] = proxy, [ordinary] = insideProxy}
}
GravHull = GH
local transfers = 0
function GH.ConstrainedEntities(ent)
	assert(ent == real)
	return {[real] = real, [companion] = companion}
end
function GH.ShipSpit(hull, ent, _, _, _, noTransfer)
	assert(noTransfer and hull == ent.InShip)
	transfers = transfers + 1
	ent.InShip = nil
end
function GH.ShipEat(hull, ent)
	assert(not ent.InShip)
	ent.InShip = hull
	return true
end
function GH.ReleasePhysGhost(ent, copy)
	assert(GH.PHYSGHOSTS[ent] == copy)
	GH.PHYSGHOSTS[ent] = nil
end

local received, returnValues, fail, wrap
local function native(...)
	received = table.pack(...)
	if wrap then assert(MapRepeat.PosWrap == wrap) end
	if fail then error("rejected") end
	return unpack(returnValues, 1, returnValues.n)
end
constraint = {Weld = native, Keepupright = native, Rope = native, Hydraulic = native, NoCollide = native}
dofile("lua/gravityhull/sv_overrides.lua")
local tool = {Objects = {}}
function tool:SetObject(i, ent, pos, bone, _, normal)
	self.Objects[i] = {
		Ent = ent, Phys = bone, Pos = bone:WorldToLocal(pos),
		Normal = bone:WorldToLocal(pos + normal)
	}
end
function tool:GetPos(i) return self.Objects[i].Phys:LocalToWorld(self.Objects[i].Pos) end
function tool:GetNormal(i) return self.Objects[i].Phys:LocalToWorld(self.Objects[i].Normal) - self:GetPos(i) end
local trace, calls, clicks, permissions = nil, 0, 0, 0
local weapon = {}
function weapon:DoToolTrace()
	calls = calls + 1
	return trace
end
function weapon:GetOwner() return player end
function weapon:GetToolObject() return tool end
local callbacks = {}
hook = {Add = function(event, _, fn) callbacks[event] = fn end}
weapons = {GetStored = function(class) assert(class == "gmod_tool") return weapon end}
dofile("lua/gravityhull/sv_tools.lua")
assert(not callbacks.CanTool)
callbacks.PreRegisterSWEP(weapon, "gmod_tool")
local untouched = {DoToolTrace = noop}
callbacks.PreRegisterSWEP(untouched, "weapon_test")
assert(untouched.DoToolTrace == noop)
local function stockAction(button, allowed, expected)
	local previous = calls
	local result = weapon:DoToolTrace()
	assert(calls == previous + 1)
	if not result then return end
	assert(result.Entity == expected)
	permissions = permissions + 1
	if not allowed then return end
	clicks = clicks + 1
	if button == 1 then
		tool:SetObject(1, result.Entity, result.HitPos, phys, 0, result.HitNormal)
	end
	return result
end
trace = {Entity = ordinary}
assert(stockAction(2, true, ordinary) == trace and not tool.GHAnchors)
for button = 1, 3 do
	for _, allowed in ipairs({false, true}) do
		trace = {Entity = proxy, HitPos = 91, HitNormal = -1}
		local result = stockAction(button, allowed, real)
		assert((result ~= nil) == allowed)
	end
end
assert(permissions == 7 and clicks == 4 and transfers == 0)
assert(tool.Objects[1].Pos == 3 and tool.Objects[1].Normal == 4)
assert(tool:GetPos(1) == 91 and tool:GetNormal(1) == -1)
root.x = 110
assert(tool:GetPos(1) == 101 and tool:GetNormal(1) == -1)
trace = {Entity = ghost, HitPos = 1002, HitNormal = 1}
assert(not stockAction(1, true, root), "hidden room was accessible from outside")
player.InShip = root
local panel = stockAction(2, true, root)
assert(panel.HitPos == 108 and panel.HitNormal == -1)
trace = {Entity = insideProxy, HitPos = 90, HitNormal = 1}
local door = stockAction(2, true, ordinary)
assert(door.HitPos == 90 and door.HitNormal == -1)
trace = {Entity = insideProxy, HitPos = 1020, HitNormal = 1, HullTrace = true}
assert(stockAction(2, true, ordinary).HitPos == 90)
MapRepeat = {PosToCell = function(x) return "1 0 0", x - 27648 end}
trace = {Entity = insideProxy, HitPos = 90, HitNormal = 1, HullTrace = true}
assert(stockAction(2, true, ordinary).HitPos == 90, "projected occupant hit transformed twice")
trace = {Entity = ghost, HitPos = 27648 + 1002, HitNormal = 1}
assert(stockAction(2, true, root).HitPos == 108, "panel cell offset leaked into room anchor")
MapRepeat = nil
trace = {Entity = entity({SLIsGhost = true, SLMyGhost = real})}
assert(not stockAction(2, true, real), "stale copy was used")
assert(transfers == 0)

-- Preserve identities, argument count, nil holes and trailing nil returns.
local x, y, controller = {}, {}, {}
returnValues = table.pack("rope", controller)
local a, b = constraint.Rope(ordinary, root, 0, 0, x, y, nil, 10, nil)
assert(a == "rope" and b == controller and received.n == 9)
assert(received[5] == x and received[6] == y and received[8] == 10)
constraint.Keepupright(proxy, x, 3)
assert(received[1] == real and received[2] == x and received[3] == 3)
constraint.NoCollide(proxy, ghost, 0, 0)
assert(received[1] == real and received[2] == root and transfers == 0)
MapRepeat = {PosWrap = 4}
wrap = 5
fail = true
assert(not pcall(constraint.Weld, ordinary, root, 0, 0))
assert(MapRepeat.PosWrap == 4)
fail = false
returnValues = table.pack("hydraulic", nil, controller, "slider", nil)
local out = table.pack(constraint.Hydraulic(player, proxy, companion, 0, 1, x, y, nil, 5, nil))
assert(received.n == 10 and received[1] == player and received[2] == real and received[3] == companion)
assert(received[6] == x and received[7] == y and received[9] == 5)
assert(out.n == 5 and out[1] == "hydraulic" and not out[2] and out[3] == controller and out[4] == "slider")
assert(MapRepeat.PosWrap == 4 and transfers == 0)

-- Both a thrown error and an ordinary engine rejection restore the entire group.
player.InShip = nil
for _, throws in ipairs({true, false}) do
	fail = throws
	returnValues = table.pack(false, nil)
	local ok, result = pcall(constraint.Weld, proxy, ghost, 0, 0)
	if throws then assert(not ok and result:find("rejected")) else assert(ok and result == false) end
	assert(MapRepeat.PosWrap == 4 and received[1] == real and received[2] == root)
	assert(real.InShip == root and companion.InShip == root and GH.PHYSGHOSTS[real] == proxy)
end
assert(transfers == 4)
MapRepeat, wrap = nil, nil
returnValues = table.pack("weld")
assert(constraint.Weld(proxy, ghost, 0, 0) == "weld")
assert(not real.InShip and not companion.InShip and not GH.PHYSGHOSTS[real])
assert(transfers == 6)
print("PASS  tool dispatch, denied actions, rotated anchors, argument and return preservation, constraint rollback")

-- Wire Hydraulic takes two local bone anchors through the stock tool API.
-- Its fixed option builds an Elastic and a Slider from the same endpoints.
do
	local first, second = entity({InShip=root}), entity({InShip=root})
	local a, b = entity({SLIsGhost=true, SLMyGhost=first}), entity({SLIsGhost=true, SLMyGhost=second})
	GH.PHYSGHOSTS[first], GH.PHYSGHOSTS[second] = a, b
	local otherPhys = entity()
	function otherPhys:WorldToLocal(x) return x - 1020 end
	function otherPhys:LocalToWorld(x) return x + 1020 end
	function first:GetPhysicsObjectNum(i) assert(i == 2) return phys end
	function second:GetPhysicsObjectNum(i) assert(i == 4) return otherPhys end
	local objects = {}
	tool = {Objects=objects}
	function tool:SetObject(i, ent, pos, obj, bone, normal)
		objects[i] = {Ent=ent, Phys=obj, Pos=obj:WorldToLocal(pos), Bone=bone, Normal=obj:WorldToLocal(pos+normal)}
	end
	function tool:GetPos(i) return objects[i].Phys:LocalToWorld(objects[i].Pos) end
	function tool:GetNormal(i) return objects[i].Phys:LocalToWorld(objects[i].Normal)-self:GetPos(i) end
	local function endpoint(i, copy, actual, bone, offset, normal)
		trace = {Entity=copy, HitPos=root.x-offset, PhysicsBone=bone, HitNormal=normal}
		local hit = weapon:DoToolTrace()
		assert(hit.Entity == actual)
		local obj = hit.Entity:GetPhysicsObjectNum(hit.PhysicsBone)
		tool:SetObject(i, hit.Entity, hit.HitPos, obj, hit.PhysicsBone, hit.HitNormal)
		assert(tool:GetPos(i) == root.x-offset and tool:GetNormal(i) == normal)
	end
	endpoint(1, a, first, 2, 12, -1)
	root.x = root.x + 75
	endpoint(2, b, second, 4, 18, 1)
	assert(tool:GetPos(1) == root.x-12)
	local cable, rope, slider = entity(), entity(), entity()
	for _, name in ipairs({"Elastic", "Slider"}) do
		constraint[name] = native
		GH.AddConstraintRedirect(name)
		returnValues = name == "Elastic" and table.pack(cable, rope) or table.pack(slider)
		local left, right = objects[1], objects[2]
		local primary, extra = constraint[name](left.Ent, right.Ent, left.Bone, right.Bone, left.Pos, right.Pos, 0)
		assert(primary == returnValues[1] and extra == returnValues[2])
		assert(received[1] == first and received[2] == second and received[3] == 2 and received[4] == 4)
		assert(received[5] == 6 and received[6] == -2 and transfers == 6)
	end
end
print("PASS  Wire Hydraulic endpoints, bone anchors, moving hull, Elastic and Slider results")

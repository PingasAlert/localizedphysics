-- Exercise server and client using a shared simulated wire.
local function noop() end
local function entity(i, generation, class)
	local obj = {index = i, generation = generation or i*10, valid = true, color = "blue"}
	function obj:EntIndex() return self.index end
	function obj:GetCreationID() return self.generation end
	function obj:GetClass() return class or "prop_physics" end
	function obj:GetMoveType() return 6 end
	function obj:GetBoneCount() return 1 end
	function obj:IsVehicle() return false end
	function obj:GetColor() return self.color end
	function obj:SetColor(c) self.color = c end
	return obj
end
local ply, root, ghost, occupant, proxy = entity(1), entity(2), entity(3), entity(4, 9000000, "player"), entity(5)
local visible, collisions, effects = {}, {}, 0
local function spawn(i) visible[i:EntIndex()] = i end
function Entity(index) return visible[index] end
function LocalPlayer() return ply end
function IsValid(e) return e and e.valid end
function Color() return "hidden" end
function EffectData() return {SetEntity = noop, SetOrigin = noop} end
function include(name) dofile("lua/gravityhull/" .. name) end
util = {AddNetworkString = noop, Effect = function() effects = effects + 1 end}
local receivers, hooks, packets = {}, {}, {}
hook = {Add = function(_, name, fn) hooks[name] = fn end}
local output, input, cursor
net = {
	Receive = function(name, fn) receivers[name] = fn end,
	Start = function(name) output = {name = name} end,
	WriteUInt = function(v, n)
		assert(v >= 0 and v < 2^n)
		output[#output+1] = {value = v, bits = n}
	end,
	ReadUInt = function(n)
		cursor = cursor + 1
		assert(input[cursor].bits == n, 'packet schema')
		return input[cursor].value
	end,
	Send = function(target)
		assert(target == ply and output[1].value <= 32)
		packets[#packets+1] = output
	end,
	SendToServer = function() receivers[output.name](0, ply) end
}
local function deliver(packet)
	input, cursor = packet, 0
	receivers[input.name]()
	assert(#input == cursor, 'unused packet data')
end
local function tick(expected)
	hooks.SLSendShipObjects()
	assert(#packets == expected, 'packet count')
	if expected > 0 then
		local packet = table.remove(packets, 1)
		deliver(packet)
		return packet
	end
end
local server = {}
local client = {GetUnwrappedPos = noop, SetHullCollision = function(ent, s, hull)
	collisions[ent] = s and {root = s, hull = hull} or nil
end}
GravHull = server
dofile('lua/gravityhull/sv_sync.lua')
GravHull = client
CreateClientConVar = function() return {GetInt = function() return 0 end} end
concommand = {Add = noop}
Material = noop
dofile("lua/gravityhull/cl_main.lua")
dofile('lua/gravityhull/cl_sync.lua')
spawn(ghost)
spawn(occupant)
spawn(proxy)
server.ShipObject(ghost, true, true, root, root)
server.ShipObject(occupant, true, false, root, ghost)
server.ShipObject(proxy, true, false, root)
tick(0)
hooks.SLRequestShipObjects()
local baseline = tick(1)
assert(not next(collisions) and effects == 0, 'root still out of view')
local wrong = entity(root.index, 1234)
spawn(wrong)
hooks.SLWatchShipObject(wrong)
hooks.SLBindShipObjects()
assert(not next(collisions), 'same slot different creation')
spawn(root)
hooks.SLWatchShipObject(root)
hooks.SLBindShipObjects()
assert(collisions[ghost].hull and collisions[occupant].root == root and not collisions[proxy].hull)
assert(ghost.Ghost == root and root.Hull == ghost)
assert(client.SHIPCONTENTS[occupant].G == ghost and not client.SHIPCONTENTS[proxy])
assert(effects == 1 and occupant.color == "blue")
deliver(baseline)
assert(effects == 1, 'idempotent replay')
hooks.SLRequestShipObjects()
tick(0)
hooks.SLUnbindShipObject(root, true)
assert(effects == 1 and occupant.color == 'blue' and not next(collisions))
hooks.SLWatchShipObject(root)
hooks.SLBindShipObjects()
assert(effects == 2 and occupant.color == 'blue', 'full update')
server.ShipObject(occupant, false, false)
local leave = tick(1)
assert(not collisions[occupant] and occupant.color == 'blue' and not occupant.WasHidden)
local replacement = entity(occupant.index, 112233)
spawn(replacement)
server.ShipObject(replacement, true, false, root, ghost)
tick(1)
deliver(leave)
assert(collisions[replacement] and client.SHIPCONTENTS[replacement], 'stale removal')
proxy.valid = false
hooks.SLForgetShipObject(proxy)
tick(1)
assert(not collisions[proxy])
local waiting = entity(8)
server.ShipObject(waiting, true, false, root, ghost)
tick(1)
server.ShipObject(waiting, false, false)
tick(1)
spawn(waiting)
hooks.SLWatchShipObject(waiting)
hooks.SLBindShipObjects()
assert(not collisions[waiting], 'undo while out of view')
hooks.SLForgetShipClient(ply)
local rows = {}
for i = 11, 80 do
	rows[i] = entity(i)
	spawn(rows[i])
	server.ShipObject(rows[i], true, false, root, ghost)
end
tick(0)
hooks.SLRequestShipObjects()
server.ShipObject(rows[16], false, false)
for _, count in ipairs({32,32,8}) do assert(tick(1)[1].value == count) end
tick(0)
for i = 11, 80 do assert((collisions[rows[i]] ~= nil) == (i ~= 16), 'late cancellation') end
print('PASS  late join, PVS, identity reuse, duplicate rows, collision-only, full update, undo, stale removal, disconnect, 72-row bounded snapshot')

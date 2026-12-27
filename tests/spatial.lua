-- Use a horizontal plane and a rotating room. Angles are deliberately
-- different from vectors, as they are in the game.
local vec = {}
vec.__index = vec
function Vector(x, y, z)
	return setmetatable({x = x or 0, y = y or 0, z = z or 0}, vec)
end
function vec.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vec.__sub(a, b) return Vector(a.x - b.x, a.y - b.y, a.z - b.z) end
function vec.__mul(a, n) return Vector(a.x * n, a.y * n, a.z * n) end
local function rotate(v, angle)
	local c, s = math.cos(math.rad(angle)), math.sin(math.rad(angle))
	return Vector(c * v.x - s * v.y, c * v.y + s * v.x, v.z)
end
local function expect(v, x, y)
	assert(math.abs(v.x - x) < 0.001 and math.abs(v.y - y) < 0.001, tostring(v.x) .. ", " .. tostring(v.y))
end
vector_origin, angle_zero = Vector(), 0
function WorldToLocal(v, a, origin, rot) return rotate(v - origin, -rot), a - rot end
function LocalToWorld(v, a, origin, rot) return rotate(v, rot) + origin, a + rot end
function CurTime() return 1 end
function IsValid(ent) return ent and ent.valid end

local function exercise(server)
	SERVER, CLIENT = server, not server
	local entity, player = {}, {}
	setmetatable(player, {__index = entity})
	function FindMetaTable(name) return name == "Entity" and entity or player end
	local function make(x, y, a, meta)
		return setmetatable({pos = Vector(x, y), ang = a or 0, valid = true}, {__index = meta or entity})
	end
	function entity:GetPos() return self.pos end
	function entity:GetAngles() return self.ang end
	function entity:SetPos(pos, ...)
		self.pos = pos
		self.args = table.pack(...)
		return "moved"
	end
	function entity:IsWeapon() return self.weapon end
	function entity:WorldToLocal(pos)
		local offset = WorldToLocal(pos, 0, self.pos, self.ang)
		return offset
	end
	function entity:LocalToWorld(pos)
		local result = LocalToWorld(pos, 0, self.pos, self.ang)
		return result
	end
	function entity:WorldToLocalAngles(a) return a - self.ang end
	function entity:LocalToWorldAngles(a) return a + self.ang end
	function entity:OBBMins() return Vector(-100, -2, -1) end
	function entity:OBBMaxs() return Vector(100, 2, 1) end
	function player:GetAimVector() return Vector(1, 0) end
	function player:EyeAngles() return {Forward = function() return Vector(0, 1) end} end
	function player:GetShootPos() return self.pos + Vector(3, 0) end
	function player:EyePos() return self.pos + Vector(2, 0) end
	function player:GetEyeTrace() return "original cursor" end
	function player:GetEyeTraceNoCursor() return "original view" end

	local ship, ghost, prop = make(1000, 0, 90), make(200, 0), make(210, 0)
	local ply, weapon = make(209, 0, 0, player), make(211, 0, 45)
	weapon.weapon = true
	local outside = make(1100, 10)
	local nativeResults = {outside}
	local sphereCalls = 0
	ents = {
		GetAll = function() error("full entity scan") end,
		FindInSphere = function()
			sphereCalls = sphereCalls + 1
			return nativeResults
		end
	}
	local function raw(trace)
		assert(trace.filter(ghost) == false and trace.filter(ply) == false and trace.filter(outside))
		return {StartPos = trace.start, HitPos = trace.endpos}
	end
	util = {
		TraceLine = raw,
		GetPlayerTrace = function(p, dir)
			local start = p:EyePos()
			return {start = start, endpos = start + (dir or p:GetAimVector()) * 32768, filter = p}
		end,
		IsBoxIntersectingSphere = function(low, high, center, radius)
			local dx = math.max(low.x - center.x, center.x - high.x, 0)
			local dy = math.max(low.y - center.y, center.y - high.y, 0)
			return dx*dx + dy*dy <= radius*radius
		end
	}
	local gh = {SHIPS = {}, GHOSTS = {}, SHIPCONTENTS = {}, GHOSTHULLS = {}, TraceLine = raw}
	GravHull = gh
	function gh.HasHullCollision(e)
		return gh.SHIPCONTENTS[e] or gh.GHOSTHULLS[e] or e.InShip or e.MyShip
	end
	dofile("lua/gravityhull/sh_entityoverrides.lua")
	dofile("lua/gravityhull/sh_playeroverrides.lua")
	assert(ents.FindInSphere(Vector(1000, 10), 5) == nativeResults)
	assert(ply:GetEyeTrace() == "original cursor")
	assert(ply:GetEyeTraceNoCursor() == "original view")
	assert(prop:SetPos(Vector(210, 0), false) == "moved" and prop.args.n == 1 and prop.args[1] == false)
	assert(prop:SetPos(Vector(210, 0)) == "moved" and prop.args.n == 0)
	assert(util.GetPlayerTrace(ply).filter == ply)
	expect(prop:GetPos(), 210, 0)
	if SERVER then
		gh.SHIPS[ship] = {MainGhost = ghost, Contents = {[prop] = prop}}
		gh.GHOSTS[ghost] = ghost
		ghost.MyShip = ship
		prop.InShip, ply.InShip, weapon.InShip = ship, ship, ship
	else
		gh.GHOSTHULLS[ghost] = {S = ship, G = ship}
		gh.SHIPCONTENTS[prop] = {S = ship, G = ghost}
		gh.SHIPCONTENTS[weapon] = {S = ship, G = ghost}
		gh.SHIPCONTENTS[ply] = {S = ship, G = ghost}
	end
	expect(ghost:GetPos(), 1000, 0)
	assert(weapon:GetAngles() == 45)
	expect(prop:GetPos(), 1000, 10)
	assert(prop:GetAngles() == 90)
	expect(prop:LocalToWorld(Vector(10, 0)), 1000, 20)
	expect(prop:WorldToLocal(Vector(1000, 20)), 10, 0)
	assert(prop:SetPos(Vector(1000, 30), true) == "moved" and prop.args[1])
	expect(prop:GetRealPos(), 230, 0)
	expect(prop:GetPos(), 1000, 30)
	ship.ang = 180
	expect(prop:GetPos(), 970, 0)
	assert(prop:GetAngles() == 180)
	ship.ang = 90
	expect(ply:GetShootPos(), 1000, 12)
	expect(ply:GetAimVector(), 0, 1)
	local cursor, view = ply:GetEyeTrace(), ply:GetEyeTraceNoCursor()
	expect(cursor.StartPos, 1000, 11)
	expect(cursor.HitPos, 1000, 11 + 32768)
	expect(view.HitPos, 1000 - 32768, 11)
	expect(util.GetPlayerTrace(ply, Vector(1, 0)).endpos, 1000 + 32768, 11)
	nativeResults = {outside, ghost, prop}
	local result = ents.FindInSphere(Vector(1000, 134), 5)
	assert(#result == 2 and result[1] == outside and result[2] == prop)
	assert(#ents.FindInSphere(Vector(1000, 136), 5) == 1)
	assert(sphereCalls == 3)
	-- A wrapping context shares the same simulation tick as ordinary queries.
	MapRepeat = {CelledEnts = {[ship] = "test"}, CellToPos = function(v) return v + Vector(200, 0) end}
	ship.Cells = {"test"}
	expect(prop:GetPos(), 1200, 30)
	expect(gh.GetUnwrappedPos(prop), 1000, 30)
	MapRepeat.PosWrap = 1
	expect(prop:GetPos(), 1000, 30)
	MapRepeat = nil
	gh.SHIPCONTENTS[prop], prop.InShip = nil, nil
	expect(prop:GetPos(), 230, 0)
	assert(prop:GetAngles() == 0)
end
exercise(true)
exercise(false)
print("PASS  position and angle changes, trigger flag, cursor and view traces, sphere bounds, cell wrap on both realms")

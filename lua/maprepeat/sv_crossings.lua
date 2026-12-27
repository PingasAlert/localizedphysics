local MR, GH = MapRepeat, GravHull
local ENT, PHYS = FindMetaTable("Entity"), FindMetaTable("PhysObj")
local setPosition = ENT.SetRealPos

local function active(ent)
	return IsValid(ent) and not ent:IsMarkedForDeletion() and not ent:IsWorld()
		and not ent.SLIsGhost and not ent.MyShip and not (MR.RGen and MR.RGen[ent])
end

local function cellOf(ent)
	if active(ent) and ent.Cells and #ent.Cells == 1 then return ent.Cells[1] end
end

-- A vehicle normally inherits Entity:SetPos. Where a separate vehicle
-- method exists, use the hull-aware entity setter as the public entry point.
-- Crossings always use the captured native entity setter in physical space.
local vehicle = FindMetaTable("Vehicle")
if vehicle and type(rawget(vehicle, "SetPos")) == "function" and type(setPosition) == "function" then
	MR.Override(vehicle, "SetPos", ENT.SetPos)
end

local function physicalCell(phys)
	if MR.PosWrap > 0 then return end
	local ent = phys:GetEntity()
	if active(ent) and not ent.InShip then return cellOf(ent) end
end

-- Keep the engine's local anchors relative to the object's own cell, even
-- when the point being converted lies on the far side of a seam.
local getPos, setPos = PHYS.GetPos, PHYS.SetPos
local toLocal, toWorld = PHYS.WorldToLocal, PHYS.LocalToWorld
if getPos and setPos then
	MR.Override(PHYS, "RealGetPos", getPos)
	MR.Override(PHYS, "RealSetPos", setPos)
	MR.Override(PHYS, "GetPos", function(self)
		local cell = physicalCell(self)
		if cell then return MR.CellToPos(getPos(self), cell) end
		return getPos(self)
	end)
	MR.Override(PHYS, "SetPos", function(self, pos, ...)
		local ent = self:GetEntity()
		if MR.PosWrap > 0 or not active(ent) or ent.InShip then return setPos(self, pos, ...) end
		local cell, physical = MR.PosToCell(pos)
		if not cell then return end
		if cellOf(ent) ~= cell then MR.SetCell(ent, cell) end
		return setPos(self, physical, ...)
	end)
end
if toLocal and toWorld then
	MR.Override(PHYS, "RealWorldToLocal", toLocal)
	MR.Override(PHYS, "RealLocalToWorld", toWorld)
	MR.Override(PHYS, "WorldToLocal", function(self, pos)
		local cell = physicalCell(self)
		if cell then pos = pos - MR.CellToPos(vector_origin, cell) end
		return toLocal(self, pos)
	end)
	MR.Override(PHYS, "LocalToWorld", function(self, pos)
		local cell = physicalCell(self)
		if cell then return MR.CellToPos(toWorld(self, pos), cell) end
		return toWorld(self, pos)
	end)
end

local function parentOf(ent)
	if ent:IsPlayer() and ent:InVehicle() then return ent:GetVehicle() end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return ent:GetOwner() end
	local parent = ent:GetMoveParent()
	if IsValid(parent) then return parent end
	return ent:GetParent()
end

-- Walk each connected component once. Parent transforms, passenger seats
-- and hidden hull interiors own their coordinates, so these dependents only
-- need membership updates. Other constrained bodies must actually move.
local function collect(start, crossing)
	local members, linked, carried, seen = {}, {}, {}, {}
	local function add(ent, attached)
		if not active(ent) then return end
		if attached then carried[ent] = true end
		if seen[ent] then return end
		seen[ent] = true
		members[#members + 1] = ent
	end
	add(start)
	local index = 1
	while index <= #members do
		local ent = members[index]
		index = index + 1
		if crossing and not ent.InShip then
			local parent = parentOf(ent)
			if active(parent) then
				carried[ent] = true
				add(parent)
			end
			if not linked[ent] and ent:IsConstrained() then
				for prop in pairs(GH.ConstrainedEntities(ent)) do
					linked[prop] = true
					add(prop)
				end
			end
		end
		for _, child in ipairs(ent:GetChildren()) do add(child, true) end
		if ent:IsPlayer() then
			for _, weapon in ipairs(ent:GetWeapons()) do add(weapon, true) end
		elseif ent:IsVehicle() then
			add(ent:GetDriver(), true)
			-- Some passenger slots have neither a seat child nor a move parent.
			for _, ply in ipairs(player.GetAll()) do
				if ply:GetVehicle() == ent then add(ply, true) end
			end
		end
		local room = GH.SHIPS[ent]
		if room then
			for obj in pairs(room.Contents) do add(obj, true) end
		end
	end
	return members, carried
end

-- Spawn callbacks run after ownership and parenting have settled. A seat
-- created later also inherits the vehicle's cell when it spawns on its own.
function MR.AssignSpawn(ent, owner)
	if not active(ent) or ent:EntIndex() <= 0 or ent:IsEFlagSet(EFL_SERVER_ONLY)
		or (ent.Cells and #ent.Cells > 1) then return end
	local kind = ent:GetMoveType()
	if kind == MOVETYPE_PUSH or (kind == MOVETYPE_NONE and not ent:IsVehicle()
		and not ent:IsWeapon() and not IsValid(parentOf(ent))) then return end
	local cell = cellOf(parentOf(ent)) or cellOf(owner) or cellOf(ent)
	if not cell then
		if not (ent:IsVehicle() or ent:IsNPC() or ent:IsPlayer() or ent:IsWeapon()
			or kind == MOVETYPE_VPHYSICS) then return end
		cell = "0 0 0"
	end
	for _, obj in ipairs(collect(ent, false)) do
		if cellOf(obj) ~= cell then MR.SetCell(obj, cell) end
	end
end

MR.AddHook("PlayerEnteredVehicle", "MR_SeatCell", function(ply, vehicle)
	if cellOf(vehicle) then MR.AssignSpawn(ply, vehicle) end
end)

local function snapshot(ent, bones, offset)
	local state = {ent = ent, pos = ent:GetRealPos() + offset, velocity = ent:GetVelocity()}
	if ent:IsPlayer() then return state end
	state.angles = ent:GetRealAngles()
	local function save(phys)
		if not IsValid(phys) or bones[phys] then return end
		bones[phys] = {
			pos = getPos(phys) + offset, angle = phys:GetAngles(),
			velocity = phys:GetVelocity(), spin = phys:GetAngleVelocity(),
			sleeping = phys:IsAsleep(), collisions = phys:IsCollisionEnabled()
		}
	end
	for i = 0, ent:GetPhysicsObjectCount() - 1 do save(ent:GetPhysicsObjectNum(i)) end
	if ent:IsVehicle() and ent.GetWheelCount and ent.GetWheel then
		for i = 0, (ent:GetWheelCount() or 0) - 1 do save(ent:GetWheel(i)) end
	end
	return state
end

local function moveBody(state)
	local ent = state.ent
	if not active(ent) then return end
	setPosition(ent, state.pos, false)
	if ent:IsPlayer() then
		ent:SetAbsVelocity(state.velocity)
		GH.AntiTeleport(ent, state.pos)
	else
		if ent:GetRealAngles() ~= state.angles then ent:SetAngles(state.angles) end
		if ent:GetPhysicsObjectCount() == 0 then ent:SetAbsVelocity(state.velocity) end
	end
end

local function restoreBones(bones)
	for phys, state in pairs(bones) do
		if IsValid(phys) then
			-- SetPos already moved most single-body props. Teleport only the
			-- remaining bones and wheels to their saved absolute destinations.
			if getPos(phys):DistToSqr(state.pos) > 0.0001 then setPos(phys, state.pos, true) end
			if phys:GetAngles() ~= state.angle then phys:SetAngles(state.angle) end
			if phys:IsCollisionEnabled() ~= state.collisions then phys:EnableCollisions(state.collisions) end
			if phys:GetVelocity() ~= state.velocity then phys:SetVelocityInstantaneous(state.velocity) end
			if phys:GetAngleVelocity() ~= state.spin then phys:SetAngleVelocityInstantaneous(state.spin) end
			if state.sleeping and not phys:IsAsleep() then phys:Sleep() end
		end
	end
end

local axes = {x = 1, y = 2, z = 3}
local pending = setmetatable({}, {__mode = "k"})
local cooldown = setmetatable({}, {__mode = "k"})

local function priority(ent)
	if ent:IsVehicle() then return 1 end
	if GH.SHIPS[ent] then return 2 end
	return 3
end

local function cross(brush, touched)
	local dir = brush.Dir
	local members, carried = collect(touched, true)
	local leader, bodies = nil, {}
	for _, ent in ipairs(members) do
		if cooldown[ent] and (cooldown[ent][dir] or 0) > CurTime() then return end
		if not carried[ent] and not ent.InShip then
			local kind = ent:GetMoveType()
			if kind == MOVETYPE_NONE or kind == MOVETYPE_PUSH then return end
			bodies[#bodies + 1] = ent
			if not leader or priority(ent) < priority(leader)
				or (priority(ent) == priority(leader) and ent:EntIndex() < leader:EntIndex()) then leader = ent end
		end
	end
	-- All parts agree on a stable pivot. A trailer still inside the opposite
	-- brush after wrapping cannot pull the vehicle back through the same face.
	if not leader then return end
	local sign = brush.In > brush.Out and 1 or -1
	local coordinate = leader:GetRealPos()[dir]
	if (sign > 0 and coordinate < brush.In) or (sign < 0 and coordinate >= brush.In) then return end
	local cell = MR.CellToArray(cellOf(leader) or "0 0 0")
	if not cell then return end
	local axis = axes[dir]
	cell[axis] = cell[axis] + sign
	local target = MR.CellKey(cell[1], cell[2], cell[3])
	if not target then return end
	local offset = Vector()
	offset[dir] = brush.Out - brush.In
	local changes, bones = {}, {}
	for i, ent in ipairs(bodies) do changes[i] = snapshot(ent, bones, offset) end
	for _, ent in ipairs(members) do
		cooldown[ent] = cooldown[ent] or {}
		cooldown[ent][dir] = CurTime() + 0.1
	end
	for _, state in ipairs(changes) do moveBody(state) end
	restoreBones(bones)
	for _, ent in ipairs(members) do
		if active(ent) then MR.SetCell(ent, target) end
	end
	for _, state in ipairs(changes) do
		local ent = state.ent
		local transition = active(ent) and MR.Transition[ent:GetClass()]
		if transition then transition(ent, dir, brush.In, brush.Out) end
	end
end

local limits = {x = {"left", "right"}, y = {"top", "bottom"}, z = {"down", "up"}}
function MR.QueueCrossing(brush, ent)
	local dir = brush.Dir
	local bounds = limits[dir]
	if not bounds or type(setPosition) ~= "function" then return end
	local low, high = MR.Sync[bounds[1]], MR.Sync[bounds[2]]
	if not ((brush.In == low and brush.Out == high) or (brush.In == high and brush.Out == low)) then return end
	if cooldown[ent] and (cooldown[ent][dir] or 0) > CurTime() then return end
	local queue = pending[ent] or {}
	if queue[dir] then return end
	pending[ent], queue[dir] = queue, true
	timer.Simple(0, function()
		queue[dir] = nil
		if MapRepeat == MR and MR.Sync[bounds[1]] == low and MR.Sync[bounds[2]] == high
			and IsValid(brush) and active(ent) and not ent.InShip then cross(brush, ent) end
	end)
end

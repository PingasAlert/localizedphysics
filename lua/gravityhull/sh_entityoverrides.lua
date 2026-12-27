local GH = GravHull
local ENT = FindMetaTable("Entity")

------------------------------------------------------------------------------------------
-- Name: GetRealPos
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !ENT.GetRealPos then
    ENT.GetRealPos = ENT.GetPos
end

------------------------------------------------------------------------------------------
-- Name: GetRealAngles
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !ENT.GetRealAngles then
	ENT.GetRealAngles = ENT.GetAngles
end

------------------------------------------------------------------------------------------
-- Name: GetRealVelocity
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !ENT.GetRealVelocity then
	ENT.GetRealVelocity = ENT.GetVelocity
end

-- Read both frames on each query. A prop, its room or the player's hull
-- membership can change between two calls in the same simulation tick.
function GH.HullFrame(ent, occupantsOnly)
	local ship, ghost
	if SERVER then
		if not GH.SHIPS or not next(GH.SHIPS) then return end
		ship = ent.InShip or (not occupantsOnly and ent.MyShip)
		local data = ship and GH.SHIPS[ship]
		ghost = data and data.MainGhost
	else
		local data = GH.SHIPCONTENTS and GH.SHIPCONTENTS[ent]
		if data then ship, ghost = data.S, data.G end
	end
	if ship and ship ~= ent and IsValid(ship) and IsValid(ghost) then return ship, ghost end
end

-- Each client hull record links the hidden panel directly to its original.
local function originalPanel(ent)
	local data = CLIENT and GH.GHOSTHULLS and GH.GHOSTHULLS[ent]
	if data and IsValid(data.G) then return data.G end
end

local function cellOf(ent)
	if not MapRepeat or (MapRepeat.PosWrap or 0) > 0 then return end
	local cell = MapRepeat.CelledEnts[ent]
	if type(cell) == "string" then return cell end
end

local function visiblePos(ent, unwrapped)
	local panel = originalPanel(ent)
	if panel then return visiblePos(panel, unwrapped) end
	local ship, ghost = GH.HullFrame(ent)
	if ship then
		if ent:IsWeapon() then return ent:GetRealPos() end
		local offset = ghost:RealWorldToLocal(ent:GetRealPos())
		local pos = LocalToWorld(offset, angle_zero, visiblePos(ship, unwrapped), ship:GetAngles())
		return pos
	end
	local cell = not unwrapped and cellOf(ent)
	if cell then return MapRepeat.CellToPos(ent:GetRealPos(), cell) end
	return ent:GetRealPos()
end

function GH.GetUnwrappedPos(ent)
	return visiblePos(ent, true)
end

function ENT:GetPos()
	return visiblePos(self, false)
end

ENT.SetRealPos = ENT.SetRealPos or ENT.SetPos
function ENT:SetPos(pos, ...)
	local ship, ghost = GH.HullFrame(self)
	if ship and not self:IsWeapon() and not self.MyShip then
		local offset = WorldToLocal(pos, angle_zero, ship:GetPos(), ship:GetAngles())
		pos = ghost:RealLocalToWorld(offset)
	elseif MapRepeat and (MapRepeat.PosWrap or 0) <= 0 and not self.MyShip and not self.SLIsGhost then
		local cell
		cell, pos = MapRepeat.PosToCell(Vector(pos.x, pos.y, pos.z))
		if not cell then return end
		if SERVER and MapRepeat.CelledEnts[self] ~= cell then MapRepeat.SetCell(self, cell) end
	end
	-- Preserve the engine's touch_triggers argument, including explicit false.
	return self:SetRealPos(pos, ...)
end

function ENT:GetAngles()
	local panel = originalPanel(self)
	if panel then return panel:GetAngles() end
	local ship, ghost = GH.HullFrame(self)
	if not ship or self:IsWeapon() then return self:GetRealAngles() end
	local offset = ghost:RealWorldToLocalAngles(self:GetRealAngles())
	local _, angles = LocalToWorld(vector_origin, offset, vector_origin, ship:GetAngles())
	return angles
end

-- Use the engine's own conversions for ordinary entities. Only hull contents
-- and entities in a repeated cell need a different coordinate frame.
local function transformed(ent)
	return originalPanel(ent) or GH.HullFrame(ent)
end

ENT.RealWorldToLocal = ENT.RealWorldToLocal or ENT.WorldToLocal
function ENT:WorldToLocal(pos)
	if not transformed(self) and not cellOf(self) then return self:RealWorldToLocal(pos) end
	local out = WorldToLocal(pos, angle_zero, self:GetPos(), self:GetAngles())
	return out
end

ENT.RealWorldToLocalAngles = ENT.RealWorldToLocalAngles or ENT.WorldToLocalAngles
function ENT:WorldToLocalAngles(ang)
	if not transformed(self) then return self:RealWorldToLocalAngles(ang) end
	local _, out = WorldToLocal(vector_origin, ang, vector_origin, self:GetAngles())
	return out
end

ENT.RealLocalToWorld = ENT.RealLocalToWorld or ENT.LocalToWorld
function ENT:LocalToWorld(pos)
	if not transformed(self) and not cellOf(self) then return self:RealLocalToWorld(pos) end
	local out = LocalToWorld(pos, angle_zero, self:GetPos(), self:GetAngles())
	return out
end

ENT.RealLocalToWorldAngles = ENT.RealLocalToWorldAngles or ENT.LocalToWorldAngles
function ENT:LocalToWorldAngles(ang)
	if not transformed(self) then return self:RealLocalToWorldAngles(ang) end
	local _, out = LocalToWorld(vector_origin, ang, vector_origin, self:GetAngles())
	return out
end

-- Query the physical world once, then test just the occupants' virtual
-- bounding boxes. Checking the origin alone misses the ends of long props.
local function addOccupants(out, contents, center, radius)
	for ent in pairs(contents) do
		if IsValid(ent) and not ent.SLIsGhost and
			util.IsBoxIntersectingSphere(ent:OBBMins(), ent:OBBMaxs(), ent:WorldToLocal(center), radius) then
			out[#out + 1] = ent
		end
	end
end

ents.RealFindInSphere = ents.RealFindInSphere or ents.FindInSphere
function ents.FindInSphere(center, radius)
	local active = SERVER and GH.SHIPS and next(GH.SHIPS)
		or CLIENT and ((GH.SHIPCONTENTS and next(GH.SHIPCONTENTS)) or (GH.GHOSTHULLS and next(GH.GHOSTHULLS)))
	if not active and not MapRepeat then return ents.RealFindInSphere(center, radius) end

	local cell, origin = nil, center
	if MapRepeat then
		cell, origin = MapRepeat.PosToCell(center)
		if not cell then return {} end
		MapRepeat.GenCell(cell)
	end
	local out = {}
	for _, ent in ipairs(ents.RealFindInSphere(origin, radius)) do
		if not ent.SLIsGhost and not GH.HasHullCollision(ent) and (not cell or MapRepeat.InCell(ent, cell)) then
			out[#out + 1] = ent
		end
	end
	if SERVER then
		for _, data in pairs(GH.SHIPS) do addOccupants(out, data.Contents, center, radius) end
	else
		addOccupants(out, GH.SHIPCONTENTS, center, radius)
	end
	return out
end

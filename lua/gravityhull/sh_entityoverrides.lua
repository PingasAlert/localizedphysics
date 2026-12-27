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
-- Name: RealFireBullets
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !ENT.RealFireBullets then
	ENT.RealFireBullets = ENT.FireBullets
end

------------------------------------------------------------------------------------------
-- Name: GetRealVelocity
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !ENT.GetRealVelocity then
	ENT.GetRealVelocity = ENT.GetVelocity
end

------------------------------------------------------------------------------------------
-- Name: FireBullets
-- Desc: It's a hook now! Useless!
------------------------------------------------------------------------------------------
GH.EntityFireBullets = function(self,tbl)
	if !GH.BulletGhost then
		if SERVER then
			GH.BulletGhost = ents.Create("prop_physics")
		else
			GH.BulletGhost = ents.CreateClientProp()
		end
		GH.BulletGhost:SetColor(Color(0,0,0,1))
		GH.BulletGhost:SetNoDraw(true)
		GH.BulletGhost:Spawn()
		if SERVER then GH.BulletGhost:GetPhysicsObject():EnableCollisions(false) end
	end
	local data,s,g
	if SERVER then
		if self:IsWeapon() and IsValid(self:GetOwner()) and self:GetOwner().InShip then
			s = self:GetOwner().InShip
			data = GH.SHIPS[self:GetOwner().InShip]
		elseif self.InShip or self.MyShip then
			s = self.InShip
			data = GH.SHIPS[self.InShip or self.MyShip]
		end
		if data then g = data.MainGhost end
	else
		if self:IsWeapon() and IsValid(self:GetOwner()) and GH.SHIPCONTENTS[self:GetOwner()] then
			data = GH.SHIPCONTENTS[self:GetOwner()]
		elseif GH.SHIPCONTENTS[self] then
			data = GH.SHIPCONTENTS[self]
		end
		if data then
			s = data.S
			g = data.G
		end
	end
	if (IsValid(s) && IsValid(g)) then
		local ttbl = table.Copy(tbl)
		local rtran = false
		if tbl.Src:Distance(self:GetPos())/2 < ((self:IsWeapon() and self:GetOwner():BoundingRadius()) or self:BoundingRadius()) then
			s,g = g,s
			rtran = true
		end
		--src transform
		local pos,ang = WorldToLocal(ttbl.Src,Angle(0,0,0),g.RealPos or g:GetRealPos(),g.RealAng or g:GetRealAngles())
		pos,ang = LocalToWorld(pos,ang,s.RealPos or s:GetRealPos(),s.RealAng or s:GetRealAngles())
		ttbl.Src = pos
		--dir transform
		pos,ang = WorldToLocal(ttbl.Dir,Angle(0,0,0),vector_origin,g.RealAng or g:GetRealAngles())
		pos,ang = LocalToWorld(pos,ang,vector_origin,s.RealAng or s:GetRealAngles())
		ttbl.Dir = pos		
		if SERVER and !game.SinglePlayer() then tbl.Tracer, ttbl.Tracer = nil, nil end
		if rtran then
			tbl.Attacker = (tbl.Attacker or (IsValid(self:GetOwner()) and self:GetOwner()) or self)
			if SERVER then
				GH.BulletGhost:SetRealPos(tbl.Src)
			else
				GH.BulletGhost:SetPos(ttbl.Src)
			end
			GH.BulletGhost.Inflictor = (self:IsPlayer() and self:GetActiveWeapon()) or self
			GH.BulletGhost:RealFireBullets(tbl)
			self:RealFireBullets(ttbl)
		else
			ttbl.Attacker = (ttbl.Attacker or (IsValid(self:GetOwner()) and self:GetOwner()) or self)
			if SERVER then
				GH.BulletGhost:SetRealPos(ttbl.Src)
			else
				GH.BulletGhost:SetPos(ttbl.Src)
			end
			GH.BulletGhost.Inflictor = (self:IsPlayer() and self:GetActiveWeapon()) or self
			GH.BulletGhost:RealFireBullets(ttbl)
			self:RealFireBullets(tbl)
		end
	else
		self:RealFireBullets(tbl)
		if SERVER then
			local tr = util.RealTraceLine{start = tbl.Src, endpos = tbl.Src + tbl.Dir*16384, filter = self}
			if !IsValid(tr.Entity) then return end
			local ship = ((GH.PHYSGHOSTS[tr.Entity] and GH.PHYSGHOSTS[tr.Entity].InShip) or (tr.Entity.Ghost and tr.Entity.Ghost.MyShip))
			if GH.SHIPS[ship] then
				local ttbl = table.Copy(tbl)
				local ghost = GH.SHIPS[ship].MainGhost
				--src transform
				local pos,ang = WorldToLocal(ttbl.Src,Angle(0,0,0),ship:GetPos(),ship:GetAngles())
				pos,ang = LocalToWorld(pos,ang,ghost:GetRealPos(),ghost:GetRealAngles())
				ttbl.Src = pos
				--dir transform
				pos,ang = WorldToLocal(ttbl.Dir,Angle(0,0,0),vector_origin,ship:GetAngles())
				pos,ang = LocalToWorld(pos,ang,vector_origin,ghost:GetRealAngles())
				ttbl.Dir = pos
				if !game.SinglePlayer() then ttbl.Tracer = nil end
				ttbl.Attacker = (ttbl.Attacker or (IsValid(self:GetOwner()) and self:GetOwner()) or self)
				GH.BulletGhost:SetRealPos(ttbl.Src)
				GH.BulletGhost.Inflictor = (self:IsPlayer() and self:GetActiveWeapon()) or self
				GH.BulletGhost:RealFireBullets(ttbl)
			end
		end
	end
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

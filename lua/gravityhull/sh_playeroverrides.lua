local GH = GravHull
local PLY = FindMetaTable("Player")

------------------------------------------------------------------------------------------
-- Name: RealPlayerTrace
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !util.RealPlayerTrace then
	util.RealPlayerTrace = util.GetPlayerTrace
end

------------------------------------------------------------------------------------------
-- Name: RealTraceLine
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !util.RealTraceLine then
	util.RealTraceLine = GH.TraceLine
end

------------------------------------------------------------------------------------------
-- Name: RealEyeTrace
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !PLY.RealEyeTrace then
	PLY.RealEyeTrace = PLY.GetEyeTrace
end

------------------------------------------------------------------------------------------
-- Name: RealEyeTraceNoCursor
-- Desc: Save the original function elsewhere.
------------------------------------------------------------------------------------------
if !PLY.RealEyeTraceNoCursor then
	PLY.RealEyeTraceNoCursor = PLY.GetEyeTraceNoCursor
end

--aim stuff
if !PLY.RealShootPos then
	PLY.RealShootPos = PLY.GetShootPos
end
if !PLY.RealAimVector then
	PLY.RealAimVector = PLY.GetAimVector
end

------------------------------------------------------------------------------------------
-- Name: util.TraceLine
-- Desc: Translate a physical hit on a hull occupant back to ship space.
------------------------------------------------------------------------------------------

function GH.ResolveTrace(tr, cell)
	if not tr or not tr.HitPos then return tr end
	local ship, ghost
	if IsValid(tr.Entity) then ship, ghost = GH.HullFrame(tr.Entity, true) end
	if ship then
		-- The ghost's public GetPos is already virtual. Start in physical
		-- coordinates and let the ship supply the destination cell once.
		local pos = WorldToLocal(tr.HitPos, angle_zero, ghost:GetRealPos(), ghost:GetRealAngles())
		tr.HitPos = LocalToWorld(pos, angle_zero, ship:GetPos(), ship:GetAngles())
	elseif cell then
		tr.HitPos = MapRepeat.CellToPos(tr.HitPos, cell)
	end
	return tr
end

function util.TraceLine(tab)
	if MapRepeat and MapRepeat.TraceLine then return MapRepeat.TraceLine(tab) end
	local active = SERVER and GH.SHIPS or GH.SHIPCONTENTS
	if not (active and next(active)) then return GH.TraceLine(tab) end
	return GH.ResolveTrace(GH.TraceLine(tab))
end

local function direction(aim, ship, ghost)
	local offset = WorldToLocal(aim, angle_zero, vector_origin, ghost:GetRealAngles())
	local result = LocalToWorld(offset, angle_zero, vector_origin, ship:GetAngles())
	return result
end

function PLY:GetAimVector()
	local ship, ghost = GH.HullFrame(self)
	if not ship then return self:RealAimVector() end
	return direction(self:RealAimVector(), ship, ghost)
end

function PLY:GetShootPos()
	local ship, ghost = GH.HullFrame(self)
	if ship then return ship:LocalToWorld(ghost:RealWorldToLocal(self:RealShootPos())) end
	if MapRepeat and (MapRepeat.PosWrap or 0) <= 0 then
		if SERVER and self.Cells and #self.Cells == 1 then
			return MapRepeat.CellToPos(self:RealShootPos(), self.Cells[1])
		elseif CLIENT and type(MapRepeat.CelledEnts[self]) == "string" then
			return MapRepeat.CellToPos(self:RealShootPos(), MapRepeat.CelledEnts[self])
		end
	end
	return self:RealShootPos()
end

-- The stock helper supplies the trace length, filter and optional direction.
-- GetAimVector already returns a visible direction. Only move the eye origin.
function util.GetPlayerTrace(ply, ...)
	local trace = util.RealPlayerTrace(ply, ...)
	local ship, ghost = GH.HullFrame(ply)
	if ship then
		local delta = trace.endpos - trace.start
		local eye = MapRepeat and SERVER and ply:RealEyePos() or trace.start
		trace.start = ship:LocalToWorld(ghost:RealWorldToLocal(eye))
		trace.endpos = trace.start + delta
	elseif CLIENT and MapRepeat and type(MapRepeat.CelledEnts[ply]) == "string" then
		local delta = trace.endpos - trace.start
		trace.start = MapRepeat.CellToPos(trace.start, MapRepeat.CelledEnts[ply])
		trace.endpos = trace.start + delta
	end
	return trace
end

-- Leave the two independent engine caches in charge outside a hull. Inside,
-- a moving room can change orientation during a frame. Filter only candidates
-- touched by this ray, without enumerating all entities or hidden panels.
local function eyeTrace(ply, dir)
	local trace = util.GetPlayerTrace(ply, dir)
	local copies = SERVER and GH.GHOSTS or GH.GHOSTHULLS
	trace.filter = function(ent) return ent ~= ply and not copies[ent] end
	return util.TraceLine(trace)
end

function PLY:GetEyeTrace()
	if not GH.HullFrame(self) then return self:RealEyeTrace() end
	return eyeTrace(self)
end

function PLY:GetEyeTraceNoCursor()
	local ship, ghost = GH.HullFrame(self)
	if not ship then return self:RealEyeTraceNoCursor() end
	return eyeTrace(self, direction(self:EyeAngles():Forward(), ship, ghost))
end

local GH = GravHull

local function room(ent)
	local root = IsValid(ent) and ent.InShip
	local data = root and GH.SHIPS[root]
	if data and not data.Closing and IsValid(root) and IsValid(data.MainGhost) then
		return root, data.MainGhost
	end
end

local function visible(root, ghost, point)
	return root:LocalToWorld(ghost:RealWorldToLocal(point))
end

-- Sandbox stores tool anchors relative to a physics bone. Its coordinates
-- belong to the hidden room, while the trace and distance between clicks
-- are in the visible world. Convert only at the boundary between the two.
local function prepareAnchors(tool)
	if not tool or tool.GHAnchors or not tool.SetObject or not tool.GetPos or not tool.GetNormal then return end
	local setObject, getPos, getNormal = tool.SetObject, tool.GetPos, tool.GetNormal
	tool.GHAnchors = true

	function tool:SetObject(i, ent, pos, phys, bone, normal, ...)
		local root, ghost = room(ent)
		if root and IsValid(phys) then
			local hit = ghost:RealLocalToWorld(root:WorldToLocal(pos))
			normal = ghost:RealLocalToWorld(root:WorldToLocal(pos + normal)) - hit
			pos = hit
		end
		return setObject(self, i, ent, pos, phys, bone, normal, ...)
	end

	function tool:GetPos(i, ...)
		local obj = self.Objects and self.Objects[i]
		local root, ghost = room(obj and obj.Ent)
		if not root or not IsValid(obj.Phys) then return getPos(self, i, ...) end
		return visible(root, ghost, getPos(self, i, ...))
	end

	function tool:GetNormal(i, ...)
		local obj = self.Objects and self.Objects[i]
		local root, ghost = room(obj and obj.Ent)
		if not root or not IsValid(obj.Phys) then return getNormal(self, i, ...) end
		return visible(root, ghost, obj.Phys:LocalToWorld(obj.Normal)) - self:GetPos(i)
	end
end

-- Resolve the trace *before* Sandbox calls CanTool. The SWEP retains its
-- normal mode, button, tool permission checks, click dispatch and effects.
-- This also covers the hull trace fallback in DoToolTrace.
local function install(weapon, class)
	if class ~= "gmod_tool" or not weapon or not weapon.DoToolTrace then return end
	if weapon.DoToolTrace == weapon.GHToolTrace then return end

	local trace = weapon.DoToolTrace
	function weapon:DoToolTrace(...)
		local hit = trace(self, ...)
		local ent = hit and hit.Entity
		if not IsValid(ent) or not (ent.SLIsGhost or ent.InShip or ent.MyShip) then return hit end
		local target = GH.ToolTarget(ent)
		if not IsValid(target) or target:IsMarkedForDeletion() then return end

		-- A hidden copy seen from elsewhere on the map is not an alternate
		-- way to interact with the real build.
		local root = ent.InShip or ent.MyShip
		if root then
			local owner = self:GetOwner()
			local data = GH.SHIPS[root]
			if not IsValid(owner) or owner.InShip ~= root or not data or data.Closing
				or not IsValid(root) or not IsValid(data.MainGhost) then return end
			local ghost = data.MainGhost
			-- Repeat-map traces already project occupant hits for both shapes.
			-- A panel is a copy, so first undo its cell offset if present.
			if ent.MyShip then
				local point = hit.HitPos
				if MapRepeat then
					local _, physical = MapRepeat.PosToCell(point)
					point = physical
				end
				hit.HitPos = visible(root, ghost, point)
			elseif hit.HullTrace and not MapRepeat then
				hit.HitPos = visible(root, ghost, hit.HitPos)
			end
			hit.HitNormal = visible(root, ghost, ghost:GetRealPos() + hit.HitNormal) - root:GetPos()
		end
		if target.InShip then
			if not room(target) then return end
			prepareAnchors(self:GetToolObject())
		end
		hit.Entity = target
		return hit
	end
	weapon.GHToolTrace = weapon.DoToolTrace
end

hook.Add("PreRegisterSWEP", "GHToolTrace", install)
install(weapons.GetStored("gmod_tool"), "gmod_tool")

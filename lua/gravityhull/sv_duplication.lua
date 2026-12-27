local GH = GravHull
local modifier = "GravityHullDesignator"
local up = Vector(0, 0, 1)

-- Only the real root carries settings. The floor is a direction in its
-- local frame, so rotating a pasted build also rotates its chosen floor.
function GH.SaveHullModifier(root, data)
	local floor = WorldToLocal(up, angle_zero, vector_origin, data.GhostAngle)
	duplicator.StoreEntityModifier(root, modifier, {
		Version = 1, FloorDist = data.FloorDist, Gravity = data.Gravity,
		Contraption = data.Contraption, X = floor.x, Y = floor.y, Z = floor.z
	})
end

function GH.ClearHullModifier(root)
	if IsValid(root) then duplicator.ClearEntityModifier(root, modifier) end
end

local function between(value, low, high)
	return type(value) == "number" and value >= low and value <= high
end

local function readSettings(data)
	if type(data) ~= "table" or data.Version ~= 1
		or not between(data.FloorDist, 0, 300) or not between(data.Gravity, 0, 500)
		or type(data.Contraption) ~= "boolean" then return end
	for _, axis in ipairs({"X", "Y", "Z"}) do
		if not between(data[axis], -1.001, 1.001) then return end
	end
	local floor = Vector(data.X, data.Y, data.Z)
	if not between(floor:Length(), 0.999, 1.001) then return end
	return {FloorDist = data.FloorDist, Gravity = data.Gravity,
		Contraption = data.Contraption, Floor = floor}
end

local pending = {}
local queues = setmetatable({}, {__mode = "k"})

local function schedule(ply, root, settings)
	-- The stock duplicator applies modifiers before creating constraints.
	-- The paste owns undo. Removing its real root runs normal hull teardown.
	timer.Simple(0, function()
		if pending[root] ~= settings then return end
		pending[root] = nil
		if not IsValid(root) or root:IsMarkedForDeletion() or GH.SHIPS[root] or GH.HULLS[root]
			or not IsValid(ply) or not ply:IsPlayer() then return end

		local normal = LocalToWorld(settings.Floor, angle_zero, vector_origin, root:GetRealAngles())
		local tool = ply.GetTool and ply:GetTool("localphysics")
		local trace = {Entity = root, Hit = true, HitPos = root:GetPos(), HitNormal = normal, PhysicsBone = 0}
		if not tool or not tool:Allowed() or not gamemode.Call("CanTool", ply, trace, "localphysics", tool, 1) then
			ply:ChatPrint("Gravity Hull Designator is not allowed on this paste.")
			return
		end

		local hull, reason = GH.RegisterHull(root, settings.FloorDist, settings.Gravity)
		if hull then
			local ok
			ok, reason = GH.UpdateHull(root, settings.Contraption, normal)
			if ok then return end
		end
		ply:ChatPrint("Could not restore gravity hull: " .. reason)
	end)
end

-- Advanced Duplicator 2 may spend many ticks adding constraints. Match the
-- actual paste's entity table, so unrelated stock pastes never wait for it.
hook.Add("AdvDupe_InitPastingQueue", "GHQueuePaste", function(ply, job)
	if job and job.CreatedEntities then queues[job.CreatedEntities] = ply end
end)
hook.Add("AdvDupe_FinishPasting", "GHFinishPaste", function(batch, index)
	local job = batch and batch[index]
	local created = job and job.CreatedEntities
	local ply = queues[created]
	if not ply then return end
	queues[created] = nil
	for _, root in pairs(created) do
		if pending[root] then schedule(ply, root, pending[root]) end
	end
end)

duplicator.RegisterEntityModifier(modifier, function(ply, root, data)
	if not IsValid(root) or GH.SHIPS[root] or pending[root] then return end
	-- Discard the copied payload. Only a successful build writes it back.
	GH.ClearHullModifier(root)
	if not IsValid(ply) or not ply:IsPlayer() or root:IsWorld() or root:IsPlayer()
		or root.MyShip or root.SLIsGhost or root.DoNotDuplicate then return end
	local settings = readSettings(data)
	if not settings then return end
	pending[root] = settings
	for created, owner in pairs(queues) do
		if owner == ply then
			for _, ent in pairs(created) do if ent == root then return end end
		end
	end
	schedule(ply, root, settings)
end)

hook.Add("EntityRemoved", "GHCancelPaste", function(ent) pending[ent] = nil end)
hook.Add("PreCleanupMap", "GHClearPastes", function()
	pending = {}
end)

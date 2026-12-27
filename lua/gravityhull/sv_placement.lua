local GH = GravHull
local up = Vector(0, 0, 1)
local padding = Vector(2, 2, 2)
local mapLimit = 16384

-- Keep the two-call RegisterHull / UpdateHull API synchronous. Multiple tools
-- firing in the same tick share a budget, including unsuccessful point tests.
local lastTick, attempts
local function takeAttempt()
	local tick = engine.TickCount()
	if tick ~= lastTick then lastTick, attempts = tick, 0 end
	if attempts >= 256 then return false end
	attempts = attempts + 1
	return true
end

local function clearSpot(pos, half, radius, ignore)
	if math.abs(pos.x) + half.x >= mapLimit or math.abs(pos.y) + half.y >= mapLimit
		or math.abs(pos.z) + half.z >= mapLimit or not util.IsInWorld(pos) then return false end
	local contents = util.PointContents(pos)
	if contents ~= CONTENTS_EMPTY and contents ~= CONTENTS_TESTFOGVOLUME then return false end
	if hook.Call("AllowGhostSpot", nil, pos, radius) == false then return false end
	local trace = GH.TraceHull({
		start = pos, endpos = pos, mins = -half, maxs = half,
		mask = bit.bor(MASK_SOLID, CONTENTS_WATER), filter = ignore
	})
	return trace and not trace.Hit and not trace.StartSolid and not trace.AllSolid
end

function GH.FindNowhere(radius, half, anchor)
	half = half or Vector(radius, radius, radius)
	if math.max(half.x, half.y, half.z) >= mapLimit then
		return nil, "This hull is too large to fit inside the map."
	end
	for i = 1, 128 do
		if not takeAttempt() then return nil, "Hull placement is busy. Try again shortly." end
		local pos
		if i == 1 then
			pos = Vector()
		elseif anchor and i % 4 == 2 then
			-- Small maps may occupy only a tiny fraction of the coordinate
			-- range. Spend a quarter of the budget above the known build.
			pos = anchor + Vector(math.random(-2048, 2048), math.random(-2048, 2048),
				half.z + math.random(512, 3072))
		else
			pos = Vector(math.random(-mapLimit, mapLimit), math.random(-mapLimit, mapLimit),
				math.random(-mapLimit, mapLimit))
		end
		if clearSpot(pos, half, radius) then return pos end
	end
	return nil, "Could not find empty space for the hull. Try again or use a smaller build."
end

local function usable(ent)
	return IsValid(ent) and not ent:IsMarkedForDeletion()
end

local function canCopy(ent)
	return usable(ent) and not ent.SLIsGhost and not ent.MyShip
		and ent:GetMoveType() == MOVETYPE_VPHYSICS and ent:GetModel()
		and ent:GetPhysicsObjectCount() == 1 and IsValid(ent:GetPhysicsObject())
		and hook.Call("ValidHull", nil, ent) ~= false
end

function GH.RegisterHull(root, floorDist, gravity)
	if not usable(root) or GH.HULLS[root] or GH.SHIPS[root] then
		return nil, "Select a prop that is not already part of a hull."
	end
	local data = {
		Hull = {}, Ghosts = {}, Contents = {}, Parts = {}, Welds = {},
		FloorDist = math.Clamp(tonumber(floorDist) or 0, 0, 300),
		Gravity = math.Clamp(tonumber(gravity) or 100, 0, 500),
		Contraption = true, RefreshNearby = true, FailedUpdates = 0
	}
	root.SLLastFind = {}
	GH.SHIPS[root] = data
	return data
end

-- Stop at other hulls. A moving part may itself have welded attachments, so
-- traverse once for all linked parts and once for the rigid component only.
local function connected(root, data, rigid, links)
	local result, stack = {[root] = root}, {root}
	while #stack > 0 do
		local prop = table.remove(stack)
		for _, link in pairs(prop.Constraints or {}) do
			if usable(link) then
				local kind = link:GetClass()
				local other = link.Ent1 == prop and link.Ent2 or (link.Ent2 == prop and link.Ent1)
				if usable(other) and kind ~= "phys_keepupright"
					and kind ~= "logic_collision_pair" and (not rigid or kind == "phys_constraint") then
					if links then links[link] = kind end
					if not result[other] then
						if data and GH.HULLS[other] and not data.Hull[other] then
							if not rigid then result[other] = other end
						else
							result[other] = other
							stack[#stack + 1] = other
						end
					end
				end
			end
		end
	end
	return result
end

-- Entity transfers and Map Repeater need the complete constraint graph,
-- including members of other hulls.
function GH.ConstrainedEntities(root, links)
	if not usable(root) then return {} end
	return connected(root, nil, nil, links)
end

local function sameEntries(before, after)
	for key, value in pairs(before) do
		if after[key] ~= value then return false end
	end
	for key in pairs(after) do
		if not before[key] then return false end
	end
	return true
end

-- Changes can preserve both the prop count and the set of members. For
-- example, a wall can be re-welded in place or changed into a hinged door.
function GH.HullChanged(root, data)
	local links = {}
	local props = GH.ConstrainedEntities(root, links)
	return not sameEntries(data.Welds, props) or not sameEntries(data.Links, links)
end

-- Measure the actual oriented copies relative to the clicked prop's origin.
-- The searched point is the center of this box, which can be far from the root.
local function layout(root, welds, parts, angle)
	local plan, low, high = {}, Vector(), Vector()
	local function measure(prop)
		local offset = root:RealWorldToLocal(prop:GetRealPos())
		local angles = root:RealWorldToLocalAngles(prop:GetRealAngles())
		offset, angles = LocalToWorld(offset, angles, vector_origin, angle)
		if welds[prop] then plan[prop] = {offset = offset, angles = angles} end
		local mins, maxs = prop:GetCollisionBounds()
		for _, x in ipairs({mins.x, maxs.x}) do
			for _, y in ipairs({mins.y, maxs.y}) do
				for _, z in ipairs({mins.z, maxs.z}) do
					local corner = Vector(x, y, z)
					corner:Rotate(angles)
					corner = corner + offset
					low.x, high.x = math.min(low.x, corner.x), math.max(high.x, corner.x)
					low.y, high.y = math.min(low.y, corner.y), math.max(high.y, corner.y)
					low.z, high.z = math.min(low.z, corner.z), math.max(high.z, corner.z)
				end
			end
		end
	end
	for prop in pairs(welds) do measure(prop) end
	for prop in pairs(parts) do
		if usable(prop) and IsValid(prop:GetPhysicsObject()) then measure(prop) end
	end
	return plan, (low + high) * 0.5, (high - low) * 0.5 + padding
end

local function findOrigin(root, data, center, half)
	local radius = half:Length()
	if not data.NPos then
		local spot, reason = GH.FindNowhere(radius, half, root:GetRealPos())
		if not spot then return nil, reason end
		return spot - center
	end

	-- Never relocate the room out from underneath its occupants on a rebuild.
	local ignore = {}
	for copy in pairs(data.Ghosts) do ignore[#ignore + 1] = copy end
	for ent in pairs(data.Contents) do ignore[#ignore + 1] = ent end
	for _, proxy in pairs(GH.PHYSGHOSTS) do
		if IsValid(proxy) and proxy.SLHull == data.MainGhost then ignore[#ignore + 1] = proxy end
	end
	if clearSpot(data.NPos + center, half, radius, ignore) then return data.NPos end
	return nil, "The resized hull no longer fits in its original space."
end

function GH.RemoveHullGhost(root, data, copy, original)
	if not copy or not data.Ghosts[copy] then return end
	original = original or data.Ghosts[copy]
	data.Ghosts[copy], GH.GHOSTS[copy] = nil, nil
	data.Hull[original], GH.HULLS[original] = nil, nil
	if IsValid(original) and original.Ghost == copy then original.Ghost = nil end
	if data.MainGhost == copy then data.MainGhost = nil end
	GH.ShipObject(copy, false, true)
	GH.SetHullCollision(copy, nil)
	if IsValid(copy) then
		copy.MyShip = nil
		if not copy:IsMarkedForDeletion() then copy:Remove() end
	end
end

local function createCopy(prop, copy, pos, angles)
	copy.DoNotDuplicate = true
	copy:SetModel(prop:GetModel())
	copy:SetRealPos(pos)
	copy:SetAngles(angles)
	copy:Spawn()
	if not usable(copy) or not usable(prop) then return false end
	local phys = copy:GetPhysicsObject()
	if not IsValid(phys) then return false end
	phys:EnableMotion(false)
	phys:SetMass(50000)
	copy:DrawShadow(false)
	copy:SetCollisionGroup(prop:GetCollisionGroup())
	if prop.IsNotSolid then copy:SetNotSolid(true) end
	for _, key in pairs(GH.copyValues) do copy[key] = prop[key] end
	return true
end

local function build(root, data, contraption, normal, pending)
	if not canCopy(root) then return false, "Select a prop with a valid physics object." end
	if contraption ~= nil then data.Contraption = contraption == 1 or contraption == true end
	local welds = data.Contraption and connected(root, data, true) or {[root] = root}
	local parts = data.Contraption and connected(root, data, false) or {}
	for prop in pairs(welds) do
		parts[prop] = nil
		if prop ~= root and not canCopy(prop) then welds[prop] = nil end
	end
	local angle = data.GhostAngle or root:AlignAngles((normal or up):Angle(), up:Angle())
	local plan, center, half = layout(root, welds, parts, angle)
	local origin, reason = findOrigin(root, data, center, half)
	if not origin then return false, reason end

	-- No reciprocal deletion or client notifications during staging. Keep each
	-- entity reachable even if a spawn hook throws halfway through setup.
	for prop, transform in pairs(plan) do
		if not data.Hull[prop] or not usable(prop.Ghost) then
			local copy = ents.Create("prop_physics")
			if not usable(copy) then return false, "Could not allocate a hull copy." end
			pending[copy] = prop
			if not createCopy(prop, copy, origin + transform.offset, transform.angles) then
				return false, "A hull copy could not be initialized with physics."
			end
		end
	end
	if GH.SHIPS[root] ~= data or not usable(root) then return false, "The build was removed." end
	for copy, prop in pairs(pending) do
		if not usable(copy) or not usable(prop) then return false, "The build changed during placement." end
	end

	for copy, prop in pairs(data.Ghosts) do
		if not welds[prop] or not usable(copy) then GH.RemoveHullGhost(root, data, copy, prop) end
	end
	for prop in pairs(data.Parts) do
		local proxy = GH.PHYSGHOSTS[prop]
		if not parts[prop] and IsValid(proxy) and proxy.GHProxyRoot == root then
			GH.ReleasePhysGhost(prop, proxy)
		end
	end
	data.Links = {}
	data.Hull, data.Parts, data.Welds = welds, parts, GH.ConstrainedEntities(root, data.Links)
	data.NPos, data.GhostAngle, data.Volume = origin, angle, {}
	data.Center = WorldToLocal(center, angle_zero, vector_origin, angle)
	data.Radius = half:Length()
	root.SLLastFind = {}
	data.RefreshNearby, data.NeedsRebuild = true, nil
	-- Reusing a copy preserves its network identity. A re-weld may have
	-- moved the original relative to the floor since the previous layout.
	for copy, prop in pairs(data.Ghosts) do
		if prop ~= root then
			copy:SetRealPos(origin + plan[prop].offset)
			copy:SetAngles(plan[prop].angles)
		end
	end
	for copy, prop in pairs(pending) do
		GH.GHOSTS[copy], GH.HULLS[prop], data.Ghosts[copy] = copy, prop, prop
		prop.Ghost, copy.MyShip = copy, root
		GH.SetHullCollision(copy, root, true)
	end
	data.MainGhost = root.Ghost
	for prop in pairs(parts) do
		local proxy, failure = GH.PhysGhost(root, prop)
		if failure then return false, failure end
		if IsValid(proxy) then proxy.Permanent = true end
	end
	for copy, prop in pairs(pending) do GH.ClientGhost(root, copy, prop) end
	GH.SaveHullModifier(root, data)
	return true
end

function GH.UpdateHull(root, contraption, normal)
	local data = GH.SHIPS[root]
	if not data then return false, "The hull is no longer registered." end
	local pending = {}
	local ok, success, reason = pcall(build, root, data, contraption, normal, pending)
	if ok and success then return true end
	if not ok then
		ErrorNoHalt("Gravity Hull Designator placement failed: " .. tostring(success) .. "\n")
		reason = "Hull creation failed. Check the server console."
	end
	if GH.SHIPS[root] == data then GH.UnHull(root) end
	for copy in pairs(pending) do
		if usable(copy) then copy:Remove() end
	end
	return false, reason
end

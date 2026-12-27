local GH = GravHull

-- A short freeze is used to cross a boundary with the physgun. Only undo
-- freezes that we started, including if the ship is removed mid-transition.
local freezes = {}
local function thaw(ply)
	local name = freezes[ply]
	if not name then return end
	freezes[ply] = nil
	timer.Remove(name)
	if IsValid(ply) then ply:Freeze(false) end
end

function GH.PulseFreeze(ply)
	if not IsValid(ply) or ply:IsFrozen() then return end
	local name = "GH.Thaw." .. ply:EntIndex()
	freezes[ply] = name
	ply:Freeze(true)
	timer.Create(name, 0.02, 1, function() thaw(ply) end)
end

function GH.ReleasePhysGhost(prop, proxy)
	if not proxy then return end
	if GH.PHYSGHOSTS[prop] == proxy then GH.PHYSGHOSTS[prop] = nil end
	if IsValid(prop) and prop.SLMyGhost == proxy then
		prop.SLMyGhost, prop.SLHull = nil, nil
	end
	if not IsValid(proxy) or not proxy.SLIsGhost then return end
	if IsValid(proxy.HeldBy) and proxy.HeldBy.Holding == proxy then
		proxy.HeldBy.Holding = nil
		thaw(proxy.HeldBy)
	end
	if proxy.InShip then GH.ShipObject(proxy, false, false) end
	proxy.SLMyGhost, proxy.SLHull, proxy.GHProxyRoot = nil, nil, nil
	proxy.InShip, proxy.HeldBy = nil, nil
	GH.SetHullCollision(proxy, nil)
	if not proxy:IsMarkedForDeletion() then proxy:Remove() end
end

-- Recover the pre-entry position if the coordinate frames have already
-- disappeared. Normally ShipSpit uses the current transform and velocity.
local function rescue(root, data, obj)
	if not IsValid(obj) or obj.InShip ~= root then return end
	local pos, ang = obj.GHEntryPos, obj.GHEntryAngles
	if data.LastOrigin and data.LastGhostOrigin then
		local localPos, localAng = WorldToLocal(obj:GetRealPos(), obj:IsPlayer() and obj:EyeAngles() or obj:GetRealAngles(),
			data.LastGhostOrigin, data.LastGhostAngles)
		pos, ang = LocalToWorld(localPos, localAng, data.LastOrigin, data.LastAngles)
	end
	obj.InShip = nil
	obj.FakePosTime, obj.FakeAngTime = nil, nil
	GH.SetHullCollision(obj, nil)
	if obj:IsPlayer() and obj.OldGravity ~= nil then
		obj:SetGravity(obj.OldGravity)
		obj.OldGravity = nil
	end
	if pos then obj:SetRealPos(pos) end
	if ang then
		if obj:IsPlayer() then obj:SetEyeAngles(ang) else obj:SetAngles(ang) end
	end
	obj.GHEntryPos, obj.GHEntryAngles = nil, nil
	GH.ShipObject(obj, false, false)
end

function GH.UnHull(root)
	local data = GH.SHIPS[root]
	if not data or data.Closing then return end
	data.Closing = true
	for obj in pairs(data.Contents) do
		if IsValid(obj) and obj.InShip == root then
			thaw(obj)
			obj.AntiTeleportPos = nil
			if IsValid(root) and IsValid(data.MainGhost) then
				-- A broken third-party transition must not strand other occupants.
				local ok, err = pcall(GH.ShipSpit, root, obj, nil, true, true)
				if not ok then ErrorNoHalt("GHD exit: " .. tostring(err) .. "\n") end
			end
			rescue(root, data, obj)
		end
		data.Contents[obj] = nil
	end
	for prop, proxy in pairs(GH.PHYSGHOSTS) do
		if not IsValid(proxy) or proxy.GHProxyRoot == root then
			GH.ReleasePhysGhost(prop, proxy)
		end
	end
	for copy, original in pairs(data.Ghosts) do
		GH.RemoveHullGhost(root, data, copy, original)
	end
	if IsValid(root) then root.SLLastFind = nil end
	GH.SHIPS[root] = nil
end

local function forgetOccupant(obj)
	local root = obj.InShip
	local data = GH.SHIPS[root]
	if data and data.Contents[obj] then
		data.Contents[obj] = nil
		obj.InShip = nil
		obj.GHEntryPos, obj.GHEntryAngles = nil, nil
		obj.OldGravity, obj.AntiTeleportPos = nil, nil
		GH.SetHullCollision(obj, nil)
		GH.ShipObject(obj, false, false)
	end
	thaw(obj)
end

-- A silent death or instant respawn can skip the deferred death exit.
-- The spawn point is already in world space, so do not transform it again.
hook.Add("PlayerSpawn", "GHResetSpawn", function(ply)
	if ply.InShip and GH.SHIPS[ply.InShip] then
		if ply.OldGravity ~= nil then ply:SetGravity(ply.OldGravity) end
		ply.FakePosTime, ply.FakeAngTime = nil, nil
		forgetOccupant(ply)
	end
	ply.AntiTeleportPos = nil
end)

hook.Add("PlayerDisconnected", "GHDiscardPlayer", function(ply)
	forgetOccupant(ply)
	if IsValid(ply.Holding) then ply.Holding.HeldBy = nil end
	ply.Holding, ply.AntiTeleportPos = nil, nil
end)

hook.Add("EntityRemoved", "SLDestroyShip", function(ent)
	if GH.SHIPS[ent] then GH.UnHull(ent) end
	if GH.GHOSTS[ent] or GH.HULLS[ent] then
		local copy = GH.GHOSTS[ent] or ent.Ghost
		local root = IsValid(copy) and copy.MyShip
		local data = GH.SHIPS[root]
		if data and not data.Closing then
			if data.MainGhost == copy then
				GH.UnHull(root)
			else
				GH.RemoveHullGhost(root, data, copy, data.Ghosts[copy])
				data.NeedsRebuild = true
			end
		end
	end
	if GH.PHYSGHOSTS[ent] then GH.ReleasePhysGhost(ent, GH.PHYSGHOSTS[ent]) end
	if ent.SLIsGhost and ent.SLMyGhost then
		local data = GH.SHIPS[ent.GHProxyRoot]
		if ent.Permanent and data and not data.Closing then data.NeedsRebuild = true end
		GH.ReleasePhysGhost(ent.SLMyGhost, ent)
	end
	if ent.InShip and not ent.SLIsGhost then forgetOccupant(ent) end
end)

hook.Add("PreCleanupMap", "GHRemoveShips", function()
	for root in pairs(GH.SHIPS) do GH.UnHull(root) end
end)

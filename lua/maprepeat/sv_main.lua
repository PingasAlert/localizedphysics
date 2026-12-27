local map = MapRepeat
local origin = "0 0 0"
local saved = {}

-- The room owns the player's active gravity while inside. In space, change
-- the value restored on exit instead, even if a crossing happens in a seat.
local function playerGravity(ent, value)
	if ent.GHGravityBefore ~= nil then
		ent.GHGravityBefore = value
	else
		ent:SetGravity(value)
	end
end

local function restore(ent)
	local state = saved[ent]
	saved[ent] = nil
	if not state or not IsValid(ent) then return end
	if state.player ~= nil then
		playerGravity(ent, state.player)
	else
		for bone, enabled in pairs(state) do
			if IsValid(bone) then bone:EnableGravity(enabled) end
		end
	end
end

function map.UpdateGravity(ent, z)
	if not map.Space or z < map.Space then
		restore(ent)
		return
	end
	if ent:IsPlayer() then
		if saved[ent] then return end
		saved[ent] = {player = ent.GHGravityBefore or ent:GetGravity()}
		playerGravity(ent, 0.0001)
	elseif ent:GetClass() ~= "prop_combine_ball" then
		local state = saved[ent] or {}
		for i = 0, ent:GetPhysicsObjectCount() - 1 do
			local bone = ent:GetPhysicsObjectNum(i)
			if IsValid(bone) and state[bone] == nil then
				state[bone] = bone:IsGravityEnabled()
				if state[bone] then bone:EnableGravity(false) end
			end
		end
		if next(state) then saved[ent] = state end
	end
end

map.OnShutdown(function()
	for ent in pairs(saved) do restore(ent) end
end)
map.AddHook("EntityRemoved", "MR_DiscardGravity", function(ent) saved[ent] = nil end)

function map.AssignInitialCells()
	for _, ent in ipairs(ents.GetAll()) do
		if IsValid(ent) and not map.RGen[ent] and not ent.MyShip and not ent.SLIsGhost
			and (ent:IsPlayer() or ent:IsVehicle() or ent:IsNPC() or ent:IsWeapon()
				or ent:GetMoveType() == MOVETYPE_VPHYSICS) then
			local current = map.CelledEnts[ent]
			map.SetCell(ent, type(current) == "string" and current or origin)
		end
	end
end

map.AddHook("PlayerSpawn", "MR_Spawn", function(ply)
	map.SetCell(ply, origin)
	for _, wep in ipairs(ply:GetWeapons()) do map.SetCell(wep, origin) end
end)
map.AddHook("WeaponEquip", "MR_Equip", function(wep, ply)
	if IsValid(ply) and ply.Cells then map.SetCell(wep, ply.Cells[1]) end
end)
map.AddHook("PhysgunPickup", "SL_MRPickup", function(ply, ent)
	if map.RGen[ent] or not map.SameCell(ply, ent) then return false end
end)
map.AddHook("AllowGhostSpot", "MR_GH_Ghosts", function(pos, radius)
	local s = map.Sync
	if pos.x < s.left + radius or pos.x > s.right - radius
		or pos.y < s.top + radius or pos.y > s.bottom - radius
		or pos.z < s.down + radius or pos.z > s.up - radius then return false end
end)

local meta = FindMetaTable("Entity")
local eye = meta.EyePos
if eye then
	map.Override(meta, "RealEyePos", eye)
	map.Override(meta, "EyePos", function(self)
		local cell = map.CelledEnts[self]
		if type(cell) == "string" and map.PosWrap <= 0 then return map.CellToPos(eye(self), cell) end
		return eye(self)
	end)
end

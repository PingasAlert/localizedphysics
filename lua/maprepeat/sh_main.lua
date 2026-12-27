local map = MapRepeat
local cells, assigned = map.Cells, map.CelledEnts
local memberships, published, pending = {}, {}, {}
local origin = "0 0 0"

-- Movement and generation only queue changes. Never modify contact rules
-- during a physics callback or call into generation from ShouldCollide.
local function queue(ent)
	pending[ent] = true
end

function map.FlushCollisions()
	for ent in pairs(pending) do
		pending[ent] = nil
		if IsValid(ent) then
			local current
			if assigned[ent] or map.RGen[ent] then
				current = {}
				for cell in pairs(memberships[ent] or {}) do current[cell] = true end
			end
			published[ent] = current
			GravHull.SetCellCollision(ent, current ~= nil)
		end
	end
end
map.AddHook("Think", "MR_CollisionRefresh", map.FlushCollisions)
map.AddHook("ShouldCollide", "SL_MRCollide", function(a, b)
	local left, right = published[a], published[b]
	if not left or not right then return end
	if GravHull.HasHullCollision(a) or GravHull.HasHullCollision(b) then return end
	for cell in pairs(left) do
		if right[cell] then return end
	end
	return false
end)

local function publish(ent, cell)
	assigned[ent] = cell
	if CLIENT and ent == LocalPlayer() then
		local coords = map.CellToArray(cell)
		ent.CellStr = coords and cell or nil
		ent.Cell = coords and Vector(coords[1], coords[2], coords[3]) or nil
	end
	queue(ent)
end

function map.ClearCells(ent)
	for cell in pairs(memberships[ent] or {}) do
		local group = cells[cell]
		if group then
			group[ent] = nil
			if not next(group) then cells[cell] = nil end
		end
	end
	memberships[ent] = nil
	if SERVER and IsValid(ent) then ent.Cells = nil end
	publish(ent, map.RGen[ent] and true or nil)
end

-- Generated memberships belong to the deterministic rule cache, not to
-- the network snapshot. Keep a cell while any live object occupies it.
function map.ForgetGenerated(cell)
	local group = cells[cell]
	if not group then return true end
	for ent in pairs(group) do
		if ent ~= "gen" and not map.RGen[ent] then return false end
	end
	for ent in pairs(group) do
		if ent ~= "gen" then
			memberships[ent][cell] = nil
			if SERVER and IsValid(ent) and ent.Cells then
				for i, key in ipairs(ent.Cells) do
					if key == cell then table.remove(ent.Cells, i) break end
				end
			end
			queue(ent)
		end
	end
	cells[cell] = nil
	return true
end

function map.AddCell(ent, cell, generated)
	if not IsValid(ent) or not map.CellToArray(cell) then return end
	local group = cells[cell] or {}
	if group[ent] then return end
	cells[cell], group[ent] = group, true
	local set = memberships[ent] or {}
	memberships[ent], set[cell] = set, true
	if SERVER then
		ent.Cells = ent.Cells or {}
		ent.Cells[#ent.Cells + 1] = cell
	end
	if generated or map.RGen[ent] or assigned[ent] then
		publish(ent, true)
	else
		publish(ent, cell)
	end
	if not generated and map.Changed then map.Changed(ent) end
end

function map.SetCell(ent, cell)
	if not IsValid(ent) or map.RGen[ent] then return end
	local c = map.CellToArray(cell)
	if not c then return end
	cell = map.CellKey(c[1], c[2], c[3])
	if assigned[ent] ~= cell then
		map.ClearCells(ent)
		map.AddCell(ent, cell)
	end
	if not (cells[cell] and cells[cell].gen) then map.GenCell(cell) end
	if SERVER then map.UpdateGravity(ent, c[3]) end
end

function map.InCell(ent, cell)
	if not IsEntity(ent) then return false end
	-- Hidden panels and proxies follow their hull's membership without
	-- acquiring a second position offset or independent space gravity.
	local root = ent.GHProxyRoot or ent.MyShip or (GravHull and GravHull.CollisionRoot and GravHull.CollisionRoot(ent))
	if IsValid(root) and type(assigned[root]) == "string" then return assigned[root] == cell end
	if assigned[ent] or map.RGen[ent] then
		return cells[cell] ~= nil and cells[cell][ent] == true
	end
	if ent:IsWorld() or ent:GetMoveType() == MOVETYPE_NONE or (CLIENT and ent:EntIndex() <= 0) then
		return true
	end
	return cell == origin
end

function map.SameCell(a, b)
	local first, second = assigned[a], assigned[b]
	if type(first) == "string" then return map.InCell(b, first) end
	if type(second) == "string" then return map.InCell(a, second) end
	if not first or not second then return true end
	for cell in pairs(memberships[a] or {}) do
		if map.InCell(b, cell) then return true end
	end
	return false
end

map.AddHook("EntityRemoved", "MR_Forget", function(ent)
	if assigned[ent] or map.RGen[ent] then
		if map.Removed then map.Removed(ent) end
		map.RGen[ent] = nil
		map.ClearCells(ent)
	end
	published[ent], pending[ent] = nil, nil
end)

map.OnShutdown(function()
	for ent in pairs(published) do GravHull.SetCellCollision(ent, false) end
	for ent in pairs(assigned) do
		if IsValid(ent) then
			if SERVER then ent.Cells = nil end
			if CLIENT and ent == LocalPlayer() then ent.Cell, ent.CellStr = nil, nil end
		end
	end
end)

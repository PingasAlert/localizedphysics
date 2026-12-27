local MR, GH = MapRepeat, GravHull
local bounds = MR.Sync

-- Only the engine's candidate entities reach this function. Table filters
-- can contain either entities or class names. A function already returns
-- true for a hit and must not be inverted by the table-only whitelist flag.
local function makeFilter(original, whitelist)
	local lookup
	if type(original) == "table" and not IsEntity(original) then
		lookup = {}
		for _, item in ipairs(original) do lookup[item] = true end
	end
	return function(cell)
		return function(ent)
			if not MR.InCell(ent, cell) then return false end
			if lookup then
				local listed = lookup[ent] or lookup[ent:GetClass()] or false
				if whitelist then return listed end
				return not listed
			end
			if type(original) == "function" then return original(ent) end
			return ent ~= original
		end
	end
end

local function copy(v)
	if not v then return Vector() end
	return Vector(v.x, v.y, v.z)
end

local hull, entity = MR.NativeHull or util.TraceHull, util.TraceEntity
local zero = Vector(0, 0, 0)

-- Intersect the motion of a box with one axis of one cell. Expand the
-- cell by the box extents so a leading edge can hit beyond the seam even
-- when the trace's center never leaves its starting cell.
local function interval(pos, delta, low, high)
	if delta == 0 then
		if pos < low or pos >= high then return 1, 0 end
		return 0, 1
	end
	local a, b = (low - pos) / delta, (high - pos) / delta
	return math.min(a, b), math.max(a, b)
end

-- TraceEntity can have a model origin outside its collision box. Seed the
-- traversal from a point on the actual sweep and keep the engine's origin.
local function initialCell(start, stop, mins, maxs)
	if mins.x <= 0 and mins.y <= 0 and mins.z <= 0 and maxs.x >= 0 and maxs.y >= 0 and maxs.z >= 0 then
		return MR.PosToCell(start, stop)
	end
	local offset = Vector((mins.x + maxs.x) / 2, (mins.y + maxs.y) / 2, (mins.z + maxs.z) / 2)
	local cell, a, b = MR.PosToCell(start + offset, stop + offset)
	if cell then return cell, a - offset, b - offset end
end

local function trace(raw, spec, mins, maxs, ...)
	if MapRepeat ~= MR or (MR.PosWrap or 0) > 0 then return raw(spec, ...) end
	local query = {}
	for key, value in pairs(spec) do query[key] = value end
	local filter = makeFilter(spec.filter, spec.whitelist)
	query.whitelist = nil
	local start, stop = copy(spec.start), copy(spec.endpos)
	mins, maxs = mins or zero, maxs or zero
	local cell, a, b = initialCell(start, stop, mins, maxs)
	if not cell or not MR.PosToCell(stop) then return end

	-- Keep ordinary short traces to one call. Stock QuickTrace supplies
	-- its original filter via util.TraceLine, including single entities.
	if math.min(a.x, b.x) + mins.x >= bounds.left and math.max(a.x, b.x) + maxs.x < bounds.right
		and math.min(a.y, b.y) + mins.y >= bounds.top and math.max(a.y, b.y) + maxs.y < bounds.bottom
		and math.min(a.z, b.z) + mins.z >= bounds.down and math.max(a.z, b.z) + maxs.z < bounds.up then
		MR.GenCell(cell)
		query.start, query.endpos, query.filter = a, b, filter(cell)
		local result = raw(query, ...)
		if not result then return end
		result.StartPos = start
		return GH.ResolveTrace(result, cell)
	end

	-- Visit intersected cells in entry order. A swept box may occupy several
	-- cells at once. Only finish once no remaining cell can yield an earlier hit.
	local width = bounds.right - bounds.left
	local depth = bounds.bottom - bounds.top
	local height = bounds.up - bounds.down
	local dx, dy, dz = stop.x - start.x, stop.y - start.y, stop.z - start.z
	local coords = MR.CellToArray(cell)
	local queue, seen = {}, {}
	local function enqueue(i, j, k)
		local key = MR.CellKey(coords[1] + i, coords[2] + j, coords[3] + k)
		if not key or seen[key] then return end
		seen[key] = true
		local x, y, z = a.x - i * width, a.y - j * depth, a.z - k * height
		local x1, x2 = interval(x, dx, bounds.left - maxs.x, bounds.right - mins.x)
		local y1, y2 = interval(y, dy, bounds.top - maxs.y, bounds.bottom - mins.y)
		local z1, z2 = interval(z, dz, bounds.down - maxs.z, bounds.up - mins.z)
		local first, last = math.max(0, x1, y1, z1), math.min(1, x2, y2, z2)
		if first > last or first >= 1 then return end
		local index = #queue + 1
		while index > 1 and queue[index - 1].first < first do
			queue[index] = queue[index - 1]
			index = index - 1
		end
		queue[index] = {cell=key, i=i, j=j, k=k, x=x, y=y, z=z, first=first, last=last}
	end
	enqueue(0, 0, 0)
	local best, bestCell, hitTime, furthest
	-- Bound work even for extreme distances or very small custom maps.
	for _ = 1, 256 do
		local part = table.remove(queue)
		if not part or (hitTime and part.first >= hitTime) then break end
		local first, last = part.first, part.last
		if last > first then
			MR.GenCell(part.cell)
			query.filter = filter(part.cell)
			query.start = Vector(part.x + dx * first, part.y + dy * first, part.z + dz * first)
			query.endpos = Vector(part.x + dx * last, part.y + dy * last, part.z + dz * last)
			-- A neighboring sweep can end earlier or miss altogether. Preserve
			-- the winning fields if the engine is about to reuse that table.
			if best and best == spec.output and (hitTime or last < furthest) then
				local saved = {}
				for key, value in pairs(best) do saved[key] = value end
				best = saved
			end
			local result = raw(query, ...)
			if not result then return end
			if first > 0 and result.StartSolid then
				-- The ray entered a solid at a seam, not at its original start.
				result.StartSolid, result.AllSolid = false, false
				result.Hit, result.Fraction, result.FractionLeftSolid = true, 0, 0
				result.HitPos = query.start
			elseif result.FractionLeftSolid then
				result.FractionLeftSolid = result.FractionLeftSolid * last
			end
			local fraction = first + (result.Fraction or 1) * (last - first)
			if result.Fraction then result.Fraction = fraction end
			if result.Hit or result.StartSolid or result.AllSolid then
				if not hitTime or fraction < hitTime then
					best, bestCell, hitTime = result, part.cell, fraction
				end
			elseif not hitTime and (not best or last >= furthest) then
				best, bestCell, furthest = result, part.cell, last
			end
		end
		-- Zero-width intersections join diagonal cells at an edge or corner.
		local i, j, k = part.i, part.j, part.k
		enqueue(i - 1, j, k)
		enqueue(i + 1, j, k)
		enqueue(i, j - 1, k)
		enqueue(i, j + 1, k)
		enqueue(i, j, k - 1)
		enqueue(i, j, k + 1)
	end
	if not best then return end
	if spec.output and best ~= spec.output then
		for key in pairs(spec.output) do
			if best[key] == nil then spec.output[key] = nil end
		end
		for key, value in pairs(best) do spec.output[key] = value end
		best = spec.output
	end
	best.StartPos = start
	return GH.ResolveTrace(best, bestCell)
end

function MR.TraceLine(spec)
	return trace(GH.TraceLine, spec)
end

function MR.TraceHull(spec)
	return trace(hull, spec, spec.mins, spec.maxs)
end
-- Preserve a later addon's wrapper around the startup dispatcher. Wrapping
-- it again would apply the cell transform and filter twice.
if util.TraceHull == hull then MR.Override(util, "TraceHull", MR.TraceHull) end
if entity then
	MR.Override(util, "TraceEntity", function(spec, ent)
		local mins, maxs
		if IsValid(ent) and ent.GetCollisionBounds then mins, maxs = ent:GetCollisionBounds() end
		return trace(entity, spec, mins, maxs, ent)
	end)
end

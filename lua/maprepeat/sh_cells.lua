local MR = MapRepeat
local limit = 2147483647
MR.RGen = MR.RGen or {}

local function dimensions(bounds)
	return bounds.right - bounds.left, bounds.bottom - bounds.top, bounds.up - bounds.down
end

local function integer(value)
	if type(value) == "string" and value:match("^[+-]?%d+$") then value = tonumber(value) end
	if type(value) == "number" and math.abs(value) <= limit and value == math.floor(value) then
		return value == 0 and 0 or math.floor(value)
	end
end

function MR.CellKey(x, y, z)
	x, y, z = integer(x), integer(y), integer(z)
	if x and y and z then return x .. " " .. y .. " " .. z end
end

local function tokens(value)
	if type(value) ~= "string" or #value > 96 then return end
	return value:match("^%s*(%S+)%s+(%S+)%s+(%S+)%s*$")
end

function MR.CellToArray(cell)
	local x, y, z = tokens(cell)
	x, y, z = integer(x), integer(y), integer(z)
	if x and y and z then return {x, y, z} end
end

function MR.CellToPos(pos, cell)
	local c = MR.CellToArray(cell)
	if not c then return Vector(pos.x, pos.y, pos.z) end
	local width, depth, height = dimensions(MR.Sync)
	return Vector(pos.x + width * c[1], pos.y + depth * c[2], pos.z + height * c[3])
end

-- Cells include their lower face. Both points in a segment must use the
-- first point's frame, even when the second lies across a seam.
function MR.PosToCell(pos, finish)
	local bounds = MR.Sync
	local width, depth, height = dimensions(bounds)
	local x = math.floor((pos.x - bounds.left) / width)
	local y = math.floor((pos.y - bounds.top) / depth)
	local z = math.floor((pos.z - bounds.down) / height)
	local cell = MR.CellKey(x, y, z)
	if not cell then return end
	local a = Vector(pos.x - width * x, pos.y - depth * y, pos.z - height * z)
	local b
	if finish then b = Vector(finish.x - width * x, finish.y - depth * y, finish.z - height * z) end
	return cell, a, b
end

local function normalize(rule, offset)
	if type(rule) ~= "table" then return end
	local out = {}
	for i = 1, 3 do
		local value = rule[i]
		local number = integer(value)
		if number then
			number = integer(number + (offset and offset[i] or 0))
			if not number then return end
			out[i] = tostring(number)
		elseif value == "?" then
			out[i] = value
		elseif type(value) == "string" then
			local chance = tonumber(value:match("^%%(%d+)$"))
			if not chance or chance > 100 then return end
			out[i] = "%" .. chance
		else
			return
		end
	end
	return out
end

-- An entity can specify multiple alternative cells. A percentage roll is
-- tied to a map entity, rule, axis and cell so visiting in a different order
-- on a late client cannot change a road, hill or house.
local function matches(ent, cell, point, rule)
	for i = 1, 3 do
		local value = rule[i]
		if value:sub(1, 1) == "%" then
			local key = ent:EntIndex() .. "|" .. cell .. "|" .. table.concat(rule, " ") .. "|" .. i
			if tonumber(util.CRC(key)) % 100 >= tonumber(value:sub(2)) then return false end
		elseif value ~= "?" and tonumber(value) ~= point[i] then
			return false
		end
	end
	return true
end

local function populate(ent, cell, point)
	for _, rule in ipairs(MR.RGen[ent]) do
		if matches(ent, cell, point, rule) then
			MR.AddCell(ent, cell, true)
			return
		end
	end
end

-- Cache visited cells. Occupied cells are pinned by the membership manager.
local recent, visits, size = {}, 0, 0
local function occupied(cell)
	for ent in pairs(MR.Cells[cell] or {}) do
		if ent ~= "gen" and not MR.RGen[ent] then return true end
	end
	return false
end

local function evict()
	local oldest, time
	for key, visit in pairs(recent) do
		if (not time or visit < time) and not occupied(key) then
			oldest, time = key, visit
		end
	end
	if oldest and MR.ForgetGenerated(oldest) ~= false then
		recent[oldest], size = nil, size - 1
		return true
	end
end

function MR.GenCell(cell)
	-- Most traces and draw passes revisit the same canonical cell names.
	local cached = MR.Cells[cell]
	if cached and cached.gen then
		visits = visits + 1
		recent[cell] = visits
		return cached
	end
	local point = MR.CellToArray(cell)
	if not point then return end
	cell = MR.CellKey(point[1], point[2], point[3])
	visits = visits + 1
	if not recent[cell] then
		while size >= 128 do
			if not evict() then break end
		end
		size = size + 1
	end
	recent[cell] = visits
	local entries = MR.Cells[cell] or {}
	MR.Cells[cell] = entries
	if not entries.gen then
		entries.gen = true
		for ent in pairs(MR.RGen) do
			if IsValid(ent) then populate(ent, cell, point) end
		end
	end
	return entries
end

-- Late entity creation also needs to populate cells already visited. The
-- server transmits rules once rather than streaming every generated tile.
function MR.SetRules(ent, rules, offset)
	if not IsValid(ent) or type(rules) ~= "table" then return end
	local normalized, seen = {}, {}
	for _, rule in ipairs(rules) do
		local values = normalize(rule, offset)
		if values then
			local key = table.concat(values, " ")
			if not seen[key] then
				normalized[#normalized + 1] = values
				seen[key] = true
			end
		end
	end
	if #normalized == 0 then return end
	MR.RGen[ent] = normalized
	MR.ClearCells(ent)
	for cell in pairs(recent) do populate(ent, cell, MR.CellToArray(cell)) end
	if SERVER and MR.RulesChanged then MR.RulesChanged(ent) end
	return true
end

-- Hammer can supply the reference after the cell keys. Wait until all
-- keyvalues are collected before evaluating any numeric offsets.
local pending = {}
function MR.ApplyKeyValue(ent, key, value)
	if key == "space" then
		local threshold = integer(value)
		if threshold and threshold ~= 0 then MR.Space = threshold end
		return
	end
	if key ~= "ref" and not key:match("^cell%d*$") then return end
	local rule = pending[ent] or {}
	pending[ent] = rule
	if key == "ref" then
		rule.offset = MR.CellToArray(value)
	else
		rule[#rule + 1] = {tokens(value)}
	end
end

function MR.FinalizeRules()
	for ent, rules in pairs(pending) do MR.SetRules(ent, rules, rules.offset) end
	pending = {}
end

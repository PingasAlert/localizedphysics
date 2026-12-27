local GH = GravHull
local REMOVE, HULL, CONTENT, COLLISION_ONLY = 0, 1, 2, 3
local records, dependencies, created = {}, {}, {}

local function readReference()
	return {index = net.ReadUInt(16), creation = net.ReadUInt(24)}
end

local function resolve(ref)
	local ent = Entity(ref.index)
	if IsValid(ent) and ent:GetCreationID() == ref.creation then return ent end
end

local function same(a, b)
	if not a or not b then return a == b end
	return a.index == b.index and a.creation == b.creation
end

local function bind(row)
	if row.bound then return end
	local ent, root = resolve(row.subject), resolve(row.root)
	local other = row.other and resolve(row.other)
	if not ent or not root or (row.other and not other) then return end

	row.bound, row.ship, row.partner = ent, root, other
	GH.SetHullCollision(ent, root, row.kind == HULL)
	if row.kind ~= COLLISION_ONLY then
		GH.AttachShipObject(ent, row.kind == HULL, root, other)
	end
end

local function unbind(row)
	local ent = row.bound
	if not ent then return end
	row.bound, row.ship, row.partner = nil, nil, nil
	GH.SetHullCollision(ent, nil)
	if row.kind ~= COLLISION_ONLY then
		GH.DetachShipObject(ent, row.kind == HULL)
	end
end

-- Keep unresolved rows without polling or timing out. A networked entity can
-- first appear long after the snapshot, or be recreated by a full update.
local function track(row, enabled)
	for _, ref in ipairs({row.subject, row.root, row.other}) do
		local index = ref.index
		local bucket = dependencies[index] or {}
		bucket[row] = enabled or nil
		dependencies[index] = next(bucket) and bucket or nil
	end
end

local function receiveRow()
	local kind = net.ReadUInt(2)
	local subject = readReference()
	local old = records[subject.index]
	local row
	if kind == REMOVE then
		if not old or not same(old.subject, subject) then return end
	else
		row = {kind = kind, subject = subject, root = readReference()}
		if kind == HULL or kind == CONTENT then row.other = readReference() end
		if old and old.kind == kind and same(old.subject, subject)
			and same(old.root, row.root) and same(old.other, row.other) then
			bind(old)
			return
		end
	end
	if old then
		unbind(old)
		track(old, false)
	end
	records[subject.index] = row
	if row then
		track(row, true)
		bind(row)
	end
end

net.Receive("sl_ship_object", function()
	for i = 1, net.ReadUInt(6) do receiveRow() end
end)

hook.Add("EntityRemoved", "SLUnbindShipObject", function(ent)
	local bucket = dependencies[ent:EntIndex()]
	if bucket then
		for row in pairs(bucket) do
			if row.bound == ent or row.ship == ent or row.partner == ent then unbind(row) end
		end
	end
end)

hook.Add("NetworkEntityCreated", "SLWatchShipObject", function(ent)
	local index = ent:EntIndex()
	if dependencies[index] then created[index] = true end
end)

hook.Add("Think", "SLBindShipObjects", function()
	for index in pairs(created) do
		created[index] = nil
		local bucket = dependencies[index]
		if bucket then
			for row in pairs(bucket) do bind(row) end
		end
	end
end)

hook.Add("InitPostEntity", "SLRequestShipObjects", function()
	net.Start("sl_ship_ready")
	net.SendToServer()
end)

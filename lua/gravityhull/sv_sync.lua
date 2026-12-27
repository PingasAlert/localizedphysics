local GH = GravHull
local REMOVE, HULL, CONTENT, COLLISION_ONLY = 0, 1, 2, 3
local BATCH_SIZE = 32
local active, queues = {}, {}

util.AddNetworkString("sl_ship_ready")

-- Keep the identity even through EntityRemoved. Indices alone can be reused,
-- and net.ReadEntity would discard references outside the client's PVS.
local function reference(ent)
	if not IsValid(ent) or ent:EntIndex() <= 0 then return end
	return {index = ent:EntIndex(), creation = ent:GetCreationID()}
end

local function writeReference(ref)
	net.WriteUInt(ref.index, 16)
	net.WriteUInt(ref.creation, 24)
end

-- A pending snapshot and subsequent changes share a queue. Each slot holds
-- only its latest state, so undo can cancel a snapshot entry before it is sent.
local function enqueue(row, recipient)
	local key = row.subject.index .. ":" .. row.subject.creation
	if recipient then
		local queue = queues[recipient]
		if queue then queue[key] = row end
		return
	end
	for _, queue in pairs(queues) do queue[key] = row end
end

function GH.ShipObject(ent, present, hull, root, other, recipient)
	local row = active[ent]
	if present then
		local subject, ship, partner = reference(ent), reference(root), reference(other)
		if not subject or not ship or ((hull or other) and not partner) then return end
		local kind = hull and HULL or (partner and CONTENT or COLLISION_ONLY)
		row = {kind = kind, subject = subject, root = ship, other = partner}
		if not recipient then active[ent] = row end
	else
		if not row then return end
		row = {kind = REMOVE, subject = row.subject}
		if not recipient then active[ent] = nil end
	end
	enqueue(row, recipient)
end

hook.Add("EntityRemoved", "SLForgetShipObject", function(ent)
	if active[ent] then GH.ShipObject(ent, false) end
end)

net.Receive("sl_ship_ready", function(_, ply)
	-- No client-provided state is read. Accept one request per connection.
	if not IsValid(ply) or queues[ply] then return end
	queues[ply] = {}
	for _, row in pairs(active) do enqueue(row, ply) end
end)

hook.Add("PlayerDisconnected", "SLForgetShipClient", function(ply)
	queues[ply] = nil
end)

local function sendBatch(ply, queue)
	local batch = {}
	for index, row in pairs(queue) do
		batch[#batch + 1] = row
		queue[index] = nil
		if #batch == BATCH_SIZE then break end
	end

	net.Start("sl_ship_object")
	net.WriteUInt(#batch, 6)
	for _, row in ipairs(batch) do
		net.WriteUInt(row.kind, 2)
		writeReference(row.subject)
		if row.root then writeReference(row.root) end
		if row.other then writeReference(row.other) end
	end
	net.Send(ply)
end

hook.Add("Tick", "SLSendShipObjects", function()
	for ply, queue in pairs(queues) do
		if not IsValid(ply) then
			queues[ply] = nil
		elseif next(queue) then
			sendBatch(ply, queue)
		end
	end
end)

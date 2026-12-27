-- A reliable stream per client, including initial state and subsequent moves.
-- Repeated changes to an unsent entity replace its row. Each packet contains
-- at most 32 rows and each rules fragment contains at most 16 small triples.
local BEGIN, UPDATE, STOP = 0, 1, 2
local REMOVE, MOVE, RULES = 0, 1, 2
local channel = "maprepeat_sync"

local function put(queue, row)
	local index = row.index
	if not queue.rows[index] then
		queue.last = queue.last + 1
		queue.keys[queue.last] = index
	end
	queue.rows[index] = {row = row, offset = 1}
end

local function writeRow(entry)
	local row, first = entry.row, entry.offset
	net.WriteUInt(row.kind, 2)
	net.WriteUInt(row.index, 16)
	net.WriteUInt(row.creation, 24)
	if row.kind == MOVE then
		net.WriteString(row.cell)
	elseif row.kind == RULES then
		local last = math.min(first + 15, #row.rules)
		net.WriteBool(first == 1)
		net.WriteBool(last == #row.rules)
		net.WriteUInt(last - first + 1, 5)
		for i = first, last do
			local rule = row.rules[i]
			for axis = 1, 3 do net.WriteString(rule[axis]) end
		end
		entry.offset = last + 1
		return last == #row.rules
	end
	return true
end

local function send(map, keys, ply, queue)
	if not queue.begin and queue.first > queue.last then return end
	net.Start(channel)
	if queue.begin then
		net.WriteUInt(BEGIN, 2)
		for _, key in ipairs(keys) do net.WriteFloat(map.Sync[key]) end
		net.WriteInt(map.Space or 0, 32)
		queue.begin = false
	else
		net.WriteUInt(UPDATE, 2)
	end
	for _ = 1, 32 do
		local index = queue.keys[queue.first]
		if not index then break end
		net.WriteBool(true)
		if writeRow(queue.rows[index]) then
			queue.keys[queue.first], queue.rows[index] = nil, nil
			queue.first = queue.first + 1
		end
	end
	local drained = queue.first > queue.last
	net.WriteBool(false)
	-- Do not make a slow join wait for the moving world to become idle.
	net.WriteBool(queue.first > queue.snapshotLast)
	net.Send(ply)
	if drained then queue.first, queue.last, queue.snapshotLast = 1, 0, 0 end
end

local function server(keys)
	util.AddNetworkString("maprepeat_ready")
	util.AddNetworkString(channel)
	local waiting = setmetatable({}, {__mode = "k"})
	net.Receive("maprepeat_ready", function(_, ply)
		if not IsValid(ply) then return end
		if MapRepeat and MapRepeat.PlayerData then
			MapRepeat.PlayerData(ply)
		else
			waiting[ply] = true
		end
	end)

	return function(map)
		local clients, active = {}, {}
		local function changed(ent)
			if not IsValid(ent) or ent:EntIndex() <= 0 then return end
			local cell, rules = map.CelledEnts[ent], map.RGen[ent]
			if not rules and type(cell) ~= "string" then return end
			local row = {kind = rules and RULES or MOVE, index = ent:EntIndex(),
				creation = ent:GetCreationID(), cell = cell, rules = rules}
			active[ent] = row
			for _, queue in pairs(clients) do put(queue, row) end
		end
		map.Changed, map.RulesChanged = changed, changed
		for ent in pairs(map.CelledEnts) do changed(ent) end
		function map.Removed(ent)
			local row = active[ent]
			if not row then return end
			active[ent] = nil
			local removal = {kind = REMOVE, index = row.index, creation = row.creation}
			for _, queue in pairs(clients) do put(queue, removal) end
		end
		local function snapshot(ply)
			if not map.CelledEnts[ply] then map.SetCell(ply, "0 0 0") end
			local queue = {begin = true, rows = {}, keys = {}, first = 1, last = 0}
			clients[ply] = queue
			for _, row in pairs(active) do put(queue, row) end
			queue.snapshotLast = queue.last
		end
		function map.PlayerData(ply)
			if not clients[ply] then snapshot(ply) end
		end
		function map.ResyncClients()
			for ply in pairs(clients) do if IsValid(ply) then snapshot(ply) end end
		end
		function map.StopClients()
			for ply in pairs(clients) do
				if IsValid(ply) then
					net.Start(channel)
					net.WriteUInt(STOP, 2)
					net.Send(ply)
				end
			end
		end
		map.AddHook("Tick", "MR_Send", function()
			for ply, queue in pairs(clients) do
				if IsValid(ply) then send(map, keys, ply, queue) else clients[ply] = nil end
			end
		end)
		map.AddHook("PlayerDisconnected", "MR_Disconnect", function(ply)
			clients[ply], waiting[ply] = nil, nil
		end)
		for ply in pairs(waiting) do
			if IsValid(ply) then snapshot(ply) end
			waiting[ply] = nil
		end
	end
end

-- Entity indices alone are not stable through PVS changes or map cleanups.
-- Keep records until explicit removal, but bind only a matching incarnation.
local function bind(map, row)
	local ent = Entity(row.index)
	if not IsValid(ent) or ent:GetCreationID() ~= row.creation or row.bound == ent then return end
	row.bound = ent
	if row.rules then map.SetRules(ent, row.rules) else map.SetCell(ent, row.cell) end
end

local function readRow(state)
	local kind = net.ReadUInt(2)
	local index, creation = net.ReadUInt(16), net.ReadUInt(24)
	local row = {index = index, creation = creation}
	local old, map = state.rows[index], state.map
	if kind == RULES then
		local first, last = net.ReadBool(), net.ReadBool()
		local rules = first and {} or state.partial[index]
		for i = 1, net.ReadUInt(5) do
			rules[#rules+1] = {net.ReadString(), net.ReadString(), net.ReadString()}
		end
		if not last then state.partial[index] = rules return end
		row.rules = rules
	elseif kind == MOVE then
		row.cell = net.ReadString()
	else
		state.partial[index] = nil
		if not old or old.creation ~= creation then return end
		row = nil
	end
	state.partial[index], state.rows[index] = nil, row
	if not map then return end
	if old and old.bound and (not row or old.creation ~= creation or old.rules) then
		map.RGen[old.bound] = nil
		map.ClearCells(old.bound)
	end
	if row then bind(map, row) end
end

local function installClient(state, map)
	state.map = map
	if state.space ~= 0 then map.Space = state.space end
	for _, row in pairs(state.rows) do bind(map, row) end
	local created = {}
	map.AddHook("EntityRemoved", "MR_Unbind", function(ent)
		local row = state.rows[ent:EntIndex()]
		if row and row.bound == ent then row.bound = nil end
	end)
	map.AddHook("NetworkEntityCreated", "MR_Bind", function(ent)
		local index = ent:EntIndex()
		if state.rows[index] then created[index] = true end
	end)
	map.AddHook("Think", "MR_Resolve", function()
		for index in pairs(created) do
			created[index] = nil
			local row = state.rows[index]
			if row then bind(map, row) end
		end
	end)
end

return function(keys, validBounds, activate)
	if SERVER then return server(keys) end
	local state
	local function tryActivate()
		if not state or state.map then return end
		local ply = LocalPlayer()
		local own = IsValid(ply) and state.rows[ply:EntIndex()]
		if not own or not own.cell or own.creation ~= ply:GetCreationID() then
			hook.Add("Think", "MR_WaitForPlayer", tryActivate)
			return
		end
		hook.Remove("Think", "MR_WaitForPlayer")
		activate(state.bounds, function(map) installClient(state, map) end)
	end
	hook.Add("InitPostEntity", "MR_Ready", function()
		hook.Remove("InitPostEntity", "MR_Ready")
		net.Start("maprepeat_ready")
		net.SendToServer()
	end)
	net.Receive(channel, function()
		local stage = net.ReadUInt(2)
		if stage == BEGIN or stage == STOP then hook.Remove("Think", "MR_WaitForPlayer") end
		if stage == STOP then
			state = nil
			if MapRepeat then MapRepeat.Shutdown() end
			return
		end
		if stage == BEGIN then
			local bounds = {}
			for _, key in ipairs(keys) do bounds[key] = net.ReadFloat() end
			state = nil
			if not validBounds(bounds) then return end
			state = {bounds = bounds, space = net.ReadInt(32), rows = {}, partial = {}}
		end
		if not state or (state.map and state.map ~= MapRepeat) then return end
		while net.ReadBool() do readRow(state) end
		if net.ReadBool() and not state.map then tryActivate() end
	end)
end

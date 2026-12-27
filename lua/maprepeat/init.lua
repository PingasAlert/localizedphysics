-- Addons such as StormFox 2 save util.TraceHull during autorun. Let those
-- references follow the current map after synchronization. Calls made before
-- activation or after shutdown go straight to the original function.
local nativeHull = util.TraceHull
local function dispatchHull(query)
	local map = MapRepeat
	if map and map.Installed then return map.TraceHull(query) end
	return nativeHull(query)
end
util.TraceHull = dispatchHull
local function releaseHull()
	if util.TraceHull == dispatchHull then util.TraceHull = nativeHull end
	hook.Remove("InitPostEntity", "MR_TraceReady")
end
hook.Add("InitPostEntity", "MR_TraceReady", releaseHull)

-- Only publish the map hooks once the snapshot is ready.
local keys = {"left", "right", "top", "bottom", "down", "up"}
local function validBounds(bounds)
	if type(bounds) ~= "table" then return false end
	for i, key in ipairs(keys) do
		local value = bounds[key]
		if type(value) ~= "number" or not (math.abs(value) >= 1 and math.abs(value) <= 16384) then return false end
		if (i % 2 == 1) ~= (value < 0) then return false end
	end
	return true
end

local function activate(bounds, seed)
	if not validBounds(bounds) then return end
	-- InitPostEntity hooks can run in either order on the server.
	releaseHull()
	if MapRepeat then MapRepeat.Shutdown() end
	local map = {
		Sync = bounds, Cells = {}, CelledEnts = {}, RGen = {},
		Transition = {}, PosWrap = 0, NativeHull = nativeHull
	}
	local hooks, cleanup = {}, {}
	function map.AddHook(event, id, fn)
		hooks[#hooks + 1] = {event, id, fn}
		if map.Installed then hook.Add(event, id, fn) end
	end
	function map.OnShutdown(fn)
		cleanup[#cleanup + 1] = fn
	end
	function map.Override(tbl, key, fn)
		local original = rawget(tbl, key)
		tbl[key] = fn
		map.OnShutdown(function()
			if rawget(tbl, key) == fn then tbl[key] = original end
		end)
	end
	function map.Shutdown()
		if MapRepeat ~= map then return end
		map.Installed = false
		for _, entry in ipairs(hooks) do hook.Remove(entry[1], entry[2]) end
		for i = #cleanup, 1, -1 do
			local ok, err = pcall(cleanup[i])
			if not ok then ErrorNoHalt("Map Repeater cleanup: " .. tostring(err) .. "\n") end
		end
		MapRepeat = nil
	end

	MapRepeat = map
	local ok, err = pcall(function()
		include("maprepeat/sh_cells.lua")
		include("maprepeat/sh_main.lua")
		if SERVER then include("maprepeat/sv_main.lua") end
		seed(map)
		for x = -1, 1 do
			for y = -1, 1 do
				for z = -1, 1 do map.GenCell(map.CellKey(x, y, z)) end
			end
		end
		include("maprepeat/sh_traces.lua")
		include(SERVER and "maprepeat/sv_crossings.lua" or "maprepeat/cl_main.lua")
		map.AddHook("ShutDown", "MR_Stop", map.Shutdown)
		map.FlushCollisions()
		for _, entry in ipairs(hooks) do hook.Add(entry[1], entry[2], entry[3]) end
		map.Installed = true
	end)
	if ok then return map end
	map.Shutdown()
	ErrorNoHalt("Map Repeater initialization: " .. tostring(err) .. "\n")
end

if SERVER then
	for _, file in ipairs({"sh_main", "sh_cells", "sh_traces", "sh_sync", "cl_main"}) do
		AddCSLuaFile("maprepeat/" .. file .. ".lua")
	end
end
local synchronize = include("maprepeat/sh_sync.lua")(keys, validBounds, activate)
if not SERVER then return end

-- EntityKeyValue can precede info_maprepeat, and key order varies by map.
local pending = {}
local function collect(ent, key, value)
	key = string.lower(key)
	if key == "ref" or key == "space" or key:match("^cell%d*$") then
		pending[#pending+1] = {ent, key, value}
	end
end

local function findBounds()
	for _, info in ipairs(ents.FindByClass("info_maprepeat")) do
		if validBounds(info.MapRepeatBounds) then return info.MapRepeatBounds end
	end
end

local function applyKeys(map)
	for _, entry in ipairs(pending) do
		if IsValid(entry[1]) then map.ApplyKeyValue(entry[1], entry[2], entry[3]) end
	end
	pending = {}
	map.FinalizeRules()
end

hook.Add("EntityKeyValue", "MR_CollectKeys", collect)
hook.Add("InitPostEntity", "MR_DetectMap", function()
	hook.Remove("EntityKeyValue", "MR_CollectKeys")
	hook.Remove("InitPostEntity", "MR_DetectMap")
	local bounds = findBounds()
	if not bounds then pending = {} return end

	activate(bounds, function(map)
		map.ApplyKeyValue(nil, "space", bounds.space)
		applyKeys(map)
		map.AssignInitialCells()
		map.AddHook("EntityKeyValue", "MR_RefreshKeys", collect)
		-- Leave game.CleanUpMap, its filters, callback and return values
		-- entirely to the engine. Re-read the recreated brushes afterwards.
		map.AddHook("PostCleanupMap", "MR_Refresh", function()
			local fresh = findBounds()
			if not fresh then
				map.StopClients()
				map.Shutdown()
				return
			end
			for _, key in ipairs(keys) do map.Sync[key] = fresh[key] end
			map.Space = nil
			map.ApplyKeyValue(nil, "space", fresh.space)
			applyKeys(map)
			map.AssignInitialCells()
			map.ResyncClients()
		end)
		synchronize(map)
	end)
end)

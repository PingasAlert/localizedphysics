-- Keep the legacy overrides out of both Lua realms until the map has supplied
-- usable bounds. A nil MapRepeat is the core's signal to use normal coordinates.
local keys = {"left","right","top","bottom","down","up"}
local function ValidBounds(bounds)
	if not bounds then return false end
	for i,key in ipairs(keys) do
		local value = bounds[key]
		-- Both PosToCell and the draw loop assume each axis straddles zero.
		if not value or not (math.abs(value) >= 1 and math.abs(value) <= 16384) then return false end
		if (i % 2 == 1) ~= (value < 0) then return false end
	end
	return true
end

local function LoadModule(bounds)
	MapRepeat = { Sync = bounds, Cells = { ["0 0 0"] = {} }, CelledEnts = {} }
	include("maprepeat/sh_main.lua")
	include(SERVER and "maprepeat/sv_main.lua" or "maprepeat/cl_main.lua")
	MapRepeat.InstallHooks()
end

if SERVER then
	AddCSLuaFile("maprepeat/sh_main.lua")
	AddCSLuaFile("maprepeat/cl_main.lua")

	-- Brush keyvalues arrive before InitPostEntity, sometimes even before the
	-- info_maprepeat entity. Keep only the relevant ones until map detection.
	local pending = {}
	hook.Add("EntityKeyValue", "MR_CollectKeys", function(ent,key,value)
		if key == "ref" or key == "space" or key:match("^cell%d*$") then
			pending[#pending+1] = {ent,key,value}
		end
	end)
	hook.Add("InitPostEntity", "MR_DetectMap", function()
		hook.Remove("EntityKeyValue", "MR_CollectKeys")
		hook.Remove("InitPostEntity", "MR_DetectMap")
		for _,info in ipairs(ents.FindByClass("info_maprepeat")) do
			local bounds = info.MapRepeatBounds
			if ValidBounds(bounds) then
				LoadModule(bounds)
				for _,entry in ipairs(pending) do
					if IsValid(entry[1]) then MapRepeat.ApplyKeyValue(unpack(entry)) end
				end
				for x=-1,1 do
					for y=-1,1 do
						for z=-1,1 do MapRepeat.GenCell(x.." "..y.." "..z) end
					end
				end
				break
			end
		end
	end)

	util.AddNetworkString("maprepeat_ready")
	util.AddNetworkString("maprepeat_install")
	local sent = setmetatable({}, {__mode = "k"})
	net.Receive("maprepeat_ready", function(_,ply)
		if not MapRepeat or not IsValid(ply) or sent[ply] then return end
		sent[ply] = true
		net.Start("maprepeat_install")
			for _,key in ipairs(keys) do net.WriteFloat(MapRepeat.Sync[key]) end
		net.Send(ply)
		MapRepeat.PlayerData(ply)
	end)
else
	hook.Add("InitPostEntity", "MR_Ready", function()
		net.Start("maprepeat_ready")
		net.SendToServer()
	end)
	net.Receive("maprepeat_install", function()
		if MapRepeat then return end
		local bounds = {}
		for _,key in ipairs(keys) do bounds[key] = net.ReadFloat() end
		if ValidBounds(bounds) then LoadModule(bounds) end
	end)
end

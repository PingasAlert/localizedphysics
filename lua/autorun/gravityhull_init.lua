include("gravityhull/init.lua")

-- Experimental Infinite Maps is opt-in. Gravity Hull works without it.
local AllowMapRepeat = false
if AllowMapRepeat then include("maprepeat/init.lua") end

if SERVER then
	AddCSLuaFile("gravityhull/init.lua")
	AddCSLuaFile("autorun/gravityhull_init.lua")
	if AllowMapRepeat then AddCSLuaFile("maprepeat/init.lua") end
end

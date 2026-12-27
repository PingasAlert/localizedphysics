-- Run the optional live sampling helper with synthetic time and hook data.
local dir = arg[0]:match("^(.*[/\\])")
local output = print
for _, server in ipairs({false,true}) do
	SERVER, CLIENT = server, not server
	local time, start, tick = 0
	local results = {}
	print = function(text) results[#results + 1] = text end
	AddCSLuaFile = function() end
	function SysTime() return time end
	function IsValid(ply) return ply ~= nil end
	local function trace(a,b) return a,nil,b end
	util = {TraceLine=trace, TraceHull=trace}
	hook = {Add=function(_,_,fn) tick=fn end, Remove=function() tick=nil end}
	concommand = {Add=function(_,fn) start=fn end}
	GravHull = nil
	dofile(dir.."ghd_performance/lua/autorun/00_ghd_performance.lua")
	if server then
		start({IsAdmin=function() return false end})
		assert(not tick)
	end
	for run=1,2 do
		start()
		tick()
		for i=1,100 do
			local a,b,c = util.TraceLine(1,2)
			assert(a==1 and b==nil and c==2)
			util.TraceHull()
			time=(run-1)*10+i/10
			tick()
		end
		assert(not tick and results[1]:find("100 intervals") and results[1]:find("200 traces"))
		if run==2 then
			assert(results[2]:find(server and "1 hulls" or "1 bound occupants"))
		end
		results={}
		GravHull={SHIPS={true}, SHIPCONTENTS={true}}
	end
end
output("PASS  client and server sample windows, baseline, trace counts and repeat capture")

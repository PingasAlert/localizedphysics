-- Optional test addon. Load before Gravity Hull to count calls reaching
-- util.TraceLine / util.TraceHull, including the raw aliases captured at load.
if SERVER then AddCSLuaFile() end

local sample
local function counted(trace)
	return function(...)
		if sample then sample.traces = sample.traces + 1 end
		return trace(...)
	end
end
util.TraceLine = counted(util.TraceLine)
util.TraceHull = counted(util.TraceHull)

local event = SERVER and "Tick" or "Think"
local command = SERVER and "ghd_sample_server" or "ghd_sample_client"

local function count(t)
	local n = 0
	for _ in pairs(t or {}) do n = n + 1 end
	return n
end

local function measure()
	local now = SysTime()
	local elapsed = now - sample.start
	if not sample.last then
		-- Exclude the partial interval between the command and the first update.
		sample.start, sample.last, sample.traces = now, now, 0
		return
	end
	sample.max = math.max(sample.max, now - sample.last)
	sample.last = now
	sample.intervals = sample.intervals + 1
	if elapsed < 10 then return end
	hook.Remove(event, command)

	local gh = GravHull or {}
	print(string.format("[GHD] %s  %.2f s  %d intervals  mean %.3f ms  max %.3f ms  %d traces",
		event, elapsed, sample.intervals, elapsed * 1000 / sample.intervals, sample.max * 1000, sample.traces))
	if SERVER then
		print(string.format("[GHD] %d hulls  %d rigid copies  %d physics copies  %d failed updates",
			count(gh.SHIPS), count(gh.GHOSTS), count(gh.PHYSGHOSTS), (gh.FailedUpdates or 0) - sample.previous))
	else
		print(string.format("[GHD] %d bound panels  %d bound occupants",
			count(gh.GHOSTHULLS), count(gh.SHIPCONTENTS)))
	end
	sample = nil
end

concommand.Add(command, function(ply)
	if SERVER and IsValid(ply) and not ply:IsAdmin() then return end
	if sample then return end
	sample = { start = SysTime(), max = 0, traces = 0, intervals = 0,
		previous = GravHull and GravHull.FailedUpdates or 0 }
	hook.Add(event, command, measure)
end)

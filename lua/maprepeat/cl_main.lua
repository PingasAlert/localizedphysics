local MR = MapRepeat
local origin = "0 0 0"
local hidden = {}
local function viewCell()
	local ply = LocalPlayer()
	if not IsValid(ply) then return origin end
	local view = ply:GetViewEntity()
	local cell = IsValid(view) and MR.CelledEnts[view]
	if type(cell) ~= "string" then cell = MR.CelledEnts[ply] end
	return type(cell) == "string" and cell or origin
end

-- Screen coordinates belong to the viewer's cell. Wrapping the target into
-- its own cell would make an adjacent road appear directly under the player.
function MR.ViewPosition(pos)
	local offset = MR.CellToPos(Vector(), viewCell())
	return Vector(pos.x - offset.x, pos.y - offset.y, pos.z - offset.z)
end

local vec = FindMetaTable("Vector")
local toScreen = vec.ToScreen
MR.RealEyePos = EyePos
if toScreen then
	MR.Override(vec, "ToScreen", function(pos)
		if MapRepeat ~= MR then return toScreen(pos) end
		return toScreen(MR.ViewPosition(pos))
	end)
end
if MR.RealEyePos then
	MR.Override(_G, "EyePos", function()
		if MapRepeat ~= MR then return MR.RealEyePos() end
		return MR.CellToPos(MR.RealEyePos(), viewCell())
	end)
end

local function restore()
	for ent in pairs(hidden) do
		hidden[ent] = nil
		if IsValid(ent) then ent:SetNoDraw(false) end
	end
end
MR.OnShutdown(restore)
MR.AddHook("PostRender", "MR_Restore", restore)

-- Hull effects already render the virtual occupants. Hide only the models
-- we own for this frame and preserve models deliberately hidden by others.
local function drawable(ent)
	if not IsValid(ent) or ent:IsWorld() or GravHull.HasHullCollision(ent) then return false end
	if ent:GetRenderMode() == RENDERMODE_NONE then return false end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return false end
	return hidden[ent] or not ent:GetNoDraw()
end

local function beginScene()
	local cell = viewCell()
	MR.GenCell(cell)
	for ent in pairs(MR.CelledEnts) do
		if drawable(ent) and not MR.InCell(ent, cell) then
			hidden[ent] = true
			ent:SetNoDraw(true)
		end
	end
end

MR.AddHook("RenderScene", "SL_MRScene", function()
	restore()
	local ok, err = pcall(beginScene)
	if not ok then
		restore()
		ErrorNoHalt("Map Repeater visibility: " .. tostring(err) .. "\n")
	end
end)

local function draw(entries)
	for ent in pairs(entries) do
		if ent ~= "gen" and drawable(ent) then ent:DrawModel() end
	end
end

function MR.DrawCell(x, y, z, center)
	center = center or MR.CellToArray(viewCell())
	local cell = MR.CellKey(center[1] + x, center[2] + y, center[3] + z)
	local entries = cell and MR.GenCell(cell)
	if not entries then return end
	-- Many vertical neighbors contain only the generation marker.
	local first = next(entries)
	if not first or (first == "gen" and not next(entries, first)) then return end
	local s = MR.Sync
	local offset = Vector(x * (s.right - s.left), y * (s.bottom - s.top), z * (s.up - s.down))
	cam.Start3D(MR.RealEyePos() - offset, RenderAngles())
	local ok, err = pcall(draw, entries)
	cam.End3D()
	if not ok then ErrorNoHalt("Map Repeater draw: " .. tostring(err) .. "\n") end
end

-- One surrounding layer gives six faces, twelve edges and eight corners.
-- A small or asymmetric map cannot enlarge this loop.
MR.AddHook("PostDrawOpaqueRenderables", "SL_MRDraw", function(depthPass, skybox, sky3D)
	if depthPass or skybox or sky3D then return end
	local center = MR.CellToArray(viewCell())
	if not center then return end
	for x = -1, 1 do
		for y = -1, 1 do
			for z = -1, 1 do
				if x ~= 0 or y ~= 0 or z ~= 0 then MR.DrawCell(x, y, z, center) end
			end
		end
	end
end)

MR.AddHook("PhysgunPickup", "SL_MRPickup", function(ply, ent)
	if MR.RGen[ent] or not MR.InCell(ent, MR.CelledEnts[ply] or origin) then return false end
end)

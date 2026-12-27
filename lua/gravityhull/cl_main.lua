local GH = GravHull
-- Auto-refresh can replace the hooks before OnReloaded gets to run.
if GH.CleanupDrawing then GH.CleanupDrawing() end
GH.SHIPCONTENTS = {}
GH.GHOSTHULLS = {}

-- Only suppress the physical models for the current render pass. Leave
-- colors, render modes, positions and water materials under engine control.
local drawing = {}
local rollUntil
function GH.RestoreDrawing(data)
	if not drawing[data] then return end
	drawing[data] = nil
	for ent in pairs(data.hidden) do
		data.hidden[ent] = nil
		if IsValid(ent) then ent:SetNoDraw(false) end
	end
	data.weapon, data.driver = nil, nil
end

local function restoreAll()
	for data in pairs(drawing) do GH.RestoreDrawing(data) end
end

function GH.CleanupDrawing()
	restoreAll()
	for _, data in pairs(GH.SHIPCONTENTS) do GH.RemovePropShadow(data) end
end

function GH.AttachShipObject(ent, hull, root, other)
	local data = {S = root, G = other, hidden = {}}
	if hull then
		GH.GHOSTHULLS[ent] = data
		ent.Ghost = other
		other.Hull = ent
		return
	end
	GH.SHIPCONTENTS[ent] = data
	if ent == LocalPlayer() then rollUntil = CurTime() + 0.55 end
	local ed = EffectData()
	ed:SetEntity(ent)
	ed:SetOrigin(GH.GetUnwrappedPos(ent))
	util.Effect("player_rotate", ed)
end

function GH.DetachShipObject(ent, hull)
	local objects = hull and GH.GHOSTHULLS or GH.SHIPCONTENTS
	local data = objects[ent]
	if not data then return end
	objects[ent] = nil
	GH.RestoreDrawing(data)
	if data.shadow then GH.RemovePropShadow(data) end
	if hull then
		if IsValid(data.G) and data.G.Hull == ent then data.G.Hull = nil end
		if IsValid(ent) and ent.Ghost == data.G then ent.Ghost = nil end
	elseif ent == LocalPlayer() then
		rollUntil = CurTime() + 0.55
	end
end

local function hide(data, ent)
	if ent:GetNoDraw() or ent:GetRenderMode() == RENDERMODE_NONE then return end
	drawing[data], data.hidden[ent] = true, true
	ent:SetNoDraw(true)
	return ent
end

local function prepareModel(ent, data)
	if not IsValid(data.effect) or (ent:IsPlayer() and not ent:Alive()) then return end
	if ent == LocalPlayer() and not ent:ShouldDrawLocalPlayer() then return end
	if ent:IsWeapon() and IsValid(ent:GetOwner()) then return end
	if not hide(data, ent) then return end
	if ent.GetActiveWeapon then
		local weapon = ent:GetActiveWeapon()
		if IsValid(weapon) then data.weapon = hide(data, weapon) end
	elseif ent:IsVehicle() then
		local driver = ent:GetDriver()
		if IsValid(driver) and not GH.SHIPCONTENTS[driver] then data.driver = hide(data, driver) end
	end
end

local function prepareScene()
	for ent, data in pairs(GH.GHOSTHULLS) do
		if IsValid(ent) then hide(data, ent) end
	end
	for ent, data in pairs(GH.SHIPCONTENTS) do
		if IsValid(ent) and IsValid(data.S) and IsValid(data.G) then prepareModel(ent, data) end
		GH.UpdatePropShadow(ent, data)
	end
end

hook.Add("RenderScene", "SLShipDraw", function()
	-- A replaced scene or another renderer can skip the end of a frame.
	restoreAll()
	if not next(GH.SHIPCONTENTS) and not next(GH.GHOSTHULLS) then return end
	local ok, err = pcall(prepareScene)
	if not ok then
		GH.CleanupDrawing()
		ErrorNoHalt("Gravity Hull draw setup: " .. tostring(err) .. "\n")
	end
end)
hook.Add("PostRender", "SLShipEnd", restoreAll)
hook.Add("ShutDown", "SLShipEnd", GH.CleanupDrawing)
hook.Add("OnReloaded", "SLShipEnd", GH.CleanupDrawing)

net.Receive("sl_ship_explosion",function(um)
	local ed = EffectData()
	local pos = net.ReadVector()
	ed:SetStart(pos)
	ed:SetOrigin(pos)
	util.Effect("Explosion",ed)
	/* DECALS DON'T WORK YET
	local tr = util.RealTraceLine{ent:GetPos(), endpos = ent:GetPos() - Vector(0,0,ent:BoundingRadius()), filter = ent}
	if (tr.Hit) then
		util.Decal("Scorch",tr.HitPos+tr.HitNormal,tr.HitPos-tr.HitNormal)
	end*/
end)
------------------------------------------------------------------------------------------
-- Name: sl_antiteleport_cl
-- Desc: Clientside portion of the anti-teleport handshake
------------------------------------------------------------------------------------------
net.Receive("sl_antiteleport_cl",function(um) --recieved when the player's position is set by the server, used to avoid SetPos packet loss resulting in teleporting to the sky
	local ppos = net.ReadVector()
	if IsValid(LocalPlayer()) and LocalPlayer():GetRealPos():Distance(ppos) > 3000 then
		RunConsoleCommand("sl_antiteleport")
	end
end)
hook.Add("PlayerBindPress", "SLBindPress", function(ply, bind, pressed)
	if not pressed or not GH.SHIPCONTENTS[ply] then return end
	if bind ~= "+use" and not bind:find("^%+use[%s;]") then return end
	local weapon = ply:GetActiveWeapon()
	if ply:KeyDown(IN_ATTACK) and IsValid(weapon) and weapon:GetClass() == "weapon_physgun" then return end
	RunConsoleCommand("sl_external_use")
end)

-- Level the local player's eye roll after crossing a boundary. Advancing
-- once per Think keeps this independent of how often a camera is rendered.
hook.Add("Think", "SLLevelEyes", function()
	if not rollUntil then return end
	local ply = LocalPlayer()
	if CurTime() > rollUntil or not IsValid(ply) or not ply:Alive() or ply:InVehicle()
		or ply:GetViewEntity() ~= ply or ply:GetObserverMode() ~= OBS_MODE_NONE then
		rollUntil = nil
		return
	end
	local angles = ply:EyeAngles()
	if angles.r == 0 then
		rollUntil = nil
		return
	end
	angles.r = math.Approach(angles.r, 0, FrameTime() * 360)
	ply:SetEyeAngles(angles)
	if angles.r == 0 then rollUntil = nil end
end)

-- Resolve the entity that supplies the physical view. A seat or camera
-- outside a hull must not inherit the player's previous frame of reference.
local function viewBinding(ply)
	if not IsValid(ply) or not next(GH.SHIPCONTENTS) then return end
	local subject = ply:GetViewEntity()
	if not IsValid(subject) or subject == ply then
		subject = ply
		local mode = ply:GetObserverMode()
		if mode ~= OBS_MODE_NONE then
			if mode ~= OBS_MODE_IN_EYE and mode ~= OBS_MODE_CHASE then return end
			subject = ply:GetObserverTarget()
			if not IsValid(subject) then return end
		elseif not ply:Alive() then
			return
		end
	end
	if subject:IsPlayer() then
		local vehicle = subject:GetVehicle()
		if IsValid(vehicle) then subject = vehicle end
	end
	local data = GH.SHIPCONTENTS[subject]
	if data and IsValid(data.S) and IsValid(data.G) then return data end
end

local function transformView(data, pos, ang)
	local offset, rotation = WorldToLocal(pos, ang, data.G:GetRealPos(), data.G:GetRealAngles())
	return LocalToWorld(offset, rotation, GH.GetUnwrappedPos(data.S), data.S:GetAngles())
end

-- Change the input pose in place and defer. The engine still runs the other
-- hooks and the gamemode once, including vehicle, FOV and weapon callbacks.
local lastView
hook.Add("CalcView", "SLShipView", function(ply, pos, ang)
	lastView = nil
	local data = viewBinding(ply)
	if not data or not pos or not ang then return end
	local origin, angles = transformView(data, pos, ang)
	lastView = {data = data, frame = FrameNumber(), physical = Vector(pos), visible = origin}
	pos:Set(origin)
	ang:Set(angles)
end)

-- The pre-bob and current poses may be supplied in different frames.
-- Leave poses already near the displayed camera in that frame.
local function modelPose(data, pos, ang)
	if lastView and lastView.data == data and lastView.frame == FrameNumber()
		and pos:DistToSqr(lastView.visible) < pos:DistToSqr(lastView.physical) then return pos, ang end
	return transformView(data, pos, ang)
end

hook.Add("CalcViewModelView", "SLViewModels", function(wep, vm, oldPos, oldAng, pos, ang)
	local data = viewBinding(LocalPlayer())
	if not data or not pos or not ang then return end
	local origin, angles = modelPose(data, pos, ang)
	if oldPos and oldAng then
		local oldOrigin, oldAngles = modelPose(data, oldPos, oldAng)
		oldPos:Set(oldOrigin)
		oldAng:Set(oldAngles)
	end
	pos:Set(origin)
	ang:Set(angles)
end)

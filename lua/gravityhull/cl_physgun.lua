local GH = GravHull
local beam = Material("sprites/physgbeamb")
local glow = Material("sprites/light_glow02_add")

local function heldTarget(ply, data)
	if not IsValid(data.S) or not IsValid(data.G) or not ply:Alive() or ply:IsDormant() then return end
	local target = ply:GetNW2Entity("GHBeamTarget")
	if not IsValid(target) or GH.CollisionRoot(target) ~= data.S then return end
	local gun = ply:GetActiveWeapon()
	if IsValid(gun) and gun:GetClass() == "weapon_physgun" then return target, gun end
end

-- The native endpoint is in the physics room. Leave free beams, outside
-- pickups and other weapons alone, including during membership changes.
hook.Add("DrawPhysgunBeam", "GHPhysgunBeam", function(ply, weapon, enabled, target)
	local data = GH.SHIPCONTENTS[ply]
	if enabled and data and IsValid(target) and heldTarget(ply, data) == target then return false end
end)

local function project(data, pos)
	local visible = data.S:LocalToWorld(data.G:RealWorldToLocal(pos))
	return MapRepeat and MapRepeat.ViewPosition(visible) or visible
end

local function contact(ply, data, target)
	local offset = ply:GetNW2Vector("GHBeamOffset")
	local bone = ply:GetNW2Int("GHBeamBone", -1)
	if bone >= 0 then
		local index = target:TranslatePhysBoneToBone(bone)
		if index and index >= 0 then
			target:SetupBones()
			local matrix = target:GetBoneMatrix(index)
			if matrix then return project(data, matrix * offset) end
		end
		return project(data, target:GetRealPos())
	end
	-- Follow exactly the model used for the color pass. Collision-only
	-- copies have no visible model of their own.
	local member = GH.SHIPCONTENTS[target]
	if member and IsValid(member.shadow) then return member.shadow:RealLocalToWorld(offset) end
	return project(data, target:RealLocalToWorld(offset))
end

local function muzzle(ply, data, gun)
	if ply == LocalPlayer() and not ply:ShouldDrawLocalPlayer() then
		-- The viewmodel already uses render coordinates. Bring its tip
		-- closer along the same screen ray so nearby props can't hide it.
		local vm = ply:GetViewModel()
		local tip = IsValid(vm) and vm:GetAttachment(1)
		if tip then
			local eye = MapRepeat and MapRepeat.RealEyePos() or EyePos()
			return LerpVector(0.25, eye, tip.Pos)
		end
	else
		local tip = gun:GetAttachment(1)
		if tip then return project(data, tip.Pos) end
	end
	return project(data, ply:RealShootPos())
end

local function tint(ply)
	local v = ply:GetWeaponColor()
	return Color(v.x * 255, v.y * 255, v.z * 255)
end

-- Drawing from DrawPhysgunBeam alone misses frames when Source culls
-- the physical endpoint. Use the same world pass as the visible prop.
hook.Add("PostDrawTranslucentRenderables", "GHPhysgunBeam", function(depth, sky)
	if depth or sky or not next(GH.SHIPCONTENTS) then return end
	local beams = GetConVar("physgun_drawbeams")
	if beams and not beams:GetBool() then return end
	for ply, data in pairs(GH.SHIPCONTENTS) do
		if IsValid(ply) and ply:IsPlayer() then
			local target, gun = heldTarget(ply, data)
			if target then
				local start, hit, color = muzzle(ply, data, gun), contact(ply, data, target), tint(ply)
				render.SetMaterial(beam)
				render.DrawBeam(start, hit, 0.75, CurTime(), CurTime() + 1, color)
				render.SetMaterial(glow)
				render.DrawSprite(hit, 5, 5, color)
			end
		end
	end
end)

hook.Add("PreDrawHalos", "GHPhysgunHalo", function()
	if not next(GH.SHIPCONTENTS) then return end
	local halos = GetConVar("physgun_halo")
	if not halos or not halos:GetBool() then return end
	for ply, data in pairs(GH.SHIPCONTENTS) do
		if IsValid(ply) and ply:IsPlayer() then
			local member = GH.SHIPCONTENTS[heldTarget(ply, data)]
			if member and IsValid(member.shadow) and not member.shadow.RenderOverride then
				halo.Add({member.shadow}, tint(ply), 1, 1, 1, true, false)
			end
		end
	end
end)

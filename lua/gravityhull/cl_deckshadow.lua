local GH = GravHull
local shadows = GetConVar("r_shadows")
local down, zero = Vector(0, 0, -1), Vector()
local steps = 20
local circle = {}
for i = 0, steps do
	local a = i * math.pi * 2 / steps
	circle[i] = {math.cos(a), math.sin(a)}
end

-- Source projects ordinary studio shadows past a prop floor onto the BSP.
-- When an opaque hull panel intercepts that projection, draw a soft contact
-- shadow on the panel instead. Keep all calculations independent of the eye.
local function receiver(ent, root)
	if not IsValid(ent) or ent:GetNoDraw() or ent:IsDormant() or not ent:IsSolid()
		or ent:GetColor().a < 255 or ent:GetRenderMode() == RENDERMODE_NONE
		or ent:IsEffectActive(EF_NORECEIVESHADOW) then return false end
	local panel = GH.GHOSTHULLS[ent.Hull]
	return ent == root or (panel and panel.S == root)
end

local function radius(axis, size, angles)
	local x = axis:Dot(angles:Forward()) * size.x
	local y = axis:Dot(angles:Right()) * size.y
	local z = axis:Dot(angles:Up()) * size.z
	return math.sqrt(x*x + y*y + z*z)
end

local function project(prop, data, pos, angles)
	local root = data.S
	local shift = MapRepeat and GH.GetUnwrappedPos(root) - MapRepeat.ViewPosition(root:GetPos()) or zero
	local center = LocalToWorld(prop:OBBCenter(), angle_zero, pos + shift, angles)
	local size = (prop:OBBMaxs() - prop:OBBMins()) * 0.5
	local hit = GH.TraceLine({
		start = center, endpos = center + down * (size:Length() + 120),
		filter = function(ent) return receiver(ent, root) end
	})
	if not hit.Hit or hit.StartSolid or hit.HitWorld or not receiver(hit.Entity, root) then return end
	local panel, normal = hit.Entity, hit.HitNormal
	if normal.z < 0.5 then return end
	local panelAngles = panel:GetRealAngles()
	local u, v, w = panelAngles:Forward(), -panelAngles:Right(), panelAngles:Up()
	local lo, hi = panel:OBBMins(), panel:OBBMaxs()
	local point = panel:RealWorldToLocal(hit.HitPos)
	-- The builder may have oriented any of the panel's six faces upwards.
	-- Use the axes of that face and clip the rim at its edges.
	local xAxis, yAxis = "x", "y"
	if math.abs(normal:Dot(u)) > 0.999 then
		u, v, w = v, w, u
		xAxis, yAxis = "y", "z"
	elseif math.abs(normal:Dot(v)) > 0.999 then
		u, v, w = w, u, v
		xAxis, yAxis = "z", "x"
	elseif math.abs(normal:Dot(w)) < 0.999 then
		return
	end
	if normal:Dot(w) < 0 then
		u, v = v, u
		xAxis, yAxis = yAxis, xAxis
	end
	local gap = math.max(0, (center - hit.HitPos):Dot(normal) - radius(normal, size, angles))
	local opacity = 0.43 * prop:GetColor().a * math.max(0, 1 - gap / 120)
	if opacity < 1 then return end
	local a = radius(u, size, angles) * 1.52 + gap * 0.14
	local b = radius(v, size, angles) * 1.52 + gap * 0.14
	local origin = hit.HitPos - shift + normal * 0.12
	local left, right = lo[xAxis] - point[xAxis], hi[xAxis] - point[xAxis]
	local bottom, top = lo[yAxis] - point[yAxis], hi[yAxis] - point[yAxis]
	local function vertex(x, y)
		return origin + u * math.Clamp(x, left, right) + v * math.Clamp(y, bottom, top)
	end
	local patch = {origin = origin, alpha = math.floor(opacity), panel = panel, inner = {}, outer = {}}
	for i = 0, steps do
		local x, y = circle[i][1] * a, circle[i][2] * b
		patch.inner[i] = vertex(x * 0.57, y * 0.57)
		patch.outer[i] = vertex(x, y)
	end
	return patch
end

function GH.DeckShadow(prop, data, pos, ang, changed)
	if prop:IsEffectActive(EF_NOSHADOW) or not shadows:GetBool() then
		data.deckShadow = nil
		return false
	end
	local patch = data.deckShadow
	if changed or not patch or CurTime() >= patch.expires or (patch.panel and not receiver(patch.panel, data.S)) then
		patch = project(prop, data, pos, ang) or {}
		patch.expires = CurTime() + 0.2
		data.deckShadow = patch
	end
	return patch.panel ~= nil
end

local function vertex(p, alpha)
	mesh.Position(p)
	mesh.Color(0, 0, 0, alpha)
	mesh.AdvanceVertex()
end

hook.Add("PostDrawOpaqueRenderables", "GHDeckShadows", function(depth, sky)
	if depth or sky then return end
	for _, data in pairs(GH.SHIPCONTENTS) do
		local patch = data.deckShadow
		if patch and IsValid(patch.panel) and IsValid(data.shadow) then
			local inner, outer, alpha = patch.inner, patch.outer, patch.alpha
			render.SetColorMaterial()
			mesh.Begin(MATERIAL_TRIANGLES, steps * 3)
			for i = 1, steps do
				vertex(patch.origin, alpha)
				vertex(inner[i], alpha)
				vertex(inner[i-1], alpha)
				vertex(inner[i-1], alpha)
				vertex(inner[i], alpha)
				vertex(outer[i], 0)
				vertex(inner[i-1], alpha)
				vertex(outer[i], 0)
				vertex(outer[i-1], 0)
			end
			mesh.End()
		end
	end
end)

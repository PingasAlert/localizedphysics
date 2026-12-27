-- Render in the hidden room's frame so animated bones keep their relative
-- transforms. The physical entities themselves never move during drawing.
function EFFECT:Init(ed)
	self.Ent = ed:GetEntity()
	self.Binding = GravHull.SHIPCONTENTS[self.Ent]
	if self.Binding then self.Binding.effect = self end
end

local function active(self)
	local data = self.Binding
	return data and data.effect == self and IsValid(self.Ent)
		and GravHull.SHIPCONTENTS[self.Ent] == data and IsValid(data.S) and IsValid(data.G)
end

local function drawModel(ent, r, g, b, alpha)
	if ent == LocalPlayer() and not ent:ShouldDrawLocalPlayer() then return end
	local color = ent:GetColor()
	render.SetColorModulation(r * color.r / 255, g * color.g / 255, b * color.b / 255)
	render.SetBlend(alpha * color.a / 255)
	ent:SetupBones()
	ent:DrawModel()
	return true
end

local function drawContents(ent, data, r, g, b, alpha)
	if not drawModel(ent, r, g, b, alpha) then return end
	if IsValid(data.weapon) and ent:GetActiveWeapon() == data.weapon then
		drawModel(data.weapon, r, g, b, alpha)
	end
	if IsValid(data.driver) and ent:GetDriver() == data.driver then
		drawModel(data.driver, r, g, b, alpha)
	end
end

function EFFECT:Render()
	local ent, data = self.Ent, self.Binding
	if not active(self) or not data.hidden[ent] then return end
	-- Do not fall back to hidden-room lighting when the visible hull leaves the PVS.
	if ent:GetClass() == "prop_physics" and data.S:IsDormant() then return end
	-- Ordinary props already render in the visible room with native lighting.
	if IsValid(data.shadow) and not data.shadow.RenderOverride then return end
	if ent:IsPlayer() and not ent:Alive() then
		GravHull.RestoreDrawing(data)
		return
	end
	local eye = MapRepeat and MapRepeat.RealEyePos() or EyePos()
	local ship = MapRepeat and MapRepeat.ViewPosition(data.S:GetPos()) or GravHull.GetUnwrappedPos(data.S)
	local offset, rotation = WorldToLocal(eye, RenderAngles(), ship, data.S:GetAngles())
	local r, g, b = render.GetColorModulation()
	local alpha = render.GetBlend()
	cam.Start3D(LocalToWorld(offset, rotation, data.G:GetRealPos(), data.G:GetRealAngles()))
	local ok, err = pcall(drawContents, ent, data, r, g, b, alpha)
	cam.End3D()
	render.SetBlend(alpha)
	render.SetColorModulation(r, g, b)
	if not ok then
		GravHull.RestoreDrawing(data)
		ErrorNoHalt("Gravity Hull draw: " .. tostring(err) .. "\n")
	end
end

function EFFECT:Think()
	if not active(self) then
		if self.Binding and self.Binding.effect == self then GravHull.RestoreDrawing(self.Binding) end
		return false
	end
	local ent = self.Ent
	local data = self.Binding
	if ent:IsPlayer() and not ent:Alive() then
		GravHull.RestoreDrawing(data)
		return true
	end
	local pos = WorldToLocal(ent:GetRealPos(), angle_zero, data.G:GetRealPos(), data.G:GetRealAngles())
	local ship = MapRepeat and MapRepeat.ViewPosition(data.S:GetPos()) or GravHull.GetUnwrappedPos(data.S)
	pos = LocalToWorld(pos, angle_zero, ship, data.S:GetAngles())
	local radius = ent:BoundingRadius()
	local extent = Vector(radius, radius, radius)
	self:SetRenderBoundsWS(pos - extent, pos + extent)
	return true
end

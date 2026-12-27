local GH = GravHull

-- Give Source a renderable at the visible pose. Moving the camera alone
-- leaves both the lighting sample and the model normals in the hidden room.
-- Keep the original color pass for props with custom drawing code.
local function shadowOnly(model, flags)
	if flags and bit.band(flags, STUDIO_SHADOWDEPTHTEXTURE) ~= 0 then
		model:DrawModel(flags)
	end
end

function GH.RemovePropShadow(data)
	local model = data.shadow
	data.deckShadow = nil
	data.shadow, data.shadowGroup, data.shadowSlots, data.noShadow = nil, nil, nil, nil
	if IsValid(model) then model:Remove() end
end

local function appearance(model, prop, slots)
	local mode, material = prop:GetRenderMode(), prop:GetMaterial()
	if model:GetRenderMode() ~= mode then model:SetRenderMode(mode) end
	if model:GetMaterial() ~= material then model:SetMaterial(material) end
	local color, old = prop:GetColor(), model:GetColor()
	if old.r ~= color.r or old.g ~= color.g or old.b ~= color.b or old.a ~= color.a then
		model:SetColor(color)
	end
	for i = 0, slots - 1 do
		local sub = prop:GetSubMaterial(i)
		if model:GetSubMaterial(i) ~= sub then
			if sub == "" then model:SetSubMaterial(i, nil) else model:SetSubMaterial(i, sub) end
		end
	end
end

local function geometry(model, prop)
	local changed = false
	local scale, skin = prop:GetModelScale(), prop:GetSkin()
	if model:GetModelScale() ~= scale then
		model:SetModelScale(scale, 0)
		changed = true
	end
	if model:GetSkin() ~= skin then
		model:SetSkin(skin)
		changed = true
	end
	for i = 0, prop:GetNumBodyGroups() - 1 do
		local value = prop:GetBodygroup(i)
		if model:GetBodygroup(i) ~= value then
			model:SetBodygroup(i, value)
			changed = true
		end
	end
	return changed
end

function GH.UpdatePropShadow(prop, data)
	-- The hidden room can leave the client's PVS while the hull is still
	-- visible. Keep projecting the last known local pose in that case.
	if not data.hidden[prop] or prop:GetClass() ~= "prop_physics" or data.S:IsDormant()
		or prop:GetColor().a == 0 then
		if data.shadow then GH.RemovePropShadow(data) end
		return
	end
	local path, group = prop:GetModel(), prop:GetRenderGroup()
	local model = data.shadow
	if IsValid(model) and (model:GetModel() ~= path or data.shadowGroup ~= group) then
		GH.RemovePropShadow(data)
		model = nil
	end
	local create = not IsValid(model)
	if create then
		if not path or path == "" then return end
		model = ClientsideModel(path, group)
		if not IsValid(model) then return end
		data.shadow, data.shadowGroup = model, group
		data.shadowSlots = #prop:GetMaterials()
		model.SLIsGhost = true
	end

	model.RenderOverride = prop.RenderOverride and shadowOnly or nil
	appearance(model, prop, data.shadowSlots)
	local pos = MapRepeat and MapRepeat.ViewPosition(prop:GetPos()) or GH.GetUnwrappedPos(prop)
	local ang = prop:GetAngles()
	local changed = geometry(model, prop)
	if model:GetRealPos() ~= pos then
		model:SetRealPos(pos)
		changed = true
	end
	if model:GetRealAngles() ~= ang then
		model:SetAngles(ang)
		changed = true
	end
	local deck = GH.DeckShadow(prop, data, pos, ang, changed or create)
	local disabled = deck or prop:IsEffectActive(EF_NOSHADOW)
	if create or disabled ~= data.noShadow then
		data.noShadow = disabled
		model:DrawShadow(not disabled)
		if not disabled then model:CreateShadow() end
	elseif changed and not disabled then
		model:UpdateShadow()
	end
end

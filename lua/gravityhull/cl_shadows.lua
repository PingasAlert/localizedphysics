local GH = GravHull

-- The effect draws the original from a second camera in the hidden room.
-- Leave that color pass alone. Source needs a renderable at the visible
-- position to cast a shadow onto the actual map and hull.
local function shadowOnly(model, flags)
	if flags and bit.band(flags, STUDIO_SHADOWDEPTHTEXTURE) ~= 0 then
		model:DrawModel(flags)
	end
end

function GH.RemovePropShadow(data)
	local model = data.shadow
	data.shadow = nil
	if IsValid(model) then model:Remove() end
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
	-- Only models hidden by this render pass are drawn by player_rotate.
	if not data.hidden[prop] or prop:GetClass() ~= "prop_physics" or prop:IsDormant()
		or prop:IsEffectActive(EF_NOSHADOW) or prop:GetColor().a == 0 then
		if data.shadow then GH.RemovePropShadow(data) end
		return
	end
	local path = prop:GetModel()
	local model = data.shadow
	if IsValid(model) and model:GetModel() ~= path then
		GH.RemovePropShadow(data)
		model = nil
	end
	local create = not IsValid(model)
	if create then
		if not path or path == "" then return end
		model = ClientsideModel(path, RENDERGROUP_OPAQUE)
		if not IsValid(model) then return end
		data.shadow = model
		model.SLIsGhost = true
		model.RenderOverride = shadowOnly
	end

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
	if create then
		model:CreateShadow()
	elseif changed then
		model:UpdateShadow()
	end
end

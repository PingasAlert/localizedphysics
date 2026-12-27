ENT.Base = "base_point"
ENT.Type = "point"

function ENT:KeyValue(k,v)
	-- Map entities can load before the optional module or without it.
	self.MapRepeatBounds = self.MapRepeatBounds or {}
	self.MapRepeatBounds[string.lower(k)] = tonumber(v)
end

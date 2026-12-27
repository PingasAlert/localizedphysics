ENT.Base = "base_brush"
ENT.Type = "brush"

function ENT:KeyValue(key, value)
	self.KV = self.KV or {}
	self.KV[string.lower(key)] = value
end

function ENT:Initialize()
	local kv = self.KV or {}
	local dir = string.lower(kv.direction or "")
	if dir ~= "x" and dir ~= "y" and dir ~= "z" then return end
	self.In, self.Out = tonumber(kv["in"]), tonumber(kv["out"])
	if not self.In or not self.Out or self.In == self.Out then return end
	self.Dir = dir
	self:SetTrigger(true)
end

-- Brush callbacks run during physics. StartTouch can happen before the
-- object's center crosses the plane, so keep checking while it overlaps.
function ENT:StartTouch(ent)
	if MapRepeat and MapRepeat.QueueCrossing and self.Dir and IsValid(ent) then
		MapRepeat.QueueCrossing(self, ent)
	end
end
ENT.Touch = ENT.StartTouch

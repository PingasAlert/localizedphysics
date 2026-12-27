local GH = GravHull

-- Only membership changes touch engine flags. The physics hook reads this
-- cache without doing traces, moving objects, generating cells or networking.
local members = {}
local cells = {}
local enabledByHull = {}

local function refresh(ent)
	if not IsValid(ent) or ent:IsMarkedForDeletion() then return end
	if members[ent] or cells[ent] then
		if not ent:GetCustomCollisionCheck() then
			ent:SetCustomCollisionCheck(true)
			enabledByHull[ent] = true
		end
	elseif enabledByHull[ent] then
		ent:SetCustomCollisionCheck(false)
		enabledByHull[ent] = nil
	end
	ent:CollisionRulesChanged()
end

function GH.SetHullCollision(ent, root, isHull)
	if not ent then return end
	local old = members[ent]
	if root then
		if not IsValid(ent) or not IsValid(root) then return end
		isHull = isHull == true
		if old and old.root == root and old.isHull == isHull then return end
		members[ent] = {root = root, isHull = isHull}
	else
		if not old then return end
		members[ent] = nil
	end
	refresh(ent)
end

function GH.HasHullCollision(ent)
	return members[ent] ~= nil
end

function GH.CollisionRoot(ent)
	local member = members[ent]
	return member and member.root
end

function GH.SetCellCollision(ent, active)
	if not ent then return end
	cells[ent] = active or nil
	refresh(ent)
end

hook.Add("EntityRemoved", "GHForgetCollision", function(ent)
	members[ent], cells[ent], enabledByHull[ent] = nil, nil, nil
end)

hook.Add("ShouldCollide", "SLShipCollide", function(a, b)
	local first, second = members[a], members[b]
	if not first and not second then return end
	if a:IsWorld() or b:IsWorld() or a == GH.BulletGhost or b == GH.BulletGhost then return end
	if not first or not second or first.root ~= second.root then return false end
	-- Let the engine resolve occupants against their own floor and each other.
	if first.isHull and second.isHull then return false end
end)

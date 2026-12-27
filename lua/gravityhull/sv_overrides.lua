local GH = GravHull
local ENT = FindMetaTable("Entity")
local PHY = FindMetaTable("PhysObj")


------------------------------------------------------------------------------------------
-- Name: SetNotSolid
-- Desc: Override the SetNotSolid function; required for sbep doors to function.
------------------------------------------------------------------------------------------
if !ENT.RealNotSolid then
	ENT.RealNotSolid = ENT.SetNotSolid
end
ENT.SetNotSolid = function(self,bool)
	if GH.DebugOverride and !IsValid(self) then error("Tried to use a NULL entity!",2) end
	self.IsNotSolid = bool
	self:RealNotSolid(bool)
	if IsValid(self.Ghost) then
		self.Ghost:RealNotSolid(bool)
	end
end
------------------------------------------------------------------------------------------
-- Name: ComputeShadowControl
-- Desc: Override the ComputeShadowControl function; required for sbep lifts to function.
------------------------------------------------------------------------------------------
if !PHY.RealShadowControl then
	PHY.RealShadowControl = PHY.ComputeShadowControl
end
PHY.ComputeShadowControl = function(self,tab)
	if IsValid(self:GetEntity()) then
		local ship = self:GetEntity().InShip
		if IsValid(ship) then
			local data = GH.SHIPS[ship]
			if data and IsValid(data.MainGhost) then
				tab.pos,tab.angle = WorldToLocal(tab.pos,tab.angle,ship:GetPos(),ship:GetAngles())
				tab.pos,tab.angle = LocalToWorld(tab.pos,tab.angle,data.MainGhost:GetRealPos(),data.MainGhost:GetRealAngles())
			end
		end
	end
	self:RealShadowControl(tab)
end
------------------------------------------------------------------------------------------
-- Name: AddGhostRedirect
-- Desc: Used to quickly override a function that physghosts need to redirect.
------------------------------------------------------------------------------------------
function GH.AddGhostRedirect(name)
	local rnam = "Real"..name
	ENT[rnam] = ENT[rnam] or ENT[name]
	if GH.DebugOverride then
		ENT[name] = function(self, ...)
			if !IsValid(self) then error("Tried to use a NULL entity!",2) end
			if self.SLIsGhost and IsValid(self.SLMyGhost) then
				return self.SLMyGhost[rnam](self.SLMyGhost, ...)
			else
				return self[rnam](self, ...)
			end
		end
	else
		ENT[name] = function(self, ...)
			if self.SLIsGhost and IsValid(self.SLMyGhost) then
				return self.SLMyGhost[rnam](self.SLMyGhost, ...)
			else
				return self[rnam](self, ...)
			end
		end
	end
end

-- Resolve both kinds of copies by ownership. Never give a tool or a
-- constraint a stale copy just because the original has disappeared.
function GH.ToolTarget(ent)
	if not IsValid(ent) then return ent end
	if ent.SLIsGhost then
		local original = ent.SLMyGhost
		if IsValid(original) and GH.PHYSGHOSTS[original] == ent then return original end
		return
	end
	if ent.MyShip then
		local data = GH.SHIPS[ent.MyShip]
		local original = data and data.Ghosts[ent]
		if IsValid(original) and original.Ghost == ent then return original end
		return
	end
	return ent
end

-- Most constraint constructors start with Ent1, Ent2. These three take
-- the player first. A Keepupright has only one endpoint. No vector is an
-- endpoint: local anchors and axes must be passed through unchanged.
local playerFirst = {Hydraulic = true, Muscle = true, Winch = true}

local function involved(ent)
	return IsValid(ent) and (ent.SLIsGhost or ent.MyShip or ent.InShip)
end

local function releaseGroup(ent, moved)
	local root = ent.InShip
	if not root then return true end
	local data = GH.SHIPS[root]
	if not data or data.Closing or not IsValid(root) or not IsValid(data.MainGhost) then return false end
	for member in pairs(GH.ConstrainedEntities(ent)) do
		if member.InShip == root then
			moved[member] = root
			-- Re-entry must wait until the new constraint has joined the groups.
			GH.ShipSpit(root, member, nil, true, true, true)
			if member.InShip then return false end
		end
	end
	return not ent.InShip
end

local function construct(fn, first, pair, moved, ...)
	local args = {...}
	local a = GH.ToolTarget(args[first])
	local b = pair and GH.ToolTarget(args[first + 1])
	if not a or (pair and not b) then return false end
	args[first] = a
	if pair then
		args[first + 1] = b
		-- NoCollide disables a contact without physically joining the bodies.
		if pair ~= "NoCollide" and a.InShip ~= b.InShip then
			-- A physical link cannot span different hidden rooms. Move the
			-- connected groups together into the visible world first.
			if not releaseGroup(a, moved) or not releaseGroup(b, moved) then return false end
		end
	end
	return fn(unpack(args, 1, select("#", ...)))
end

local function finish(map, previous, moved, ok, ...)
	if map then map.PosWrap = previous end
	local success = ok and select(1, ...)
	for member, root in pairs(moved) do
		if not success and IsValid(member) and not member.InShip and GH.SHIPS[root] then
			-- Undo the frame change if the engine refused the constraint.
			local restored, err = pcall(GH.ShipEat, root, member)
			if not restored then ErrorNoHalt("GHD constraint rollback: " .. tostring(err) .. "\n") end
		elseif success then
			local proxy = GH.PHYSGHOSTS[member]
			if IsValid(proxy) and not proxy.Permanent then GH.ReleasePhysGhost(member, proxy) end
		end
	end
	if not ok then error((...), 0) end
	return ...
end

function GH.AddConstraintRedirect(name)
	local saved = "Real" .. name
	local fn = constraint[saved] or constraint[name]
	if not fn then return end
	constraint[saved] = fn
	local first = playerFirst[name] and 2 or 1
	local pair = name ~= "Keepupright" and name
	constraint[name] = function(...)
		local map = MapRepeat
		local redirect = involved(select(first, ...)) or (pair and involved(select(first + 1, ...)))
		if not redirect and not map then return fn(...) end
		local moved = {}
		local previous = map and map.PosWrap
		if map then map.PosWrap = (previous or 0) + 1 end
		-- Pass the entire protected call to finish, including nil holes and
		-- trailing values used by undo, cleanup and controller registration.
		if not redirect then return finish(map, previous, moved, pcall(fn, ...)) end
		return finish(map, previous, moved, pcall(construct, fn, first, pair, moved, ...))
	end
end

function GH.GenSimpleOverrides()
	for _,func in pairs{
	"SetColor","SetMaterial","SetNetworkedAngle","SetNetworkedBool","SetNetworkedEntity","SetNetworkedFloat","SetNetworkedInt","SetNetworkedNumber","SetNetworkedString","SetNetworkedVar",
	"SetNetworkedVarProxy","SetNetworkedVector","SetSkin","SetNWAngle","SetNWBool","SetNWEntity","SetNWFloat","SetNWString","SetNWVector",} do
		GH.AddGhostRedirect(func)
	end
	for _,func in pairs{"AdvBallsocket","Axis","Ballsocket","Elastic","Hydraulic","Keepupright","Motor","Muscle","NoCollide","Rope","Slider","Weld","Winch"} do
		GH.AddConstraintRedirect(func)
	end
end
GH.GenSimpleOverrides()

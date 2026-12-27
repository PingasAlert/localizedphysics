-- This stuff is for net messages
util.AddNetworkString("sl_ship_object")
util.AddNetworkString("sl_ship_explosion")
util.AddNetworkString("sl_antiteleport_cl")
--

local GH = GravHull -- Custom GravHull hooks

-- Contact tests, hidden-room transforms and the PVS use physical space.
-- A visible world position may be many repeat cells outside the BSP.
local function physical(ent)
	if MapRepeat then return GH.GetUnwrappedPos(ent) end
	return ent:GetPos()
end

local function bonePosition(bone)
	if MapRepeat then return bone:RealGetPos() end
	return bone:GetPos()
end

local function moveBone(bone, pos)
	if MapRepeat then return bone:RealSetPos(pos, true) end
	return bone:SetPos(pos)
end

include('sh_codetools.lua')
GH.HULLS = {} --contains all hull props, used to stop multiple designations
GH.GHOSTS = {} --contains all hull ghosts, used for garbage collection.
GH.SHIPS = {} --a list of all current ships, keyed by their master dampener
GH.Transition = {} --a list of functions to call for certain classes when they are eaten
GH.PHYSGHOSTS = {} --a list of dual-state objects inside or outside a ship
GH.ROCKETHAX = {} --a list of rockets to hax
GH.copyValues = {} --PUT VARIOUS ENTITY VARIABLES IN HERE
hook.Add("Initialize","GravhullTag",function()
	if !string.find(GetConVarString("sv_tags"),"gravhull") then -- If the server doesn't have the gravhull tag
		RunConsoleCommand("sv_tags",GetConVarString("sv_tags") .. ",gravhull") -- Add it to the server's tags
	end
end)
cvars.AddChangeCallback("ghd_debugoverrides",function() -- Debug override
	print("Gravity Hull Designator - Debug Mode Toggled\nNOTE: Use debug mode if you're getting null entity errors to see where they are coming from. This may lag.")
	GH.DebugOverride = GH.DebugOverrideCV:GetBool()
	GH.GenSimpleOverrides()
end)
function GH.ClientGhost(ent,ge,e)
	if (IsValid(ge)) then
		GH.ShipObject(ge,true,true,ent,e)
		ge:RealSetColor(Color(255,255,255,0))
		ge:RealSetMaterial("models/effects/vol_light001") -- Set the ghost's material to a hard-to-see material
	end
end
local explosive_models = kv_swap{
	"models/props_c17/oildrum001_explosive.mdl",
	"models/props_phx/mk-82.mdl",
	"models/props_phx/oildrum001_explosive.mdl",
	"models/props_phx/torpedo.mdl",
	"models/props_phx/ww2bomb.mdl",
	"models/props_phx/misc/flakshell_big.mdl",
	"models/props_phx/amraam.mdl",
	"models/props_phx/cannonball.mdl",
	"models/props_phx/ball.mdl",
	"models/props_junk/gascan001a.mdl",
	"models/props_junk/propane_tank001a.mdl",
}
hook.Add("EntityRemoved","SLBarrelFix",function(ent)
xpcall(function()
	if ent.InShip && ((ent:GetClass() == "prop_physics" && ent:Health() <= 0 && explosive_models[ent:GetModel()]) || ent:GetClass() == "npc_grenade_frag") then
		-- ^If a barrel or grenade explodes
		net.Start("sl_ship_explosion") -- Send the data to the client
			net.WriteVector(ent:GetPos())
			net.WriteVector(ent:GetRealPos())
		net.Broadcast()
	end
end,ErrorNoHalt)
end)
hook.Add("ValidHull","NoPhysbox",function(ent)
	if string.find(ent:GetClass(),"physbox") then return false end
end)
------------------------------------------------------------------------------------------
-- Name: sl_antiteleport
-- Desc: Used by the client to stop SetPos packet loss
------------------------------------------------------------------------------------------
concommand.Add("sl_antiteleport",function(p)
	if not IsValid(p) or not p.AntiTeleportPos then return end
	local pos, expires = p.AntiTeleportPos, p.GHTeleportUntil
	p.AntiTeleportPos, p.GHTeleportUntil = nil, nil
	if not expires or CurTime() > expires or not p:Alive() or p:InVehicle() then return end
	if p:GetRealPos():Distance(pos) > 3000 then p:SetRealPos(pos) end
end)
------------------------------------------------------------------------------------------
-- Name: sl_external_use
-- Desc: Sent by the client to use an object while inside a hull
------------------------------------------------------------------------------------------
local function movementParent(ent)
	local parent = ent:GetMoveParent()
	return IsValid(parent) and parent or ent:GetParent()
end

-- A parented pod moves with the chassis and has no independent InShip
-- entry. Resolve it the same way for use, entry and vehicle transfers.
local function parentHull(ent, changed)
	local seen, follows = {}, false
	while IsValid(ent) and not seen[ent] do
		seen[ent] = true
		if ent == changed then follows = true end
		if ent.InShip then return ent.InShip, follows end
		ent = movementParent(ent)
	end
	return nil, follows
end

concommand.Add("sl_external_use",function(p)
	if not IsValid(p) or not p:Alive() or p:InVehicle() or not GH.SHIPS[p.InShip] then return end
	p.GHSeatRequest = nil
	local tr = p:GetEyeTrace()
	if tr and IsValid(tr.Entity) and p:GetPos():Distance(tr.HitPos) < 140 and parentHull(tr.Entity) ~= p.InShip then
		local e, root = tr.Entity, p.InShip
		-- External use bypasses the engine's normal use trace. Give seat
		-- selectors and protection hooks their opportunity to handle it.
		if gamemode.Call("PlayerUse", p, e) == false then return end
		if not IsValid(p) or not p:Alive() or p:InVehicle() or p.InShip ~= root
			or not GH.SHIPS[root] or not IsValid(e) or parentHull(e) == root then return end
		if e:IsVehicle() then
			local request = {}
			local data = GH.SHIPS[root]
			p.GHSeatRequest = request
			timer.Simple(0.2, function()
				if not IsValid(p) or p.GHSeatRequest ~= request then return end
				p.GHSeatRequest = nil
				if not p:Alive() or p:InVehicle() or p.InShip ~= root or data.Closing or GH.SHIPS[root] ~= data
					or not IsValid(e) or not e:IsVehicle() or parentHull(e) == root or IsValid(e:GetDriver()) then return end
				local aim = p:GetEyeTrace()
				if aim and aim.Entity == e and p:GetPos():Distance(aim.HitPos) < 140 then p:EnterVehicle(e) end
			end)
		elseif e.Use then
			e:Use(p,p,1,0)
		else
			e:Fire("Use","1",0)
		end
		if IsValid(e) then sound.Play("common/wpn_select.wav",e:GetPos(),60,100) end
	end
end)
------------------------------------------------------------------------------------------
-- Name: AntiTeleport
-- Desc: Start the AntiTeleport handshake
------------------------------------------------------------------------------------------
function GH.AntiTeleport(p,ppos)
	if !p:Alive() or p:InVehicle() then return end
	p.AntiTeleportPos, p.GHTeleportUntil = ppos, CurTime() + 1
	net.Start("sl_antiteleport_cl")
	net.WriteVector(p.AntiTeleportPos)
	net.Send(p)
end
local never_eat = kv_swap{
	"physgun_beam" -- DO NOT EAT THE PHYSGUN! IT CAUSES CRASHES!
}
function GH.Transition:gmod_hoverball(old,new,oldpos,oldang)
	self.dt.TargetZ = new:LocalToWorld(old:WorldToLocal(Vector(oldpos.x,oldpos.y,self.dt.TargetZ))).z
end
function GH.Transition:rpg_missile() -- RPG's aiming is broken with hulls, override it with hax
	local ply = GH.ROCKETHAX[self] or self:GetOwner() 
	if IsValid(ply) and (ply.InShip or self.InShip) then
		GH.ROCKETHAX[self] = ply
		self:SetOwner(NULL) -- Disable the red-dot aiming
	else
		GH.ROCKETHAX[self] = nil
		self:SetOwner(ply)
	end
end
NO_VEL = 1
------------------------------------------------------------------------------------------
-- Name: ShipEat
-- Desc: Put an entity inside a ship.
------------------------------------------------------------------------------------------
function GH.ShipEat(e,p,nm)
	local data = GH.SHIPS[e]
	if not data or data.Closing or not IsValid(e) or not IsValid(data.MainGhost) then return end
	if !IsValid(p) then return end
	if p.SLIsGhost then return end
	if p:IsWorld() then return end
	if IsValid(p.InShip) then return end
	if never_eat[p:GetClass()] then return end
	local g = GH.SHIPS[e].MainGhost
	local oldpos,oldang = p:GetRealPos(),p:GetRealAngles()
	if MapRepeat then
		local cell = MapRepeat.CelledEnts[e]
		if type(cell) == "string" then MapRepeat.SetCell(p, cell) end
	end
	p.GHEntryPos, p.GHEntryAngles = oldpos, p:IsPlayer() and p:EyeAngles() or oldang
	if p:IsPlayer() then
		GH.CancelPlayerMove(p)
		p.GHGravityBefore = p:GetGravity()
		-- A multiplier of zero selects the engine default instead of zero gravity.
		p:SetGravity(data.Gravity == 0 and 0.0000001 or (data.Gravity or 100) / 100)
	end
	p.InShip = e
	data.Contents[p] = p
	GH.SetHullCollision(p, e, false)
	if nm != true then
		if p:IsPlayer() then
			if IsValid(p.GHHolding) then -- For things that you're holding with a physgun
				GH.PulseFreeze(p)
				if p.GHHolding.SLIsGhost then
					local held = p.GHHolding
					GH.EndHold(p, held)
					if not held.Permanent then GH.ReleasePhysGhost(held.SLMyGhost, held) end
				end
			end
			local ppos = g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealPos()+p:OBBCenter()))
			ppos = GH.TraceLine{start = ppos, endpos = ppos+Vector(0,0,p:OBBMaxs().z)}.HitPos-Vector(0,0,p:OBBMaxs().z)
			ppos = GH.TraceLine{start = ppos, endpos = ppos-p:OBBCenter()}.HitPos
			p:SetRealPos(ppos)
			GH.AntiTeleport(p,ppos)
			if nm == 1 then
				p:SetLocalVelocity(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealVelocity()+e:GetRealPos()))-g:GetRealPos())
			else
				p:SetLocalVelocity(g:RealLocalToWorld(e:RealWorldToLocal((p:GetRealVelocity()-e:GetRealVelocity())+e:GetRealPos()))-g:GetRealPos())
			end
			local pa = g:RealLocalToWorldAngles(e:RealWorldToLocalAngles(p:EyeAngles()))
			p:SetEyeAngles(pa)
			if IsValid(p.RocketHax) then
				GH.ROCKETHAX[p.RocketHax] = p
				p.RocketHax:SetOwner(NULL) -- Disables rocket aiming
			end
		elseif p:IsNPC() then
			p:SetRealPos(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealPos()+p:OBBCenter()))-p:OBBCenter())
			p:SetLocalVelocity(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealVelocity()+e:GetRealPos()))-g:GetRealPos())
		else
			local i
			local pv,pp,pa = {},{},{}
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if IsValid(po) then
					if nm == 1 then
						pv[i] = g:RealLocalToWorld(e:RealWorldToLocal(po:GetVelocity()+e:GetRealPos()))-g:GetRealPos()
					else
						pv[i] = g:RealLocalToWorld(e:RealWorldToLocal((po:GetVelocity()-e:GetRealVelocity())+e:GetRealPos()))-g:GetRealPos()
					end
					if (p:GetPhysicsObjectCount() > 1) then
						pp[i] = g:RealLocalToWorld(e:RealWorldToLocal(bonePosition(po)))
						pa[i] = g:RealLocalToWorldAngles(e:RealWorldToLocalAngles(po:GetAngles()))
					end
				end
			end
			p:SetRealPos(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealPos())))
			p:SetAngles(g:RealLocalToWorldAngles(e:RealWorldToLocalAngles(p:GetRealAngles())))
			if p:GetPhysicsObjectCount() > 1 then
				for i=1,p:GetPhysicsObjectCount() do
					local po = p:GetPhysicsObjectNum(i-1)
					if IsValid(po) and pp[i] then
						moveBone(po, pp[i])
						po:SetAngles(pa[i])
					end
				end
			end
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if IsValid(po) and pv[i] then
					po:SetVelocity(pv[i])
				end
			end
			local pg = GH.PHYSGHOSTS[p]
			if IsValid(p.GHHeldBy) && p.GHHeldBy.InShip != e then
				GH.PhysGhost(e,p).Expire = CurTime()+0.5
				GH.PulseFreeze(p.GHHeldBy)
			elseif IsValid(pg) && IsValid(pg.GHHeldBy) && pg.GHHeldBy.InShip == e then
				GH.PulseFreeze(pg.GHHeldBy)
				GH.ReleasePhysGhost(p,pg)
			end
		end
	end
	GH.ShipObject(p,true,false,e,g)
	GH.SyncSeats(p)
	if GH.Transition[p:GetClass()] then GH.Transition[p:GetClass()](p,e,g,oldpos,oldang) end
	hook.Call("EnterShip",nil,p,e,g,oldpos,oldang)
	return true
end
------------------------------------------------------------------------------------------
-- Name: ShipSpit
-- Desc: Remove an entity from a ship.
------------------------------------------------------------------------------------------
function GH.ShipSpit(e,p,nm,nog,nt,noTransfer)
	local data = GH.SHIPS[e]
	if not data or not IsValid(p) or p.InShip ~= e or p.SLIsGhost then return end
	local g = data.MainGhost
	if not IsValid(g) then return end
	local oldpos,oldang = p:GetRealPos(),p:GetRealAngles()
	if p:IsPlayer() then
		GH.RestorePlayer(p)
		if IsValid(p.GHHolding) and p.GHHolding.SLIsGhost then GH.EndHold(p, p.GHHolding) end
		-- The vehicle owns the driver's coordinates after entry. Moving the
		-- driver separately would apply the same ship transform twice.
		if nm ~= true and not p:InVehicle() then
			local ppos,pang = WorldToLocal(p:GetRealPos()+p:OBBCenter(), p:EyeAngles(), g:GetRealPos(), g:GetRealAngles())
			ppos,pang = LocalToWorld(ppos,pang,physical(e),e:GetAngles())
			ppos = GH.TraceLine{start = ppos, endpos = ppos+Vector(0,0,p:OBBMaxs().z)}.HitPos-Vector(0,0,p:OBBMaxs().z)
			ppos = GH.TraceLine{start = ppos, endpos = ppos-p:OBBCenter()}.HitPos
			p:SetRealPos(ppos)
			if !nt then
				GH.AntiTeleport(p,ppos)
			end
			local pvel = WorldToLocal(p:GetRealVelocity(),Angle(0,0,0),vector_origin,g:GetRealAngles())
			pvel = LocalToWorld(pvel,Angle(0,0,0),vector_origin,e:GetAngles())
			p:SetLocalVelocity(pvel+e:GetVelocity())
			p:SetEyeAngles(pang)
		end
	elseif p:IsNPC() then
		p:SetRealPos(e:RealLocalToWorld(g:RealWorldToLocal(p:GetRealPos()+p:OBBCenter()))-p:OBBCenter())
	else
		local i
		local pv,pp,pa = {},{},{}
		for i=1,p:GetPhysicsObjectCount() do
			local po = p:GetPhysicsObjectNum(i-1)
			if IsValid(po) then
				pv[i] = e:RealLocalToWorld(g:RealWorldToLocal(po:GetVelocity()+g:GetRealPos()))-e:GetRealPos()
				if (p:GetPhysicsObjectCount() > 1) then
					pp[i], pa[i] = WorldToLocal(bonePosition(po),po:GetAngles(),g:GetRealPos(),g:GetRealAngles())
					pp[i], pa[i] = LocalToWorld(pp[i], pa[i], physical(e), e:GetAngles())
				end
			end
		end
		local ppos,pang = WorldToLocal(p:GetRealPos(),p:GetRealAngles(),g:GetRealPos(),g:GetRealAngles())
		ppos,pang = LocalToWorld(ppos,pang,physical(e),e:GetAngles())
		p:SetRealPos(ppos)
		p:SetAngles(pang)
		if p:GetPhysicsObjectCount() > 1 then
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if IsValid(po) and pp[i] then
					moveBone(po, pp[i])
					po:SetAngles(pa[i])
				end
			end
		end
		for i=1,p:GetPhysicsObjectCount() do
			local po = p:GetPhysicsObjectNum(i-1)
			if IsValid(po) and pv[i] then
				po:SetVelocity(pv[i]+e:GetVelocity())
			end
		end
		if !nog then
			local pg = GH.PHYSGHOSTS[p]
			if IsValid(p.GHHeldBy) && p.GHHeldBy.InShip == e then
				p.InShip = nil
				GH.SetHullCollision(p, nil)
				GH.PhysGhost(e,p).Expire = CurTime()+0.5
				GH.PulseFreeze(p.GHHeldBy)
			elseif IsValid(pg) && IsValid(pg.GHHeldBy) && !pg.GHHeldBy.InShip then
				GH.PulseFreeze(pg.GHHeldBy)
				GH.ReleasePhysGhost(p,pg)
			end
		end
	end
	data.Contents[p] = nil
	p.InShip = nil
	p.GHEntryPos, p.GHEntryAngles = nil, nil
	GH.SetHullCollision(p, nil)
	-- A successful transfer replaces this removal in the same network queue.
	-- A rejected transfer must still clear the old membership on every client.
	GH.ShipObject(p,false,false)
	if not data.Closing and not noTransfer then
		if IsValid(e.InShip) and GH.SHIPS[e.InShip] then
			GH.ShipEat(e.InShip,p)
		else
			for ent,d in pairs(GH.SHIPS) do
				if IsValid(ent) and not d.Closing and IsValid(d.MainGhost) then
					if ent ~= e then
						ent.SLLastFind[#ent.SLLastFind+1] = p
						if GH.TryEat(ent,p,d) then break end
					end
				end
			end
		end
	end
	GH.SyncSeats(p)
	if GH.Transition[p:GetClass()] then GH.Transition[p:GetClass()](p,g,e,oldpos,oldang) end
	hook.Call("ExitShip",nil,p,e,g,oldpos,oldang)
end
local NotRagdolls = {}
function GH.IsRagdoll(p)
	if NotRagdolls[p:GetClass()] then return false end
	if p:GetPhysicsObjectCount() <= 1 then return false end
	if p:IsVehicle() then return false end
	return true
end
local dont_ghost = kv_swap{"sbep_elev_system","func_physbox"}
hook.Add("CanPhysghost","BrokenGhosts",function(ent,p)
	if dont_ghost[p:GetClass()] then return false end
end)
------------------------------------------------------------------------------------------
-- Name: PhysGhost
-- Desc: Create a Physghost for a prop.
------------------------------------------------------------------------------------------
local function setupProxy(root, prop, proxy, source, destination, creating)
	proxy:SetRealPos(destination:RealLocalToWorld(source:RealWorldToLocal(prop:GetRealPos())))
	proxy:SetAngles(destination:RealLocalToWorldAngles(source:RealWorldToLocalAngles(prop:GetRealAngles())))
	if creating then
		proxy:SetModel(prop:GetModel())
		proxy:Spawn()
	end
	if not IsValid(proxy) or proxy:IsMarkedForDeletion() or not IsValid(proxy:GetPhysicsObject()) then
		return false
	end

	prop.SLHull, proxy.SLHull = source, destination
	if IsValid(prop:GetPhysicsAttacker()) then proxy:SetPhysicsAttacker(prop:GetPhysicsAttacker()) end
	proxy:SetOwner(prop:GetOwner())
	proxy.Owner, proxy.Spawner = prop.Owner, prop.Spawner
	proxy:SetSolid(prop:GetSolid())
	proxy:SetMoveType(prop:GetMoveType())
	proxy:SetCollisionGroup(prop:GetCollisionGroup())
	proxy:SetRenderMode(RENDERMODE_NONE)
	proxy:DrawShadow(false)

	proxy:SetMaxHealth(10000)
	proxy:SetHealth(10000)
	for i = 0, math.min(prop:GetPhysicsObjectCount(), proxy:GetPhysicsObjectCount()) - 1 do
		local po, gp = prop:GetPhysicsObjectNum(i), proxy:GetPhysicsObjectNum(i)
		if IsValid(po) and IsValid(gp) then
			if prop:GetPhysicsObjectCount() > 1 then
				moveBone(gp, destination:RealLocalToWorld(source:RealWorldToLocal(bonePosition(po))))
				gp:SetAngles(destination:RealLocalToWorldAngles(source:RealWorldToLocalAngles(po:GetAngles())))
			end
			gp:SetMass(po:GetMass())
			gp:EnableGravity(false)
			gp:EnableCollisions(po:IsCollisionEnabled() and not prop.InShip)
			gp:EnableMotion(po:IsMoveable())
		end
	end

	local inside = destination ~= root
	proxy.InShip = inside and root or nil
	GH.SetHullCollision(proxy, proxy.InShip, false)
	GH.ShipObject(proxy, inside, false, root, nil)
	hook.Call("OnCreatePhysghost", nil, root, prop, proxy)
	return true
end

function GH.PhysGhost(root, prop)
	local data = GH.SHIPS[root]
	if not data or data.Closing or not IsValid(root) or not IsValid(data.MainGhost)
		or not IsValid(prop) or prop == root or prop.SLIsGhost or prop.MyShip or prop:IsPlayer() or prop:IsNPC()
		or root.MyShip or root:GetMoveType() ~= MOVETYPE_VPHYSICS or not IsValid(prop:GetPhysicsObject())
		or hook.Call("CanPhysghost", nil, root, prop) == false then return {} end

	local source, destination = root, data.MainGhost
	if prop.InShip == root then source, destination = destination, source end
	local proxy = GH.PHYSGHOSTS[prop]
	local creating = not IsValid(proxy)
	if creating then
		proxy = ents.Create(GH.IsRagdoll(prop) and "prop_ragdoll" or "prop_physics")
		if not IsValid(proxy) then return {}, "Could not allocate a moving-part copy." end
		proxy.DoNotDuplicate = true
		-- Publish ownership before Spawn so even a failed spawn can be undone.
		proxy.SLIsGhost, proxy.GHProxyRoot = true, root
		GH.PHYSGHOSTS[prop], prop.SLMyGhost, proxy.SLMyGhost = proxy, proxy, prop
	elseif proxy.GHProxyRoot ~= root then
		return {}
	end
	local ok, ready = pcall(setupProxy, root, prop, proxy, source, destination, creating)
	if not ok or not ready then
		GH.ReleasePhysGhost(prop, proxy)
		if not ok then ErrorNoHalt("GHD proxy: " .. tostring(ready) .. "\n") end
		return {}, "Could not initialize a moving-part copy."
	end
	return proxy
end

local ShipVol_MinRadius = 130
local ShipVol_Res = 30
local OBBPadding = 8
function GetCorners(p)
	local a,b,c,o = p:OBBMins(),p:OBBMaxs(),p:OBBCenter(),OBBPadding
	if math.abs(b.z-a.z) < ShipVol_MinRadius then
		return {
			Vector(a.x+o,a.y+o,c.z),
			Vector(b.x-o,a.y+o,c.z),
			Vector(b.x-o,b.y-o,c.z),
			Vector(a.x+o,b.y-o,c.z),
			Vector(b.x-o,b.y-o,c.z),
		}
	else
		return {
			a,//or(a.x,a.y,a.z),
			Vector(b.x-o,a.y+o,a.z+o),
			Vector(b.x-o,b.y-o,a.z+o),
			Vector(a.x+o,b.y-o,a.z+o),
			Vector(b.x-o,b.y-o,a.z+o),
			Vector(b.x-o,a.y+o,b.z-o),
			Vector(b.x-o,b.y-o,b.z-o),
			Vector(a.x+o,b.y-o,b.z-o),
			Vector(b.x-o,b.y-o,b.z-o),
			b,//or(b.x,b.y,b.z),
		}
	end
end
------------------------------------------------------------------------------------------
-- Name: EntInShip
-- Desc: Check if the entity is in the ship by performing several PointInShip calls
------------------------------------------------------------------------------------------
function GH.EntInShip(e,p,_ie)
	local data = GH.SHIPS[e]
	local ie = _ie or e
	if !(IsValid(e) and data and IsValid(p)) then return end
	local obc = LocalToWorld(p:OBBCenter(),Angle(0,0,0),vector_origin,p:GetRealAngles())
	local out = false
	if p.InShip == e then
		out = GH.PointInShip(e,data.MainGhost:RealWorldToLocal(p:GetRealPos()+obc))
	else
		out = GH.PointInShip(e,ie:RealWorldToLocal(p:GetRealPos()+obc))
	end
	if out and !GH.IsRagdoll(p) and p:BoundingRadius() > ShipVol_MinRadius then
		p.SLCorners = p.SLCorners or GetCorners(p)
		for _,v in pairs(p.SLCorners) do
			local pos,ang = LocalToWorld(v,Angle(0,0,0),vector_origin,p:GetRealAngles())
			if p.InShip == e then
				out = GH.PointInShip(e,data.MainGhost:RealWorldToLocal(p:GetRealPos()+pos))
			else
				out = GH.PointInShip(e,ie:RealWorldToLocal(p:GetRealPos()+pos))
			end
			if !out then break end
		end
	end
	return out
end
------------------------------------------------------------------------------------------
-- Name: PointInShip
-- Desc: Determine if a point is inside a ship, uses traces and a volume map
------------------------------------------------------------------------------------------
function GH.PointInShip(e,iv)
	local data = GH.SHIPS[e]
	if not IsValid(e) or not data or not IsValid(data.MainGhost) then return end
	local mg = data.MainGhost
	local v = iv - mg:OBBCenter()
	local lv = Vector(math.Round(v.x/ShipVol_Res),math.Round(v.y/ShipVol_Res),math.Round(v.z/ShipVol_Res))
	local key = lv.x .. ' ' .. lv.y .. ' ' .. lv.z
	if (data.Volume[key] == nil) then
		local wv = mg:RealLocalToWorld(mg:OBBCenter()+(lv*ShipVol_Res))
		local filt = {}
		table.Add(filt,data.Contents)
		table.Add(filt,GH.PHYSGHOSTS)
		local floortr = GH.TraceLine{start = wv, endpos = wv-Vector(0,0,data.Radius*2), filter = filt}
		if data.Ghosts[floortr.Entity] then -- FLOOR
			if floortr.HitPos:Distance(floortr.StartPos) > data.FloorDist then
				local otherdirs = {
					Vector(0,0,data.Radius*2), --up
					Vector(-data.Radius*2,0,0), --left
					Vector(data.Radius*2,0,0), --right
					Vector(0,-data.Radius*2,0), --back
					Vector(0,data.Radius*2,0) -- forward
				}
				for _,od in pairs(otherdirs) do
					if data.Ghosts[GH.TraceLine({start = wv, endpos = wv+od, filter = filt}).Entity] then -- WALL OR CEILING = YEP
						data.Volume[key] = true
						return true
					end
				end
			else
				data.Volume[key] = true
				return true
			end
		end
		data.Volume[key] = false
		return false
	else
		return data.Volume[key]
	end
end
------------------------------------------------------------------------------------------
-- Name: GetExteriorEyeTrace
-- Desc: Determine what a player would be looking at were they not in a ship
------------------------------------------------------------------------------------------
function GH.GetExteriorEyeTrace(p)
	if !p:IsPlayer() then return {} end
	if !(IsValid(p.InShip) and GH.SHIPS[p.InShip]) then return p:RealEyeTrace() end
	local ship = p.InShip
	local ghost = GH.SHIPS[ship].MainGhost
	--do the actual trace now
	if !(IsValid(ghost) && IsValid(ship)) then return {} end
	local eye = MapRepeat and p:RealEyePos() or p:EyePos()
	local strt = ship:RealLocalToWorld(ghost:RealWorldToLocal(eye))
	local endp = ship:RealLocalToWorld(ghost:RealWorldToLocal(eye+p:RealAimVector()*4096))
	if MapRepeat then
		local cell = MapRepeat.CelledEnts[ship]
		strt, endp = MapRepeat.CellToPos(strt, cell), MapRepeat.CellToPos(endp, cell)
	end
	return util.TraceLine{start = strt, endpos = endp, filter = p}
end
------------------------------------------------------------------------------------------
-- Name: GetInteriorEyeTrace
-- Desc: Determine what a player would be looking at were they in a ship
------------------------------------------------------------------------------------------
function GH.GetInteriorEyeTrace(e,p)
	if !(IsValid(e) and GH.SHIPS[e] and p:IsPlayer()) then return {} end
	local ghost = GH.SHIPS[e].MainGhost
	--do the actual trace now
	if !(IsValid(ghost) && IsValid(e)) then return {} end
	local strt = MapRepeat and p:RealEyePos() or p:EyePos()
	local endp = strt+p:RealAimVector()*4096
	if p.InShip != e then 
		strt = WorldToLocal(strt,Angle(0,0,0),physical(e),e:GetAngles())
		strt = ghost:RealLocalToWorld(strt)
		endp = WorldToLocal(endp,Angle(0,0,0),physical(e),e:GetAngles())
		endp = ghost:RealLocalToWorld(endp)
	end
	return GH.TraceLine{start = strt, endpos = endp, filter = p}
end
-- An invalid object should cost one update, not the rest of the server tick.
-- Keep the count after the affected hull has gone and rate-limit console noise.
GH.FailedUpdates = 0
local function reportFailure(data, stage, err)
	local stats = data or GH
	GH.FailedUpdates = GH.FailedUpdates + 1
	if data then data.FailedUpdates = (data.FailedUpdates or 0) + 1 end
	stats.LastFailure = stage .. ": " .. tostring(err)
	if not stats.NextReport or CurTime() >= stats.NextReport then
		stats.NextReport = CurTime() + 5
		ErrorNoHalt("Gravity Hull update " .. stats.LastFailure .. "\n")
	end
end

local function runUpdate(data, stage, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then reportFailure(data, stage, err) end
end

local function extendVisibility(view, anchor, position, root, data)
	if not IsValid(root) or not IsValid(data.MainGhost) then return end
	-- TestPVS uses the entity's physical location. For an occupant, test
	-- from the visible ship as well as checking the viewer's virtual position.
	local visible = anchor:TestPVS(root)
	if view.InShip ~= root and not visible
		and position:DistToSqr(root:RealLocalToWorld(data.Center)) > (data.Radius + 512)^2 then return end
	AddOriginToPVS(data.MainGhost:GetRealPos())
	if not visible or anchor ~= view or root:WaterLevel() > 1 then AddOriginToPVS(physical(root)) end
end

hook.Add("SetupPlayerVisibility", "SLShipVis", function(ply, viewEntity)
	if not next(GH.SHIPS) then return end
	local view = IsValid(viewEntity) and viewEntity or ply
	local anchor = IsValid(view.InShip) and view.InShip or view
	local position = physical(view)
	if anchor ~= view then AddOriginToPVS(position) end
	for root, data in pairs(GH.SHIPS) do
		runUpdate(data, "visibility", extendVisibility, view, anchor, position, root, data)
	end
end)
-- Only our guided RPGs need owner credit while their engine owner is cleared.
-- Other addons may use Attacker or Inflictor fields for unrelated purposes.
hook.Add("EntityTakeDamage","SLInflictorFix",function(_, dmg)
	if not next(GH.ROCKETHAX) then return end
	local owner = GH.ROCKETHAX[dmg:GetInflictor()]
	if IsValid(owner) then dmg:SetAttacker(owner) end
end)
local nexttick = 0
local numticks = 0
local ignore_in_contraption = kv_swap{
	"gmod_thruster","gmod_hoverball","gmod_turret"
}
------------------------------------------------------------------------------------------
-- Name: ShouldEat
-- Desc: return whether an entity is even a cantidate for being put in a ship the normal way.
------------------------------------------------------------------------------------------
function GH.ShouldEat(ent,p,data)
	return !(!IsValid(p) or IsValid(p.InShip) or IsValid(p.MyShip) or data.Hull[p] or data.Welds[p] or p:IsWorld() or p.SLIsGhost or (data.LastTick and data.LastTick[p] == numticks) or
			p:GetMoveType() == MOVETYPE_NONE or !p:GetPhysicsObject():IsValid() or p:GetPhysicsObject():IsAsleep() or !p:GetPhysicsObject():IsMoveable() or IsValid(p:GetParent()) or
			(p:IsPlayer() and (not p:Alive() or p:InVehicle())))
end
------------------------------------------------------------------------------------------
-- Name: TryEat
-- Desc: Eat an object into a ship if it's inside the hull boundaries.
------------------------------------------------------------------------------------------
function GH.TryEat(ent,p,data)
	local out = false
	if not IsValid(p) or p:IsMarkedForDeletion() then return false end
	if MapRepeat and !MapRepeat.SameCell(ent,p) then return false end
	data.LastTick = data.LastTick or setmetatable({}, {__mode = "k"})
	if GH.ShouldEat(ent,p,data) then
		if p:IsConstrained() then --ENTIRE CONTRAPTIONS MUST BE MOVED ALL AT ONCE
			local pcon = GH.ConstrainedEntities(p)
			local doit = true
			local isship = false
			for _,con in pairs(pcon) do
				data.LastTick[con] = numticks
				if con==ent or (doit and !ignore_in_contraption[con:GetClass()] and !GH.EntInShip(ent,con)) then 
					doit = false
				end
			end
			if doit then
				for _,con in pairs(pcon) do
					if GH.ShipEat(ent,con) then out = true end
				end
			end
		elseif GH.EntInShip(ent,p) then --If the ent is physically in the ship
			out = GH.ShipEat(ent,p) == true
		end
		data.LastTick[p] = numticks
	end
	return out
end
------------------------------------------------------------------------------------------
-- Name: TrySpit
-- Desc: Spit an object out of a ship if it's not inside the hull boundaries.
------------------------------------------------------------------------------------------
function GH.TrySpit(k,ent,p,data)
	if IsValid(p) and p.InShip == ent and !p.SLIsGhost then
		if p:IsPlayer() and !p:Alive() then
			GH.ShipSpit(ent,p,nil,true,true,true)
		elseif p:IsPlayer() and p:InVehicle() then
			return
		elseif !p:GetPhysicsObject():IsValid() or (!p:GetPhysicsObject():IsAsleep() and p:GetPhysicsObject():IsMoveable()) and p.SLLastInTick != numticks then --either doesn't have a physobj or its physobj is awake and unfrozen
			if p:IsConstrained() then --ENTIRE CONTRAPTIONS MUST BE MOVED ALL AT ONCE
				local pcon = GH.ConstrainedEntities(p)
				local doit = false
				local isship = false
				for _,con in pairs(pcon) do
					con.SLLastInTick = numticks
					if con.MyShip then isship = true end
					if !isship and !doit and !ignore_in_contraption[con:GetClass()] and !GH.EntInShip(ent,con) then --something is sticking out
						doit = true
					end
				end
				if doit and !isship then
					for _,con in pairs(pcon) do
						GH.ShipSpit(ent,con) --all at once.
					end
				end
			elseif !GH.EntInShip(ent,p) then
				GH.ShipSpit(ent,p)
			end
		end
		p.SLLastInTick = numticks
	end
end
------------------------------------------------------------------------------------------
-- Name: PhysGhostTick
-- Desc: Process a physghost pair.
------------------------------------------------------------------------------------------
local function rotateVelocity(velocity, from, to)
	local relative = WorldToLocal(velocity, angle_zero, vector_origin, from:GetRealAngles())
	local result = LocalToWorld(relative, angle_zero, vector_origin, to:GetRealAngles())
	return result
end

-- The original owns the mass, motion and collision flags. A confirmed hold
-- can drive one movable bone through the copy, never the rest of a ragdoll.
function GH.PhysGhostTick(prop, proxy)
	if not IsValid(prop) or not IsValid(proxy) or not GH.SHIPS[proxy.GHProxyRoot] then
		GH.ReleasePhysGhost(prop, proxy)
		return
	end
	local holder = proxy.GHHeldBy
	local held = IsValid(holder) and holder.GHHolding == proxy and holder.InShip == proxy.InShip
	if not held and not proxy.Permanent and proxy.Expire and CurTime() > proxy.Expire then
		GH.ReleasePhysGhost(prop, proxy)
		return
	end
	local source, destination = prop.SLHull, proxy.SLHull
	local root = proxy.GHProxyRoot
	-- A transient eye copy can outlive a crossing, even with no holder.
	-- Discard the old transform before it can be applied a second time.
	if not IsValid(source) or not IsValid(destination) or (prop.InShip and prop.InShip ~= root)
		or (prop.InShip == root) ~= (destination == root) then
		GH.ReleasePhysGhost(prop, proxy)
		return
	end
	if held then proxy.Expire = CurTime() + 0.5 end

	for i = 0, math.min(prop:GetPhysicsObjectCount(), proxy:GetPhysicsObjectCount()) - 1 do
		local po, gp = prop:GetPhysicsObjectNum(i), proxy:GetPhysicsObjectNum(i)
		if IsValid(po) and IsValid(gp) then
			local driving = held and proxy.GHHeldBone == i and po:IsMoveable() and gp:IsMoveable()
			local collide = po:IsCollisionEnabled() and (not prop.InShip or driving)
			if gp:IsCollisionEnabled() ~= collide then gp:EnableCollisions(collide) end
			if gp:GetMass() ~= po:GetMass() then gp:SetMass(po:GetMass()) end
			if driving then
				local goal = source:RealLocalToWorld(destination:RealWorldToLocal(bonePosition(gp)))
				local velocity = rotateVelocity(gp:GetVelocity(), destination, source)
				po:SetVelocity(goal - bonePosition(po) + velocity)
				po:AddAngleVelocity(gp:GetAngleVelocity() - po:GetAngleVelocity())
			else
				if gp:IsMoveable() ~= po:IsMoveable() then
					gp:EnableMotion(po:IsMoveable())
				end
				local pos = destination:RealLocalToWorld(source:RealWorldToLocal(bonePosition(po)))
				local ang = destination:RealLocalToWorldAngles(source:RealWorldToLocalAngles(po:GetAngles()))
				if bonePosition(gp):DistToSqr(pos) > 0.0001 then moveBone(gp, pos) end
				if gp:GetAngles() ~= ang then gp:SetAngles(ang) end
				if po:IsAsleep() then
					if not gp:IsAsleep() then gp:Sleep() end
				elseif gp:IsMoveable() then
					gp:SetVelocity(rotateVelocity(po:GetVelocity(), source, destination))
					gp:AddAngleVelocity(po:GetAngleVelocity() - gp:GetAngleVelocity())
				end
			end
		end
	end
end
------------------------------------------------------------------------------------------
-- Name: PlayerEyeGhosts
-- Desc: Summons physghosts for any illusionary object the player is looking at.
------------------------------------------------------------------------------------------
local function eyeCopy(root, prop)
	if not IsValid(prop) or prop.MyShip or prop:IsWorld()
		or prop:IsPlayer() or prop:IsNPC() or prop:IsWeapon() then return end
	if prop.SLIsGhost then return end
	local proxy = GH.PHYSGHOSTS[prop]
	if not IsValid(proxy) then proxy = GH.PhysGhost(root, prop) end
	if IsValid(proxy) and proxy.GHProxyRoot == root then proxy.Expire = CurTime() + 0.5 end
end

-- A horizontal ray through cargo on an open floor need not hit the floor.
-- Clip to the first visible obstruction, then test only occupied rooms along
-- that segment. Include the open-floor allowance and overhanging props.
local function outsideTarget(p, direction)
	local start = p:GetShootPos()
	-- A copy may still be alive behind another occupant. Only physical
	-- exterior obstacles shorten the ray. Choose among originals below.
	local sight = util.TraceLine({
		start = start, endpos = start + (direction or p:GetAimVector()) * 4096,
		filter = function(ent)
			return ent ~= p and not ent.SLIsGhost and not ent.MyShip and not ent.InShip
		end
	})
	if sight.StartSolid or sight.HitPos == start then return end
	local delta = sight.HitPos - start
	local nearest, target, ship = 1
	for root, data in pairs(GH.SHIPS) do
		local ghost = data.MainGhost
		if not data.Closing and next(data.Contents) and IsValid(root) and IsValid(ghost)
			and (not MapRepeat or MapRepeat.SameCell(p, root)) then
			local first, last = util.IntersectRayWithSphere(start, delta, root:LocalToWorld(data.Center),
				data.Radius + data.FloorDist + ShipVol_MinRadius)
			if first and first < nearest and last > 0 then
				first, last = math.max(0, first), math.min(last, nearest)
				-- Physical BSP at the hidden location is unrelated to the
				-- visible line of sight. The room's own walls still occlude.
				local tr = GH.TraceLine({
					start = ghost:RealLocalToWorld(root:WorldToLocal(start + delta * first)),
					endpos = ghost:RealLocalToWorld(root:WorldToLocal(start + delta * last)),
					ignoreworld = true,
					filter = function(ent) return ent.MyShip == root or ent.InShip == root end
				})
				local hit = tr.Entity
				if IsValid(hit) and hit.InShip == root and data.Contents[hit] then
					nearest = first + (last - first) * tr.Fraction
					target, ship = hit, root
				end
			end
		end
	end
	return target, ship
end

function GH.PlayerEyeGhosts(p, direction)
	local root = p.InShip
	if not IsValid(root) then
		local target, ship = outsideTarget(p, direction)
		if target then eyeCopy(ship, target) end
		return
	end
	local data = GH.SHIPS[root]
	if not data or data.Closing then return end
	local sight = GH.GetExteriorEyeTrace(p)
	local e = sight.Entity
	local inside = GH.GetInteriorEyeTrace(root, p)
	if IsValid(inside.Entity) and (inside.Fraction or 1) <= (sight.Fraction or 1) then
		-- The physgun already operates on this side of the boundary.
		local copy = inside.Entity
		if copy.SLIsGhost and copy.GHProxyRoot == root then copy.Expire = CurTime() + 0.5 end
	elseif IsValid(e) and not e.InShip and not data.Welds[e] and not data.Hull[e] then
		eyeCopy(root, e)
	end
end

-- A turn and a click can arrive in one command between two Think calls.
-- Prepare the target before the native weapon processes that command.
hook.Add("SetupMove", "GHPreparePickup", function(ply, mv, cmd)
	if not next(GH.SHIPS) or not cmd:KeyDown(IN_ATTACK) or IsValid(ply.GHHolding) or not ply:Alive() then return end
	local weapon = ply:GetActiveWeapon()
	if IsValid(weapon) and weapon:GetClass() == "weapon_physgun" then
		runUpdate(GH.SHIPS[ply.InShip], "physgun aim", GH.PlayerEyeGhosts, ply, cmd:GetViewAngles():Forward())
	end
end)
------------------------------------------------------------------------------------------
-- Name: RocketFly
-- Desc: Manually sets the velocities of rpg_missiles so they obey external aim.
------------------------------------------------------------------------------------------
function GH.RocketFly(r,p)
	if !(IsValid(r) and IsValid(p)) then GH.ROCKETHAX[r] = nil; return end
	local tr = util.TraceLine{start = p:GetShootPos(), endpos = p:GetShootPos() + p:GetAimVector()*16384, filter = {r,p}}
	local dst = tr.HitPos - tr.HitNormal
	if r.InShip and GH.SHIPS[r.InShip] then
		dst = GH.SHIPS[r.InShip].MainGhost:LocalToWorld(r.InShip:WorldToLocal(dst))
	end
	local nrm = (dst - r:GetRealPos()):GetNormalized()
	local ang = r:GetRealAngles()
	local nang = nrm:Angle()
	ang.p = math.ApproachAngle(ang.p,nang.p,(nang.p-ang.p)/8)
	ang.y = math.ApproachAngle(ang.y,nang.y,(nang.y-ang.y)/8)
	ang.r = math.ApproachAngle(ang.r,nang.r,(nang.r-ang.r)/8)
	r:SetAngles(ang)
	r:SetVelocity(r:GetForward()*1500-r:GetVelocity())
end
------------------------------------------------------------------------------------------
-- Name: SLShipTick
-- Desc: Think hook that handles hulls and physghosts
------------------------------------------------------------------------------------------
local function updateShip(root, data)
	if data.Closing or not data.MainGhost then return end
	if not IsValid(root) or not IsValid(data.MainGhost) then
		GH.UnHull(root)
		return
	end
	data.LastOrigin, data.LastAngles = root:GetRealPos(), root:GetRealAngles()
	data.LastGhostOrigin, data.LastGhostAngles = data.MainGhost:GetRealPos(), data.MainGhost:GetRealAngles()
	if data.NeedsRebuild or (numticks % 6 == 3 and GH.HullChanged(root, data)) then
		local ok, reason = GH.UpdateHull(root)
		if not ok then reportFailure(data, "rebuild", reason) return end
	end
	if data.RefreshNearby or numticks % 6 == 0 then
		root.SLLastFind = ents.RealFindInSphere(root:RealLocalToWorld(data.Center), data.Radius + 300)
		data.RefreshNearby = nil
	end
	for _, obj in ipairs(root.SLLastFind) do
		if data.Closing then return end
		runUpdate(data, "entry", GH.TryEat, root, obj, data)
	end
	for k, obj in pairs(data.Contents) do
		if data.Closing then return end
		runUpdate(data, "exit", GH.TrySpit, k, root, obj, data)
	end
end

hook.Add("Think", "SLShipTick", function()
	local active = next(GH.SHIPS)
	if not active and not next(GH.PHYSGHOSTS) and not next(GH.ROCKETHAX) then return end
	if active then
		for _, ply in ipairs(player.GetAll()) do
			if ply:Alive() then runUpdate(GH.SHIPS[ply.InShip], "eye trace", GH.PlayerEyeGhosts, ply) end
		end
	end
	for prop, proxy in pairs(GH.PHYSGHOSTS) do
		local data = IsValid(proxy) and GH.SHIPS[proxy.GHProxyRoot] or nil
		runUpdate(data, "physics copy", GH.PhysGhostTick, prop, proxy)
	end
	for rocket, owner in pairs(GH.ROCKETHAX) do
		runUpdate(nil, "rocket", GH.RocketFly, rocket, owner)
	end
	if not active or CurTime() < nexttick then return end
	numticks = numticks + 1
	nexttick = CurTime() + 0.2
	for root, data in pairs(GH.SHIPS) do
		runUpdate(data, "hull", updateShip, root, data)
	end
end)
------------------------------------------------------------------------------------------
-- Name: SLSpawn
-- Desc: Hook for created entities to automatically place them in the right hull/cell
------------------------------------------------------------------------------------------
local function SLSpawn(ent)
xpcall(function()
	if !IsValid(ent) then return end
	if ent.SLIsGhost or ent.MyShip or ent:IsMarkedForDeletion() or GH.HULLS[ent] then return end
	local ply = ent:GetOwner()
	if !IsValid(ply) then ply = ent:GetPhysicsAttacker() end
	if !IsValid(ply) then ply = ent.Owner or ent.Spawner end
	if !IsValid(ply) then ply = ((ent.Constraints||{})[1]||{}).Ent2 end --extremely hacky way to find prop spawner parent
	if !IsValid(ply) then ply = (((ent.OnDieFunctions||{}).GetCountUpdate||{}).Args||{})[1] end --extremely hacky way to find out who spawned this
	if ent:GetClass() == "rpg_missile" and IsValid(ply) then
		ply.RocketHax = ent
	end
	if MapRepeat then MapRepeat.AssignSpawn(ent, ply) end
	if ent:IsVehicle() and IsValid(movementParent(ent)) then return end
	if IsValid(ply) and GH.SHIPS[ply.InShip or ply.MyShip] then
		local ship = (ply.InShip or ply.MyShip)
		if not IsValid(GH.SHIPS[ship].MainGhost) then return end
		if GH.EntInShip(ship,ent) then
			local ea = ent:GetAngles()
			GH.ShipEat(ship,ent,NO_VEL)
			if ent:GetClass() == "prop_physics" then
				ent:SetAngles(ea)
			end
		elseif IsValid(ent:GetOwner()) then
			GH.ShipEat(ship,ent,true)
		end
	end
end,ErrorNoHalt)
end
hook.Add("OnEntityCreated","SLSpawn",function(ent)
	if not next(GH.SHIPS) and not MapRepeat then return end
	-- Wait until the entity has a model and physics. This also avoids changing
	-- collision rules from creation callbacks during physics simulation.
	timer.Simple(0, function()
		if next(GH.SHIPS) or MapRepeat then SLSpawn(ent) end
	end)
end)
------------------------------------------------------------------------------------------
-- Vehicle Hooks
-- Desc: Hook vehicles and provide needed functionality
------------------------------------------------------------------------------------------
-- Permission checks can fail. Change membership only after a seat change
-- succeeds, or when the occupied seat itself crosses a hull boundary.
local function syncOccupant(ply, root)
	GH.CancelPlayerMove(ply)
	if ply.InShip == root then return end
	if ply.InShip then GH.ShipSpit(ply.InShip, ply, true, true, true, true) end
	if root and ply:Alive() then GH.ShipEat(root, ply, true) end
end

function GH.SyncDriver(ply, car)
	if not IsValid(ply) or not ply:IsPlayer() or not IsValid(car) then return end
	syncOccupant(ply, parentHull(car))
end

function GH.SyncSeats(ent)
	if not IsValid(ent) or ent:IsPlayer() or (not ent:IsVehicle() and #ent:GetChildren() == 0) then return end
	-- Include non-driver roles and nested passenger seats. Only walk occupied
	-- seats when a vehicle or parent enters or leaves, never every tick.
	for _, ply in ipairs(player.GetAll()) do
		local seat = ply:GetVehicle()
		if IsValid(seat) then
			local root, follows = parentHull(seat, ent)
			if follows then syncOccupant(ply, root) end
		end
	end
end
hook.Add("PlayerEnteredVehicle", "SLVehicleEnterFix", GH.SyncDriver)
hook.Add("PlayerLeaveVehicle", "SLVehicleFix", function(ply, car)
	if not IsValid(ply) then return end
	-- A switch can enter the new seat before this hook runs for the old one.
	local current = ply:GetVehicle()
	GH.SyncDriver(ply, IsValid(current) and current or car)
end)
------------------------------------------------------------------------------------------
-- Name: SLDeath
-- Desc: Remove dead players from ships
------------------------------------------------------------------------------------------
hook.Add("PlayerDeath","SLDeath",function(ply)
	GH.CancelPlayerMove(ply)
	GH.EndHold(ply, ply.GHHolding)
	local root = ply.InShip
	if not root then return end
	timer.Simple(0, function()
		if IsValid(ply) and ply.InShip == root and GH.SHIPS[root] and not ply:Alive() then GH.ShipSpit(root, ply, nil, true, true, true) end
	end)
end)
------------------------------------------------------------------------------------------
-- Physgun/Collision Hooks
-- Desc: Hook the physgun and collision and provide needed functionality
------------------------------------------------------------------------------------------
local frozen = setmetatable({}, {__mode = "kv"})

local function originalBone(proxy, phys)
	if not IsValid(proxy) or not proxy.SLIsGhost or not IsValid(phys) then return end
	local prop = proxy.SLMyGhost
	if not IsValid(prop) or GH.PHYSGHOSTS[prop] ~= proxy then return end
	for i = 0, math.min(proxy:GetPhysicsObjectCount(), prop:GetPhysicsObjectCount()) - 1 do
		if proxy:GetPhysicsObjectNum(i) == phys then
			local original = prop:GetPhysicsObjectNum(i)
			if IsValid(original) then return prop, original end
		end
	end
end

-- Use successful freeze and unfreeze notifications. Let Sandbox and prop
-- protection decide on the original, including its own frozen-object list.
hook.Add("PlayerFrozeObject", "PhysGhostFreeze", function(ply, proxy, phys)
	if not IsValid(phys) then return end
	frozen[phys] = nil
	local prop, original = originalBone(proxy, phys)
	if not prop or phys:IsMoveable() or not original:IsMoveable() or prop:GetUnFreezable() then return end
	gamemode.Call("OnPhysgunFreeze", ply:GetActiveWeapon(), original, prop, ply)
	if IsValid(original) and not original:IsMoveable() then frozen[original] = ply end
end)

hook.Add("PlayerUnfrozeObject", "PhysGhostUnfreeze", function(ply, proxy, phys)
	if not IsValid(phys) then return end
	frozen[phys] = nil
	local prop, original = originalBone(proxy, phys)
	if not prop or not phys:IsMoveable() or original:IsMoveable() or prop:GetUnFreezable() then return end
	if not gamemode.Call("CanPlayerUnfreeze", ply, prop, original) then return end
	original:EnableMotion(true)
	original:Wake()
	gamemode.Call("PlayerUnfrozeObject", ply, prop, original)
end)

local checkingPlayer, checkingProp
hook.Add("PhysgunPickup", "NoGrab", function(ply, ent)
	if not IsValid(ent) or not IsValid(ply) then return end
	if ent.MyShip and GH.SHIPS[ent.MyShip] then return false end
	if ply == checkingPlayer and ent == checkingProp then return end
	if ply.InShip ~= ent.InShip or (ply.InShip and not IsValid(ply.InShip)) then return false end
	if not ent.SLIsGhost then return end
	local original = ent.SLMyGhost
	if not IsValid(original) or GH.PHYSGHOSTS[original] ~= ent or checkingPlayer then return false end
	-- An old or shared copy can outlive its line of sight. Recheck before
	-- handing the original to Sandbox and the owner's permission hooks.
	if not ply.InShip and outsideTarget(ply) ~= original then return false end
	checkingPlayer, checkingProp = ply, original
	local ok, allowed = pcall(gamemode.Call, "PhysgunPickup", ply, original)
	checkingPlayer, checkingProp = nil, nil
	if not ok then reportFailure(GH.SHIPS[ent.GHProxyRoot], "pickup", allowed) end
	if not ok or not allowed then return false end
end)
hook.Add("OnPhysgunPickup", "GHBeginHold", function(ply, ent)
	if not IsValid(ply) or not IsValid(ent) then return end
	if ply.GHHolding then GH.EndHold(ply, ply.GHHolding) end
	if ent.GHHeldBy then GH.EndHold(ent.GHHeldBy, ent) end
	local count = ent:GetPhysicsObjectCount()
	local bone, trace = 0
	if count > 1 or IsValid(ply.InShip) then
		local pos = ply:RealShootPos()
		trace = GH.TraceLine({start = pos, endpos = pos + ply:RealAimVector() * 32768, filter = ply})
	end
	if count > 1 then
		if not trace or trace.Entity ~= ent then return end
		bone = trace.PhysicsBone
	end
	if not bone or bone < 0 or bone >= count then return end
	local body = ent:GetPhysicsObjectNum(bone)
	if not IsValid(body) then return end
	ent.GHHeldBy, ent.GHHeldBone, ply.GHHolding = ply, bone, ent

	-- Source can cull the entire beam when the hidden room is behind the
	-- camera. Send one local anchor on a confirmed pickup, never per tick.
	if not IsValid(ply.InShip) or not trace or trace.Entity ~= ent or not trace.HitPos then return end
	local offset
	if count > 1 then
		offset = WorldToLocal(trace.HitPos, angle_zero, bonePosition(body), body:GetAngles())
	else
		offset = ent:RealWorldToLocal(trace.HitPos)
	end
	ply:SetNW2Vector("GHBeamOffset", offset)
	ply:SetNW2Int("GHBeamBone", count > 1 and bone or -1)
	ply:SetNW2Entity("GHBeamTarget", ent)
	ply.GHBeamActive = true
end)
hook.Add("PhysgunDrop", "GHEndHold", function(ply, ent) GH.EndHold(ply, ent) end)
hook.Add("CanPlayerUnfreeze", "NoUnfreeze", function(ply, ent, phys)
	if not IsValid(ent) then return end
	if IsValid(ent.MyShip) and GH.SHIPS[ent.MyShip] then return false end
	-- A frozen proxy's original is also on the player's unfreeze list.
	if frozen[phys] ~= ply and ply.InShip ~= ent.InShip and not (IsValid(ent.SLMyGhost) and ent.SLMyGhost.InShip == ply.InShip) then
		return false
	end
end)

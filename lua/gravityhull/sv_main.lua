-- This stuff is for net messages
util.AddNetworkString("sl_ship_object")
util.AddNetworkString("sl_ship_explosion")
util.AddNetworkString("sl_antiteleport_cl")
util.AddNetworkString("sl_fake_tooltrace")
--

local GH = GravHull -- Custom GravHull hooks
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
	if (p:GetRealPos():Distance(p.AntiTeleportPos) > 3000) and !p:InVehicle() then
		p:SetRealPos(p.AntiTeleportPos)
		net.Start("sl_antiteleport_cl")
		net.WriteVector(p.AntiTeleportPos)
		net.Send(p)
	else
		p.AntiTeleportPos = nil
	end
end)
------------------------------------------------------------------------------------------
-- Name: sl_external_use
-- Desc: Sent by the client to use an object while inside a hull
------------------------------------------------------------------------------------------
concommand.Add("sl_external_use",function(p)
	if !(p.InShip and GH.SHIPS[p.InShip]) then return end
	local tr = p:GetEyeTrace()
	if p:GetPos():Distance(tr.HitPos) < 140 && tr.Entity.InShip != p.InShip then
		local e = tr.Entity
		if e:IsVehicle() then
			local root = p.InShip
			timer.Simple(0.2,function()
				if IsValid(p) and p.InShip == root and GH.SHIPS[root] and IsValid(e) then p:EnterVehicle(e) end
			end)
		elseif e.Use then
			e:Use(p,p,1,0)
		else
			e:Fire("Use","1",0)
		end
		sound.Play("common/wpn_select.wav",e:GetPos(),60,100)
	end
end)
------------------------------------------------------------------------------------------
-- Name: SLToolFix
-- Desc: Stops tools on physghosts, then manually recreates it with a transformed trace
------------------------------------------------------------------------------------------
hook.Add("CanTool","SLToolFix",function(pl,tr,tm,nope)
	if nope == "SLToolFix" then return end
	local can = hook.Call("CanTool",GAMEMODE,pl,tr,tm,"SLToolFix")
	if !can then return false end
	if IsValid(tr.Entity) and tr.Entity.SLIsGhost and IsValid(tr.Entity.SLMyGhost) and IsValid(tr.Entity.SLMyGhost.InShip) then --hit a physghost that's in a ship
		local tool = pl:GetActiveWeapon():GetToolObject()
		local dofx = false
		local ttr = GH.GetInteriorEyeTrace(tr.Entity.SLMyGhost.InShip, pl)
		if hook.Call("CanTool",GAMEMODE,pl,ttr,tm,"SLToolFix") == false then return end
		if !pl:KeyDownLast(IN_ATTACK) and pl:KeyDown(IN_ATTACK) then 
			dofx = tool:LeftClick(ttr)
		elseif !pl:KeyDownLast(IN_ATTACK2) and pl:KeyDown(IN_ATTACK2) then
			dofx = tool:RightClick(ttr)
		elseif !pl:KeyDownLast(IN_RELOAD) and pl:KeyDown(IN_RELOAD) then
			dofx = tool:Reload(ttr)
		end
		if dofx then
			net.Start("sl_fake_tooltrace")
				net.WriteEntity(pl:GetActiveWeapon())
				net.WriteEntity(tr.Entity)
				net.WriteVector(tr.HitPos)
				net.WriteVector(tr.HitNormal)
				net.WriteInt(tr.PhysicsBone,16)
			net.Send(pl)
		end
		return false --don't do the normal tool stuff
	end
end)
------------------------------------------------------------------------------------------
-- Name: AntiTeleport
-- Desc: Start the AntiTeleport handshake
------------------------------------------------------------------------------------------
function GH.AntiTeleport(p,ppos)
	if !p:Alive() or p:InVehicle() then return end
	p.AntiTeleportPos = ppos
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
		self.Attacker = ply
	else
		GH.ROCKETHAX[self] = nil
		self:SetOwner(ply)
	end
end
local function FixMass(p) -- Makes it feel like you're holding the ent
	if p.HeldBone and p.OldMass and p:GetPhysicsObjectNum(p.HeldBone):IsValid() then
		p:GetPhysicsObjectNum(p.HeldBone):SetMass(p.OldMass)
		if IsValid(p.SLMyGhost) and p.SLMyGhost:GetPhysicsObjectNum(p.HeldBone):IsValid() then
			p.SLMyGhost:GetPhysicsObjectNum(p.HeldBone):SetMass(p.OldMass)
		end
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
	p.GHEntryPos, p.GHEntryAngles = oldpos, p:IsPlayer() and p:EyeAngles() or oldang
	if p:IsPlayer() then
		p.OldGravity = p:GetGravity()
		-- A multiplier of zero selects the engine default instead of zero gravity.
		p:SetGravity(data.Gravity == 0 and 0.0000001 or (data.Gravity or 100) / 100)
	end
	p.InShip = e
	p.FakePosTime, p.FakeAngTime = nil, nil
	data.Contents[p] = p
	GH.SetHullCollision(p, e, false)
	if nm != true then
		if p:IsPlayer() then
			if IsValid(p.Holding) then -- For things that you're holding with a physgun
				FixMass(p.Holding) -- Make it feel like you're holding it
				GH.PulseFreeze(p)
				if p.Holding.SLIsGhost then
					GH.ReleasePhysGhost(p.Holding.SLMyGhost,p.Holding)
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
			p.SLRollFix = true
			if IsValid(p.RocketHax) then
				GH.ROCKETHAX[p.RocketHax] = p
				p.RocketHax:SetOwner(NULL) -- Disables rocket aiming
				p.RocketHax.Attacker = p
			end
		elseif p:IsNPC() then
			p:SetRealPos(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealPos()+p:OBBCenter()))-p:OBBCenter())
			p:SetLocalVelocity(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealVelocity()+e:GetRealPos()))-g:GetRealPos())
		else
			local i
			local pv,pp,pa = {},{},{}
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if po:IsValid() then
					if nm == 1 then
						pv[i] = g:RealLocalToWorld(e:RealWorldToLocal(po:GetVelocity()+e:GetRealPos()))-g:GetRealPos()
					else
						pv[i] = g:RealLocalToWorld(e:RealWorldToLocal((po:GetVelocity()-e:GetRealVelocity())+e:GetRealPos()))-g:GetRealPos()
					end
					if (p:GetPhysicsObjectCount() > 1) then
						pp[i] = g:RealLocalToWorld(e:RealWorldToLocal(po:GetPos()))
						pa[i] = g:RealLocalToWorldAngles(e:RealWorldToLocalAngles(po:GetAngles()))
					end
				end
			end
			p:SetRealPos(g:RealLocalToWorld(e:RealWorldToLocal(p:GetRealPos())))
			p:SetAngles(g:RealLocalToWorldAngles(e:RealWorldToLocalAngles(p:GetRealAngles())))
			if p:GetPhysicsObjectCount() > 1 then
				for i=1,p:GetPhysicsObjectCount() do
					local po = p:GetPhysicsObjectNum(i-1)
					if (po:IsValid()) then
						po:SetPos(pp[i])
						po:SetAngles(pa[i])
					end
				end
			end
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if po:IsValid() then
					po:SetVelocity(pv[i])
				end
			end
			local pg = GH.PHYSGHOSTS[p]
			if IsValid(p.HeldBy) && p.HeldBy.InShip != e then
				FixMass(p)
				GH.PhysGhost(e,p).Expire = CurTime()+0.5
				GH.PulseFreeze(p.HeldBy)
			elseif IsValid(pg) && IsValid(pg.HeldBy) && pg.HeldBy.InShip == e then
				FixMass(pg)
				GH.PulseFreeze(pg.HeldBy)
				GH.ReleasePhysGhost(p,pg)
			end
		end
	end
	GH.ShipObject(p,true,false,e,g)
	if GH.Transition[p:GetClass()] then GH.Transition[p:GetClass()](p,e,g,oldpos,oldang) end
	hook.Call("EnterShip",nil,p,e,g,oldpos,oldang)
	return true
end
------------------------------------------------------------------------------------------
-- Name: ShipSpit
-- Desc: Remove an entity from a ship.
------------------------------------------------------------------------------------------
function GH.ShipSpit(e,p,nm,nog,nt)
	local data = GH.SHIPS[e]
	if not data or not IsValid(p) or p.InShip ~= e or p.SLIsGhost then return end
	local g = data.MainGhost
	if not IsValid(g) then return end
	local oldpos,oldang = p:GetRealPos(),p:GetRealAngles()
	if p:IsPlayer() then
		if IsValid(p.Holding) then
			FixMass(p.Holding)
			if not data.Closing then GH.PulseFreeze(p) end
		end
		if p.OldGravity ~= nil then p:SetGravity(p.OldGravity) end
		p.OldGravity = nil
		local ppos,pang = WorldToLocal(p:GetRealPos()+p:OBBCenter(), p:EyeAngles(), g:GetRealPos(), g:GetRealAngles())
		ppos,pang = LocalToWorld(ppos,pang,e:GetPos(),e:GetAngles())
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
		p.SLRollFix = true
	elseif p:IsNPC() then
		p:SetRealPos(e:RealLocalToWorld(g:RealWorldToLocal(p:GetRealPos()+p:OBBCenter()))-p:OBBCenter())
	else
		local i
		local pv,pp,pa = {},{},{}
		for i=1,p:GetPhysicsObjectCount() do
			local po = p:GetPhysicsObjectNum(i-1)
			if po:IsValid() then
				pv[i] = e:RealLocalToWorld(g:RealWorldToLocal(po:GetVelocity()+g:GetRealPos()))-e:GetRealPos()
				if (p:GetPhysicsObjectCount() > 1) then
					pp[i], pa[i] = WorldToLocal(po:GetPos(),po:GetAngles(),g:GetRealPos(),g:GetRealAngles())
					pp[i], pa[i] = LocalToWorld(pp[i], pa[i], e:GetPos(), e:GetAngles())
				end
			end
		end
		local ppos,pang = WorldToLocal(p:GetRealPos(),p:GetRealAngles(),g:GetRealPos(),g:GetRealAngles())
		ppos,pang = LocalToWorld(ppos,pang,e:GetPos(),e:GetAngles())
		p:SetRealPos(ppos)
		p:SetAngles(pang)
		if p:GetPhysicsObjectCount() > 1 then
			for i=1,p:GetPhysicsObjectCount() do
				local po = p:GetPhysicsObjectNum(i-1)
				if (po:IsValid()) then
					po:SetPos(pp[i])
					po:SetAngles(pa[i])
				end
			end
		end
		for i=1,p:GetPhysicsObjectCount() do
			local po = p:GetPhysicsObjectNum(i-1)
			if po:IsValid() then
				po:SetVelocity(pv[i]+e:GetVelocity())
			end
		end
		if !nog then
			local pg = GH.PHYSGHOSTS[p]
			if IsValid(p.HeldBy) && p.HeldBy.InShip == e then
				FixMass(p)
				p.InShip = nil
				GH.SetHullCollision(p, nil)
				GH.PhysGhost(e,p).Expire = CurTime()+0.5
				GH.PulseFreeze(p.HeldBy)
			elseif IsValid(pg) && IsValid(pg.HeldBy) && !pg.HeldBy.InShip then
				FixMass(pg)
				GH.PulseFreeze(pg.HeldBy)
				GH.ReleasePhysGhost(p,pg)
			end
		end
	end
	data.Contents[p] = nil
	p.InShip = nil
	p.GHEntryPos, p.GHEntryAngles = nil, nil
	p.FakePosTime, p.FakeAngTime = nil, nil
	GH.SetHullCollision(p, nil)
	-- A successful transfer replaces this removal in the same network queue.
	-- A rejected transfer must still clear the old membership on every client.
	GH.ShipObject(p,false,false)
	if not data.Closing then
		if IsValid(e.InShip) and GH.SHIPS[e.InShip] then
			GH.ShipEat(e.InShip,p)
		else
			for ent,d in pairs(GH.SHIPS) do
				if IsValid(ent) and not d.Closing and IsValid(d.MainGhost) then
					if ent.SLLastFind then ent.SLLastFind[#ent.SLLastFind+1] = p end
					if ent ~= e and GH.TryEat(ent,p,d) then break end
				end
			end
		end
	end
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

	for i = 0, prop:GetPhysicsObjectCount() - 1 do
		local po, gp = prop:GetPhysicsObjectNum(i), proxy:GetPhysicsObjectNum(i)
		if IsValid(po) and IsValid(gp) then
			if prop:GetPhysicsObjectCount() > 1 then
				gp:SetPos(destination:RealLocalToWorld(source:RealWorldToLocal(po:GetPos())))
				gp:SetAngles(destination:RealLocalToWorldAngles(source:RealWorldToLocalAngles(po:GetAngles())))
			end
			gp:SetMass(po:GetMass())
			gp:EnableGravity(false)
			gp:EnableCollisions(true)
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
		or not IsValid(prop) or prop == root or prop.SLIsGhost or prop:IsPlayer() or prop:IsNPC()
		or root.MyShip or root:GetMoveType() ~= MOVETYPE_VPHYSICS or not IsValid(prop:GetPhysicsObject())
		or hook.Call("CanPhysghost", nil, root, prop) == false then return {} end

	local source, destination = root, data.MainGhost
	if prop.InShip == root then source, destination = destination, source end
	local proxy = GH.PHYSGHOSTS[prop]
	local creating = not IsValid(proxy)
	if creating then
		proxy = ents.Create(GH.IsRagdoll(prop) and "prop_ragdoll" or "prop_physics")
		if not IsValid(proxy) then return {}, "Could not allocate a moving-part copy." end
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
	local strt = ship:RealLocalToWorld(ghost:RealWorldToLocal(p:EyePos()))
	local endp = ship:RealLocalToWorld(ghost:RealWorldToLocal(p:EyePos()+p:RealAimVector()*4096))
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
	local strt = p:EyePos()
	local endp = p:EyePos()+p:RealAimVector()*4096
	if p.InShip != e then 
		strt = WorldToLocal(strt,Angle(0,0,0),e:GetPos(),e:GetAngles())
		strt = ghost:RealLocalToWorld(strt)
		endp = WorldToLocal(endp,Angle(0,0,0),e:GetPos(),e:GetAngles())
		endp = ghost:RealLocalToWorld(endp)
	end
	return util.TraceLine{start = strt, endpos = endp, filter = p}
end
hook.Add("SetupPlayerVisibility","SLShipVis",function(ply)
xpcall(function()
	if IsValid(ply.InShip) then
		AddOriginToPVS(ply:GetPos())
	end
	for e,dat in pairs(GH.SHIPS) do
		if IsValid(dat.MainGhost) then
			AddOriginToPVS(dat.MainGhost:GetRealPos())
		end
		if IsValid(e) and e:WaterLevel() > 1 then
			AddOriginToPVS(e:GetPos())
		end
	end
end,ErrorNoHalt)
end)
--BULLET INFLICTOR FIXES
hook.Add("EntityTakeDamage","SLInflictorFix",function(ent,dmg)
	local inf = dmg:GetInflictor()
	if inf.Inflictor then dmg:SetInflictor(inf.Inflictor) end
	if inf.Attacker then dmg:SetAttacker(inf.Attacker) end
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
	return !(!IsValid(p) or IsValid(p.InShip) or IsValid(p.MyShip) or data.Hull[p] or data.Welds[p] or p:IsWorld() or p.SLIsGhost or (data.LastTick and data.LastTick[p] == numticks) or p == GH.BulletGhost or
			p:GetMoveType() == MOVETYPE_NONE or !p:GetPhysicsObject():IsValid() or p:GetPhysicsObject():IsAsleep() or !p:GetPhysicsObject():IsMoveable() or IsValid(p:GetParent()) or
			(p:IsPlayer() and !p:Alive()))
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
	if IsValid(p) and p.InShip == ent and !p.SLIsGhost and p != GH.BulletGhost then
		if p:IsPlayer() and !p:Alive() then
			GH.ShipSpit(ent,p) --SPIT OUT ALL THE DEAD PEOPLE O.o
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
function GH.PhysGhostTick(p,g)
	if IsValid(p) and IsValid(g) then
		if (g.Expire and not g.Permanent and CurTime() > g.Expire) or not GH.SHIPS[g.GHProxyRoot] then
			GH.ReleasePhysGhost(p,g)
		else
			--calculate stuff
			local ph,gh = p.SLHull,g.SLHull
			if (IsValid(ph) && IsValid(gh)) then
				--do stuff
				local gbang = gh:RealLocalToWorldAngles(ph:RealWorldToLocalAngles(p:GetRealAngles()))
				local gbpos = gh:RealLocalToWorld(ph:RealWorldToLocal(p:GetRealPos()))
				local i
				for i=1,p:GetPhysicsObjectCount() do
					local pp,gp = p:GetPhysicsObjectNum(i-1),g:GetPhysicsObjectNum(i-1)
					if IsValid(pp) and IsValid(gp) then
						local gpos = gh:RealLocalToWorld(ph:RealWorldToLocal(pp:GetPos()))
						local gang = gh:RealLocalToWorldAngles(ph:RealWorldToLocalAngles(pp:GetAngles()))
						local gvel = pp:LocalToWorld(gp:WorldToLocal(gp:GetVelocity()+gp:GetPos()))-pp:GetPos()
						if gp:IsMoveable() ~= pp:IsMoveable() then gp:EnableMotion(pp:IsMoveable()) end
						if (IsValid(g.HeldBy) and g.HeldBone == i-1) or gp:HasGameFlag(4) then --safe to assume it's being physgunned-- that means we obey the ghost
							/*if (gp:GetMass() < 500) then --if its mass is low enough that it moves too slow
								g.OldBoneMass = gp:GetMass() --record the old mass
								gp:SetMass(500) --change the mass to something draggable
								g.FixBoneMass = g.HeldBone --and tell the "let go" hook to fix it later
							end*/
							gp:EnableCollisions(true)
							pp:SetVelocity((gp:GetPos() - gpos) + gvel) --apply vel changes to the nonghost
							pp:AddAngleVelocity(vector_origin-pp:GetAngleVelocity()) --nullify angular velocity
							pp:AddAngleVelocity(gp:GetAngleVelocity()) --inherit ghost's angvel
							gp:AddAngleVelocity(vector_origin-gp:GetAngleVelocity()) --nullify ghost's angvel
							g.Expire = CurTime()+0.5
						else --freely moving, so obey the nonghost
							g:SetRealPos(gbpos) --update the base location
							gp:SetVelocity(pp:GetVelocity())
							gp:SetPos(gpos) --update the ghost's location
							if p.InShip then
								gp:EnableCollisions(false)
							end
							gp:AddAngleVelocity(vector_origin-gp:GetAngleVelocity())
							gp:AddVelocity(vector_origin) --nullify the ghosts's velocity to avoid spazz
						end
						--NO SLEEPING KTHX
						pp:Wake()
						gp:Wake()
						if gp:GetMass() ~= pp:GetMass() then gp:SetMass(pp:GetMass()) end
						gp:SetPos(gpos) --update the bone's location
						gp:SetAngles(gang) --update the bone's angles
					end
				end
				g:SetMaxHealth(10000)
				g:SetHealth(10000) --don't let it explode
				g:SetRealPos(gbpos) --update the ghost's location
				g:SetAngles(gbang) --update the ghost's angles
				g:SetRenderMode(RENDERMODE_NONE)
			end
		end
	else
		GH.ReleasePhysGhost(p, g)
	end
end
------------------------------------------------------------------------------------------
-- Name: PlayerEyeGhosts
-- Desc: Summons physghosts for any illusionary object the player is looking at.
------------------------------------------------------------------------------------------
function GH.PlayerEyeGhosts(p)
	local e = GH.GetExteriorEyeTrace(p).Entity
	if IsValid(p.InShip) and GH.SHIPS[p.InShip] and IsValid(e) and !(e.MyShip == p.InShip or e.InShip == p.InShip or GH.SHIPS[p.InShip].Welds[e] or e:IsWorld() or e:IsNPC()) then
		if IsValid(GH.PHYSGHOSTS[e]) && GH.PHYSGHOSTS[e].InShip == p.InShip then
			GH.PHYSGHOSTS[e].Expire = CurTime()+0.5
		else
			GH.PhysGhost(p.InShip,e).Expire = CurTime()+0.5 
		end
	elseif IsValid(e) and IsValid(e.Ghost) and IsValid(e.Ghost.MyShip) and GH.SHIPS[e.Ghost.MyShip] and p.InShip != e.Ghost.MyShip then
		local ph = e.Ghost.MyShip
		local ie = GH.GetInteriorEyeTrace(ph,p).Entity --lol it says php and the variable is IE, what a coincidence
		if IsValid(ie) and ie.InShip == ph and !(ie.SLIsGhost and ie.SLMyGhost.InShip == p.InShip) then
			if IsValid(GH.PHYSGHOSTS[ie]) and GH.PHYSGHOSTS[ie].GHProxyRoot == ph and not GH.PHYSGHOSTS[ie].InShip then
				GH.PHYSGHOSTS[ie].Expire = CurTime()+0.5
			else
				GH.PhysGhost(ie.InShip,ie).Expire = CurTime()+0.5
			end
		end
	elseif IsValid(p.InShip) then
		local ph = p.InShip
		local ie = GH.GetInteriorEyeTrace(ph,p).Entity
		if IsValid(ie) and ie.InShip == ph then
			if IsValid(GH.PHYSGHOSTS[ie]) and GH.PHYSGHOSTS[ie].GHProxyRoot == ph and not GH.PHYSGHOSTS[ie].InShip then
				GH.PHYSGHOSTS[ie].Expire = CurTime()+0.5
			else
				GH.PhysGhost(ie.InShip,ie).Expire = CurTime()+0.5
			end
		end
	end
end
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
hook.Add("Think","SLShipTick",function()
xpcall(function()
	if next(GH.SHIPS) then
		for _,p in pairs(player.GetAll()) do GH.PlayerEyeGhosts(p) end
	end
	--update the physghosts
	for p,g in pairs(GH.PHYSGHOSTS) do
		--check stuff
		GH.PhysGhostTick(p,g)
	end
	--hax the rockets
	for r,p in pairs(GH.ROCKETHAX) do
		GH.RocketFly(r,p)
	end
	--scary discovery stuff hurr durr
	if CurTime() > nexttick then
		numticks = numticks + 1
		nexttick = CurTime()+0.2
		for ent,data in pairs(GH.SHIPS) do
			if data.MainGhost and (not IsValid(ent) or not IsValid(data.MainGhost)) then
				GH.UnHull(ent)
			elseif IsValid(ent) and IsValid(data.MainGhost) and not data.Closing then
				data.LastOrigin, data.LastAngles = ent:GetRealPos(), ent:GetRealAngles()
				data.LastGhostOrigin, data.LastGhostAngles = data.MainGhost:GetRealPos(), data.MainGhost:GetRealAngles()
				if data.NeedsRebuild or (numticks % 6 == 3 and table.Count(data.Welds) ~= table.Count(GH.ConstrainedEntities(ent))) then
					data.NeedsRebuild = nil
					GH.UpdateHull(ent)
				end
			end
			if GH.SHIPS[ent] == data and IsValid(ent) and IsValid(data.MainGhost) and not data.Closing then
				local pos,rad = ent:RealLocalToWorld(data.Center),data.Radius
				ent.SLLastFind = (numticks % 6 ~= 0 and ent.SLLastFind or ents.RealFindInSphere(pos,rad+300))
				for _,p in pairs(ent.SLLastFind) do
					GH.TryEat(ent,p,data)
				end
				for k,p in pairs(data.Contents) do
					GH.TrySpit(k,ent,p,data)
				end
			end
		end
	end
end,ErrorNoHalt)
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
	if IsValid(ply) and MapRepeat then
		if !ply.Cells then MapRepeat.SetCell(ply,"0 0 0") end
		MapRepeat.SetCell(ent,ply.Cells[1])
	elseif MapRepeat and ent:IsWeapon() then
		--print(ent)
		MapRepeat.ClaimWep(ent)
	end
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
hook.Add("CanPlayerEnterVehicle","SLVehicleEnterFix",function(ply,car)
	if (ply.InShip && !car.InShip) then
		GH.ShipSpit(ply.InShip,ply)
	end
end)
hook.Add("PlayerLeaveVehicle","SLVehicleFix",function(ply,car)
	if (car.InShip && !ply.InShip) then
		GH.ShipEat(car.InShip,ply,true)
	end
end)
------------------------------------------------------------------------------------------
-- Name: SLDeath
-- Desc: Remove dead players from ships
------------------------------------------------------------------------------------------
hook.Add("PlayerDeath","SLDeath",function(ply)
	local root = ply.InShip
	if not root then return end
	timer.Simple(0, function()
		if IsValid(ply) and ply.InShip == root and GH.SHIPS[root] and not ply:Alive() then GH.ShipSpit(root, ply) end
	end)
end)
------------------------------------------------------------------------------------------
-- Physgun/Collision Hooks
-- Desc: Hook the physgun and collision and provide needed functionality
------------------------------------------------------------------------------------------
hook.Add("OnPhysgunFreeze","PhysGhostFreeze",function(wep,phy,ent,ply)
	if (IsValid(ent) && IsValid(ent.SLMyGhost)) then ent.SLMyGhost:GetPhysicsObject():EnableMotion(false) end
end)
hook.Add("PhysgunPickup","NoGrab",function(ply,ent)
	if IsValid(ent) && IsValid(ply) then
		if ply.InShip and not IsValid(ply.InShip) then return false end
		if ent.InShip and not IsValid(ent.InShip) then return false end
		if ply.InShip != ent.InShip then
			return false
		end
		if IsValid(ent.MyShip) and GH.SHIPS[ent.MyShip] then --indicates that it's a ghost hull and shouldn't be moved
			return false
		end
	end
end)
hook.Add("OnPhysgunPickup","HeldBy",function(ply,ent)
	if IsValid(ent) && IsValid(ply) then
		ent.HeldBy = ply
		ent.HeldBone = ply:RealEyeTrace().PhysicsBone
		if ent.HeldBone and IsValid(ent:GetPhysicsObjectNum(ent.HeldBone)) then
			ent.OldMass = ent:GetPhysicsObjectNum(ent.HeldBone):GetMass()
		end
		ply.Holding = ent
	end
end)
hook.Add("PhysgunDrop","HeldBy",function(ply,ent)
	if IsValid(ent) && IsValid(ply) then
		ent.HeldBy = nil
		ent.HeldBone = nil
		ply.Holding = nil
		if ent.FixBoneMass and ent.OldBoneMass then
			ent:GetPhysicsObjectNum(ent.FixBoneMass):SetMass(ent.OldBoneMass)
		end
	end
end)
hook.Add("CanPlayerUnfreeze","NoUnfreeze",function(ply,ent)
	if ply.InShip != ply:GetEyeTrace(true,true).Entity.InShip then
		return false
	end
	if IsValid(ent.MyShip) and GH.SHIPS[ent.MyShip] then --indicates that it's a ghost hull and shouldn't be moved
		return false
	end
end)

local GH = GravHull
include('sh_codetools.lua')
GH.SHIPCONTENTS = {}
GH.GHOSTHULLS = {}

local draw_with_effect = kv_swap{
	"player",
	"npc_grenade_frag",
	"crossbow_bolt",
	"prop_combine_ball",
	"rpg_missile",
	"gmod_cameraprop",
	"gmod_turret",
}

local function restoreWeapon(data)
	if IsValid(data.weapon) then
		data.weapon:SetColor(data.weaponColor)
		data.weapon:SetRenderMode(data.weaponMode)
	end
	data.weapon, data.weaponColor, data.weaponMode = nil, nil, nil
end

-- Restore any in-progress frame before the binding disappears. PostRenderVGUI
-- can no longer find the entity once it has been removed from these tables.
local function restoreFrame(ent)
	if ent.RealPos then ent:SetPos(ent.RealPos) end
	if ent.RealAng then ent:SetAngles(ent.RealAng) end
	if ent.RealColor then ent:SetColor(ent.RealColor) end
	if ent.RealRenderMode then ent:SetRenderMode(ent.RealRenderMode) end
	ent.RealPos, ent.RealAng, ent.RealColor, ent.RealRenderMode = nil, nil, nil, nil
end

function GH.AttachShipObject(ent, hull, root, other)
	local data = {S = root, G = other}
	if hull then
		GH.GHOSTHULLS[ent] = data
		ent.Ghost = other
		other.Hull = ent
		return
	end
	GH.SHIPCONTENTS[ent] = data
	if ent == LocalPlayer() then ent.RollCorrection = true end
	if draw_with_effect[ent:GetClass()] or ent:IsVehicle()
		or (ent:GetMoveType() ~= MOVETYPE_NONE and (ent:GetBoneCount() or 0) > 1) then
		local ed = EffectData()
		ed:SetEntity(ent)
		ent.OldColor = ent:GetColor()
		ent:SetColor(Color(0,0,0,0))
		ent.WasHidden = true
		util.Effect("player_rotate", ed)
	end
end

function GH.DetachShipObject(ent, hull)
	local objects = hull and GH.GHOSTHULLS or GH.SHIPCONTENTS
	local data = objects[ent]
	if not data then return end
	objects[ent] = nil
	restoreWeapon(data)
	if hull and IsValid(data.G) and data.G.Hull == ent then data.G.Hull = nil end
	if not IsValid(ent) then return end
	restoreFrame(ent)
	if hull then
		if ent.Ghost == data.G then ent.Ghost = nil end
	else
		if ent == LocalPlayer() then ent.RollCorrection = true end
		if ent.OldColor then ent:SetColor(ent.OldColor) end
		ent.WasHidden, ent.OldColor = nil, nil
	end
end
------------------------------------------------------------------------------------------
-- Name: sl_ship_explosion
-- Desc: The explosion usermessage, used
------------------------------------------------------------------------------------------
net.Receive("sl_ship_explosion",function(um)
	local ed = EffectData()
	local pos = net.ReadVector()
	ed:SetStart(pos)
	ed:SetOrigin(pos)
	util.Effect("Explosion",ed)
	/* DECALS DON'T WORK YET
	local tr = util.RealTraceLine{ent:GetPos(), endpos = ent:GetPos() - Vector(0,0,ent:BoundingRadius()), filter = ent}
	if (tr.Hit) then
		util.Decal("Scorch",tr.HitPos+tr.HitNormal,tr.HitPos-tr.HitNormal)
	end*/
end)
------------------------------------------------------------------------------------------
-- Name: sl_antiteleport_cl
-- Desc: Clientside portion of the anti-teleport handshake
------------------------------------------------------------------------------------------
net.Receive("sl_antiteleport_cl",function(um) --recieved when the player's position is set by the server, used to avoid SetPos packet loss resulting in teleporting to the sky
	local ppos = net.ReadVector()
	if IsValid(LocalPlayer()) and LocalPlayer():GetRealPos():Distance(ppos) > 3000 then
		RunConsoleCommand("sl_antiteleport")
	end
end)
local RenderViewing = false
/*hook.Add("PreDrawOpaqueRenderables","SLShipStart",function()
	if RenderViewing then return end
	local ply = LocalPlayer()
	local data = GH.SHIPCONTENTS[ply]
	if data then
		local pos,ang = EyePos(),EyeAngles()
		pos = data.S:LocalToWorld(data.G:WorldToLocal(pos))
		ang = data.S:LocalToWorldAngles(data.G:WorldToLocalAngles(ang))
		RenderViewing = true
		render.RenderView{
			origin = pos,
			angles = ang,
			x = 0, y = 0,
			w = ScrW(),
			h = ScrH(),
			drawviewmodel = false
		}
		RenderViewing = false
	end
end)*/ 
------------------------------------------------------------------------------------------
-- Name: SLBindPress
-- Desc: Used for overriding binds so they send an extra console command making them work in ships
------------------------------------------------------------------------------------------
hook.Add("PlayerBindPress","SLBindPress",function(ply,str,down)
	if string.find(str,"+use") && GH.SHIPCONTENTS[ply] && !(ply:KeyDown(IN_ATTACK) and IsValid(ply:GetActiveWeapon()) and ply:GetActiveWeapon():GetClass()=="weapon_physgun") then
		RunConsoleCommand("sl_external_use")
	end
end)
local cvt = CreateClientConVar("ghd_cameramethod",0,true,false)
------------------------------------------------------------------------------------------
-- Name: DoCalcView
-- Desc: The magic calcview hook.
------------------------------------------------------------------------------------------
GH.DoCalcView = function(ply,pos,ang,fov,nearz,farz,nope)
	local apply = false
	local method = cvt:GetInt()
	local view
	if method == 0 then
		if nope == "SLShipView" then return end
		view = hook.Call("CalcView",GAMEMODE,ply,pos,ang,fov,nearz,farz,"SLShipView")
	elseif method == 1 then 
		view = {origin = pos, angles = ang}
	end
	xpcall(function()
		if ply.RollCorrection then
			local pa = ply:EyeAngles()
			if pa.r > 0 then
				pa.r = pa.r * 0.9
				if (pa.r < 1) then pa.r = pa.r * 0.5 end
				if (pa.r < 0.1) then pa.r = 0 end
			elseif pa.r < 0 then
				pa.r = pa.r * 0.9
				if (pa.r > -1) then pa.r = pa.r * 0.5 end
				if (pa.r > -0.1) then pa.r = 0 end
			end
			if pa.r == 0 then ply.RollCorrection = nil end
			ply:SetEyeAngles(pa)
			ply.LastCorrection = CurTime()
		end
		local data = GH.SHIPCONTENTS[ply]
		if ply:InVehicle() && IsValid(ply:GetVehicle()) then
			data = GH.SHIPCONTENTS[ply:GetVehicle()]
		end
		if IsValid(SLViewEnt) then
			data = GH.SHIPCONTENTS[SLViewEnt]
		end
		if data && IsValid(data.S) && IsValid(data.G) then
			local tpos,tang = WorldToLocal(view.origin,view.angles,data.G.RealPos or data.G:GetRealPos(),data.G.RealAng or data.G:GetRealAngles())
			view.origin,view.angles = LocalToWorld(tpos,tang,data.S:GetPos(true),data.S:GetAngles())
			apply = true
		end
	end,ErrorNoHalt)
	if apply then
		if method == 0 then
			return view//GAMEMODE:CalcView(ply,pos,ang,fov)
		elseif method == 1 then
			return GAMEMODE:CalcView(ply,view.origin,view.angles,fov,nearz,farz)
		end
	end
end
hook.Add("CalcView","SLShipView",GH.DoCalcView)

hook.Add("CalcViewModelView", "SLViewModels", function(wep, vm, oldPos, oldAng, pos, ang, dont)
	local ply = LocalPlayer()
	local apply = false
	local view = {origin = pos, angles = ang}
	local p,a
	xpcall(function()
		local data = GH.SHIPCONTENTS[ply]
		if ply:InVehicle() && IsValid(ply:GetVehicle()) then
			data = GH.SHIPCONTENTS[ply:GetVehicle()]
		end
		if IsValid(SLViewEnt) then
			data = GH.SHIPCONTENTS[SLViewEnt]
		end
		if data && IsValid(data.S) && IsValid(data.G) then
			local vmpos,vmang = WorldToLocal(pos,ang,data.G.RealPos or data.G:GetRealPos(),data.G.RealAng or data.G:GetRealAngles())
			p, a = LocalToWorld(vmpos,vmang,data.S:GetPos(true),data.S:GetAngles())
			apply = true
		end
	end,ErrorNoHalt)
	if apply then
		return p,a
	end
end)

local cvhook = "SLShipView"
------------------------------------------------------------------------------------------
-- Name: ghd_fixcamera
-- Desc: The magic calcview fixing function-- renames the hook in an attempt to claim priority.
------------------------------------------------------------------------------------------
concommand.Add("ghd_fixcamera",function()
	hook.Remove("CalcView",cvhook)
	cvhook = string.char(math.random(32,122)).."SLShipView"
	hook.Add("CalcView",cvhook,GH.DoCalcView)
	print("GHD Camera Fix attempted, try now and run again if it doesn't work.")
end)
------------------------------------------------------------------------------------------
-- Name: SLRestoreRealPos
-- Desc: Called after each frame to SetPos the objects back where they should be once rendered.
------------------------------------------------------------------------------------------
local function SLRestoreRealPos(TABLE)
	for ent in pairs(TABLE) do
		if IsValid(ent) then restoreFrame(ent) end
	end
end
hook.Add("PostRenderVGUI","SLShipEnd",function()
	xpcall(function()
		SLRestoreRealPos(GH.SHIPCONTENTS)
		SLRestoreRealPos(GH.GHOSTHULLS)
	end,ErrorNoHalt)
end)
------------------------------------------------------------------------------------------
-- Name: SLShipContents
-- Desc: Called before each frame to SetPos the objects to their transformed location.
------------------------------------------------------------------------------------------
local function SLShipContents(TABLE,UseSG,cover)
	for ent,data in pairs(TABLE) do
		if IsValid(ent) then
			if data and IsValid(data.S) and IsValid(UseSG and data.S.Ghost or data.G) then
				local G = (UseSG and data.S.Ghost or data.G)
				if draw_with_effect[ent:GetClass()] and ent != LocalPlayer() then
				/*
					local pos,ang,eye = ent:GetRealPos(),ent:GetRealAngles(),ent:EyeAngles()
					ent.RealPos = pos
					ent.RealAng = ang
					ent.RealEye = eye
					ent:SetPos(data.S:LocalToWorld(G:WorldToLocal(pos))) 
					ent:SetAngles(data.S:LocalToWorldAngles(G:WorldToLocalAngles(ang)))*/
					//ent:SetEyeAngles(data.S:LocalToWorldAngles(G:WorldToLocalAngles(eye)))
					ent.RealColor = ent:GetColor()
					ent.RealRenderMode = ent:GetRenderMode()
					ent:SetRenderMode(RENDERMODE_NONE)
					local weapon = ent.GetActiveWeapon and ent:GetActiveWeapon()
					if weapon ~= data.weapon then
						restoreWeapon(data)
						if IsValid(weapon) then
							data.weapon = weapon
							data.weaponColor, data.weaponMode = weapon:GetColor(), weapon:GetRenderMode()
						end
					end
					if IsValid(weapon) then
						weapon:SetColor(Color(0,0,0,0))
						weapon:SetRenderMode(RENDERMODE_NONE)
					end
				elseif ent != LocalPlayer() && (ent:GetMoveType() != MOVETYPE_NONE and ent:GetBoneCount()) == 1 && !ent.WasHidden then
					local pos,ang = ent:GetRealPos(),ent:GetRealAngles()
					ent.RealPos = pos
					ent.RealAng = ang
					if cover then
						ent:SetPos((G.RealPos or G:GetRealPos())-(RenderAngles():Forward()))
						ent:SetAngles(G:GetRealAngles())
					else
						local npos,nang = WorldToLocal(pos,ang, G.RealPos or G:GetRealPos(), G.RealAng or G:GetRealAngles())
						npos,nang = LocalToWorld(npos,nang, data.S:GetPos(), data.S:GetAngles())
						ent:SetPos(npos)
						ent:SetAngles(nang)
					end
				end
			else
				GH.DetachShipObject(ent, TABLE == GH.GHOSTHULLS)
			end
		else
			GH.DetachShipObject(ent, TABLE == GH.GHOSTHULLS)
		end
	end
end
hook.Add("RenderScene","SLShipDraw",function() --fake the positions of "contained" objects, unless the player is in the same place as the object
	xpcall(function()
		SLShipContents(GH.GHOSTHULLS,nil,true)
		SLShipContents(GH.SHIPCONTENTS)
	end,ErrorNoHalt)
end)
------------------------------------------------------------------------------------------
-- Name: sl_fake_tooltrace
-- Desc: Sent by the server to fake the tool trace for interrupted CanTool messages
------------------------------------------------------------------------------------------
net.Receive("sl_fake_tooltrace",function(um)
	local wep = net.ReadEntity()
	local ent = net.ReadEntity()
	local pos = net.ReadVector()
	local nrm = net.ReadVector()
	local bone = net.ReadInt(16)
	wep:DoShootEffect(pos,nrm,ent,bone,true)
end)
local warpmat = Material("effects/water_warp01")
local mats = {}
local bmat = {}
local fogs = {}
local underwater = false
local wasinship = false
hook.Add("Think","SLWaterCheck",function()
    local ply = LocalPlayer()
    if not IsValid(ply) then return end
    if ply:WaterLevel() == 3 then
        if !underwater then
            local tr = util.TraceLine{start = ply:GetPos(), endpos = ply:GetPos()+Vector(0,0,10000), mask = MASK_NPCSOLID_BRUSHONLY}
            tr = util.TraceLine{start = tr.HitPos, endpos = tr.HitPos+Vector(0,0,-20000), mask = CONTENTS_WATER}
			if !tr.HitTexture then return end
            mats[tr.HitTexture] = mats[tr.HitTexture] or Material(tr.HitTexture)
            local mtl = mats[tr.HitTexture]
            local blw = mtl:GetString("$bottommaterial")
			if blw then
				bmat[blw] = bmat[blw] or Material(blw)
				blw = bmat[blw]
				blw:SetString("$underwateroverlay","")
			end
        end
        underwater = true
    else
        underwater = false
    end
    if GravHull.SHIPCONTENTS[ply] then
        if !wasinship then
            for k,v in pairs(bmat) do
				fogs[k.."s"] = v:GetInt("$fogstart")
				fogs[k.."e"] = v:GetInt("$fogend")
				if fogs[k.."s"] < 500 then
					v:SetInt("$fogstart",500)
				end
				if fogs[k.."e"] < 1000 then
					v:SetInt("$fogend",1000)
				end
            end
        end
        wasinship = true
    else
		if wasinship then
            for k,v in pairs(bmat) do
				v:SetInt("$fogstart",fogs[k.."s"] or 500)
                v:SetInt("$fogend",fogs[k.."e"] or 1000)
            end
        end
        wasinship = false
    end
end)
hook.Add("PreDrawHUD","SLWaterOverlay",function()
    for k,v in pairs(ents.FindByClass("class CLuaEffect")) do 
        if (v.DrawAgainInWater && bit.band(util.PointContents(v.Ent:GetPos()), CONTENTS_WATER) != 0) then 
            v:Render()
        end
    end
    if underwater then
        render.UpdateRefractTexture()
        render.SetMaterial(warpmat)
        render.DrawScreenQuad()
    end
end)

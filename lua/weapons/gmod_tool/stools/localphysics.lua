table.Merge(TOOL,{
	Name = "Localized Physics",
	Category = "Construction",
	ClientConVar = {
		floordist = 0,
		gravnormal = 1,
		gravity = 100,
		contraption = 1,
	}
})
local instructions = "Left-click a physics prop to create a hull. Right-click a hull panel to remove it."
local gravityHelp = "Player gravity only. 0% gives near-zero gravity, 100% is normal and 200% is double. NPCs and props keep their own gravity."
if CLIENT then
	language.Add("Tool.localphysics.name", "Gravity Hull Designator")
	language.Add("Tool.localphysics.desc", "Walk inside a ship or room as it moves and rotates.")
	language.Add("Tool.localphysics.0", instructions)
	language.Add("Hint_ghd", "Check your chatbox for instructions.")
else
	concommand.Add("ghd_help",function(p)
		if not IsValid(p) then return end
		if p.SendHint then p:SendHint("ghd",0) end
		p:ChatPrint(instructions)
		p:ChatPrint("Choose your settings before creating a hull. Remove and recreate it to change them.")
		p:ChatPrint(gravityHelp)
	end)
end
function TOOL.BuildCPanel(cp)
	cp:AddControl("Header",{Text = "#Tool.localphysics.name", Description = "#Tool.localphysics.desc"})
	cp:AddControl("Slider",{Label = "Open floor height", Description = "Height above the floor, in units, that counts as inside even without a wall or ceiling.",
	                        Type = "Integer", Min = 0, Max = 300, Command = "localphysics_floordist"})
	cp:AddControl("Checkbox",{Label = "Use clicked surface as floor", Description = "Use the surface you click to set the hull's up direction. Uncheck to use world up at creation.",
							  Command = "localphysics_gravnormal"})
	cp:AddControl("Checkbox",{Label = "Apply to entire contraption", Description = "Include connected parts. Uncheck to use only the prop you click.",
							  Command = "localphysics_contraption"})
	cp:AddControl("Slider",{Label = "Player gravity (%)", Description = gravityHelp,
							Type = "Integer", Min = 0, Max = 500, Command = "localphysics_gravity"})
	cp:AddControl("Button",{Label = "Help", Description = "Brief help/FAQ", Command = "ghd_help"})
end
--Designate Hull
function TOOL:LeftClick(tr)
	local ent = tr.Entity
	if CLIENT then return IsValid(ent) and !GravHull.GHOSTHULLS[ent] end
	local owner = self:GetOwner()
	local data, reason = GravHull.RegisterHull(ent, self:GetClientNumber("floordist"), self:GetClientNumber("gravity"))
	if not data then
		owner:ChatPrint(reason)
		return false
	end
	local normal = self:GetClientNumber("gravnormal") > 0 and tr.HitNormal or nil
	local success, message = GravHull.UpdateHull(ent, self:GetClientNumber("contraption"), normal)
	if not success then
		owner:ChatPrint(message)
		return false
	end
	owner:ChatPrint("You created a local physics system!")

	local ghost = data.MainGhost
	undo.Create("GHD")
		undo.SetPlayer(owner)
		undo.AddFunction(function()
			local current = GravHull.SHIPS[ent]
			if current and current.MainGhost == ghost then GravHull.UnHull(ent) end
		end)
		undo.SetCustomUndoText("Undone Gravity Hull")
	undo.Finish()
	
	return true
end
--Remove Hull
function TOOL:RightClick(tr)
	local ent = tr.Entity
	if CLIENT then return IsValid(ent) end
	if IsValid(ent) and ent:GetMoveType() == MOVETYPE_VPHYSICS then
		if !GravHull.SHIPS[ent] then
			ent = ent.MyShip or (IsValid(ent.Ghost) and ent.Ghost.MyShip)
		end
	else
		return false
	end
	if !IsValid(ent) or not GravHull.SHIPS[ent] then return false end
	self:GetOwner():ChatPrint("You removed a local physics system!")
	GravHull.UnHull(ent)
	return true
end
function TOOL:Reload(tr)
	//idk this is for later
end
function TOOL:Think(tr)
	//idk this is for later
end

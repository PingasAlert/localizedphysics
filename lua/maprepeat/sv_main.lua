util.AddNetworkString("maprepeat_space")
util.AddNetworkString("maprepeat_rgen")
util.AddNetworkString("maprepeat_setcell")	
util.AddNetworkString("maprepeat_cell")
local function maprepeat_rgen(e,t,p) -- Sends random generation net message
	if !e or e == NULL or !IsEntity(e) or !IsValid(p) then return end
	net.Start("maprepeat_rgen")
		net.WriteInt(e:EntIndex(),16) -- Sends entities to client
		net.WriteInt(#t,16) -- Sends chance to client
		net.WriteInt(t.r or 0,16) -- Sends the table to client
		for k,v in pairs(t) do
			if type(v) == 'table' then -- If the table if valid
				net.WriteString(v[1] or "?") -- Send the chance or ? for X
				net.WriteString(v[2] or "?") -- Send the chance or ? for Y
				net.WriteString(v[3] or "?") -- Send the chance or ? for Z
			end
		end
	net.Send(p) -- Send it to the client
end
local function maprepeat_space(s,p) -- Space data
	if !s or !p then return end
	net.Start("maprepeat_space")
		net.WriteInt(s,16) -- Sends the keyvalue to the client, so it knows when to render space.
	net.Send(p)
end
local function maprepeat_cell(ent,cell,set,p) -- Send cell data to client
	if !ent or ent == NULL or !IsEntity(ent) then return end
	net.Start((set and "maprepeat_setcell" or "maprepeat_cell"))
		net.WriteInt(ent:EntIndex(),16) -- Send entities to client
		net.WriteString(cell or "0 0 0") -- Send what cell the client is in to the client
	if(IsValid(p)) then -- If the player is valid, send it to them. If not, send it to everyone.
		net.Send(p)
	else
		net.Broadcast()
	end
end
MapRepeat.PosWrap = 0
MapRepeat.Hooks = {}
MapRepeat.Transition = {}
function MapRepeat.AddHook(a,b,c) -- Only adds hooks if MapRepeat is active
	MapRepeat.Hooks[a] = MapRepeat.Hooks[a] or {}
	MapRepeat.Hooks[a][b] = c
end
function MapRepeat.InstallHooks() -- Tells all clients to install hooks
	for a,t in pairs(MapRepeat.Hooks) do
		for b,c in pairs(t) do
			hook.Add(a,b,c)
		end
	end
	MapRepeat.Installed = true
end
function MapRepeat.SetRGen(ent,tbl) -- Sets up the table for RGen and tells the net message to send
	MapRepeat.RGen[ent] = tbl
	maprepeat_rgen(ent,tbl)
end
function MapRepeat.AddCell(ent,cell) -- Add a cell serverside
	if ent == NULL then return end -- If the entity is invalid, return
	MapRepeat.Cells[cell] = MapRepeat.Cells[cell] or {} -- Script error prevention
	MapRepeat.Cells[cell][ent] = true -- The ent is in this cell
	ent.Cells = ent.Cells or {} -- Script error prevention
	ent.Cells[#ent.Cells+1] = cell -- Next index
	MapRepeat.QueueCellCollision(ent,cell,false)
	maprepeat_cell(ent,cell) -- Tell the net message to send to update the clients.
end
function MapRepeat.SetCell(ent,cell) -- Sets the cell for an entity
	if ent.Cells then 
		for _,c in pairs(ent.Cells) do
			(MapRepeat.Cells[c]||{})[ent] = nil -- Remove the entity from all cells
		end 
	end
	MapRepeat.Cells[cell] = MapRepeat.Cells[cell] or {} -- Script error prevention
	MapRepeat.Cells[cell][ent] = true -- Set the entity in the new cell
	ent.Cells = {cell} -- Set the entity's cell data
	MapRepeat.QueueCellCollision(ent,cell,true)
	maprepeat_cell(ent,cell,true) -- Tell the net message to send to update the clients.

	-- Space stuff!
	local cellz = tonumber(string.sub(cell,5),10) -- Gets the z value of the cell (gets the 1 out of 0 0 1)
	if(cellz and SPACE) then
		local phys = ent:GetPhysicsObject() -- Get the physics of the object
		if (IsValid(phys) and !ent:IsPlayer() and ent:GetClass() != "prop_combine_ball") then
			if(cellz >= tonumber(SPACE)) then -- If you're above the threshold
				phys:EnableGravity(false) -- Disable gravity
			elseif(cellz < tonumber(SPACE)) then -- If you're below
				phys:EnableGravity(true) -- Enable gravity
			end
		elseif(ent:IsPlayer()) then
			if(SPACE and cellz >= tonumber(SPACE)) then -- If you're above the threshold
				ent:SetGravity(0.0001) -- Disable gravity
			elseif(cellz < tonumber(SPACE)) then -- If you're below
				ent:SetGravity(1) -- Enable gravity
			end
		end
	end
	--
end
function MapRepeat.PlayerData(ply) -- Sets up data for a new player
	maprepeat_space(SPACE,ply)
	for k,v in pairs(MapRepeat.RGen or {}) do maprepeat_rgen(k,v,ply) end -- Send RGen data to the client
	for c,t in pairs(MapRepeat.Cells or {}) do 
		for k,v in pairs(t) do
			if IsEntity(k) and IsValid(k) then
				maprepeat_cell(k,c,k.Cells and #k.Cells == 1,ply)
			end
		end
	end
	if not ply.Cells then MapRepeat.SetCell(ply,"0 0 0") end
end
function MapRepeat.ClaimWep(ent) -- Special stuff for weapons
	local ply
	if ent:IsWeapon() and !ent.Cells then -- The rest of this might need to be updated later.
		local dst = 10000
		for k,v in pairs(player.GetAll()) do
			if v:GetRealPos():Distance(ent:GetRealPos()) < dst then
				dst = v:GetRealPos():Distance(ent:GetRealPos())
				ply = v
			end
		end
	end
	if ply and ply.Cells then
		MapRepeat.SetCell(ent,ply.Cells[1]) -- Set the weapon's cell to its owner's
		return false -- Cancel ClaimWep
	end
	return true
end
function MapRepeat.SameCell(e1,e2) -- Are these two ents in the same cell?
	if !e1.Cells then 
		if e1:IsWeapon() then -- If it's a weapon run the special weapon hook.
			if MapRepeat.ClaimWep(e1) then return true end
		else
			return MapRepeat.RGen[e1] == nil
		end
	end
	if !e2.Cells then 
		if e2:IsWeapon() then
			if MapRepeat.ClaimWep(e2) then return true end
		else
			return MapRepeat.RGen[e2] == nil 
		end
	end
	local out = false
	for _,c in pairs(e1.Cells) do
		if !(MapRepeat.Cells[c] and MapRepeat.Cells[c].gen) then
			MapRepeat.GenCell(c) -- If the cell's not even valid, generate it.
		end
	end
	for _,c in pairs(e2.Cells) do
		if !(MapRepeat.Cells[c] and MapRepeat.Cells[c].gen) then
			MapRepeat.GenCell(c) -- If the cell's not even valid, generate it.
		end
	end
	for _,c1 in pairs(e1.Cells) do
		for _,c2 in pairs(e2.Cells) do
			if c1 == c2 then -- If the two entities' cells are the same
				out = true -- Return yes!
				break
			end
		end
		if out then break end -- If we have an output, break
	end
	return out
end
concommand.Add("sl_mr_gencell",function(p,c,a)
	MapRepeat.GenCell(a[1]) -- Don't worry about this.
end)
MapRepeat.AddHook("PhysgunPickup","SL_MRPickup",function(e1,e2) -- Can you pick this up with the physgun?
	if !MapRepeat.SameCell(e1,e2) then return false end -- If they're not in the same cell, don't let players pick them up.
end)
MapRepeat.AddHook("PhysgunDrop","SL_MRPickup",function(e1,e2)
	if !MapRepeat.SameCell(e1,e2) then return false end -- If they're not in the same cell, don't let players pick them up
end)
local ENT = FindMetaTable("Entity")
if !ENT.RealEyePos then ENT.RealEyePos = ENT.EyePos end -- Stack overflow prevention!
function ENT:EyePos() -- Override for EyePos()
	if self.Cells and #self.Cells == 1 then
		return MapRepeat.CellToPos(self:RealEyePos(),self.Cells[1]) -- Find the position in the cell
	else
		return self:RealEyePos() -- Return the output without causing stack overflow
	end
end
MapRepeat.AddHook("PlayerSpawn","DR_MPDeath",function(ply) -- Death hook
	if (IsValid(ply)) then
		MapRepeat.SetCell(ply,"0 0 0")
	end
end)
function MapRepeat.ApplyKeyValue(ent,k,v) -- Gets values inputted into entities
	local rep,split = {},{} -- Create a blank table
	local reference = {0,0,0}
	local c1,c2,c3 = 0,0,0
		
	local s = string.Explode(" ",v) -- Find the spaces in between the numbers we want
	if table.Count(s) > 0 then split = table.Copy(s) else split = {0,0,0} end
	if k == 'ref' then
		reference = {split[1],split[2],split[3]}
	end
	if string.sub(k,1,4) == 'cell' then -- If the keyvalue is cell (like cell1)
		local i = string.sub(k,5) -- i is the number at the end of the name, such as cell1, cell2
		
		if string.find(v,'?') or string.find(v,'%%') then -- If ? or chance
			if tonumber(split[1]) != nil then c1 = tonumber(split[1])+reference[1] else c1 = split[1] end
			if tonumber(split[2]) != nil then c2 = tonumber(split[2])+reference[2] else c2 = split[2] end
			if tonumber(split[3]) != nil then c3 = tonumber(split[3])+reference[3] else c3 = split[3] end
			local c = tostring(c1.." "..c2.." "..c3)
			local ct = MapRepeat.CellToArray(c) -- Get the values from the cell
			rep[#rep+1] = ct -- Add it to the table
		else
			local c1 = tonumber(split[1])+reference[1]
			local c2 = tonumber(split[2])+reference[2]
			local c3 = tonumber(split[3])+reference[3]
			c = tostring(c1.." "..c2.." "..c3) 
			MapRepeat.AddCell(ent,c) -- Otherwise, add the cells normally
		end
	end
	-- More space stuff!
	if k == 'space' then -- If it finds the keyvalue space
		if(v != 0 and v) then
			SPACE = v -- Global var space is the value!
		end
	end
	--
	if #rep > 0 then -- If there are ? or % entities
		MapRepeat.SetRGen(ent,rep) -- Run RGen on them
	end
end
hook.Add("EntityKeyValue","MR_KVH",MapRepeat.ApplyKeyValue)
local PHYS = FindMetaTable("PhysObj")
if !PHYS.RealWorldToLocal then -- Stack overflow prevention!
	PHYS.RealWorldToLocal = PHYS.WorldToLocal
end
function PHYS:WorldToLocal(_pos) -- Overrides WorldToLocal
	local _,pos = _,_pos
	if MapRepeat and MapRepeat.PosWrap <= 0 then
		_,pos = MapRepeat.PosToCell(_pos)
	elseif !MapRepeat then PHYS.WorldToLocal = PHYS.RealWorldToLocal end
	return self:RealWorldToLocal(pos) -- Return the output without causing stack overflow
end
if !PHYS.RealLocalToWorld then -- Stack overflow prevention!
	PHYS.RealLocalToWorld = PHYS.LocalToWorld
end
function PHYS:LocalToWorld(pos) -- Overrides LocalToWorld
	if !MapRepeat or MapRepeat.PosWrap > 0 then
		if !MapRepeat then PHYS.LocalToWorld = PHYS.RealLocalToWorld end
		return self:RealLocalToWorld(pos)
	end
	local tpos = MapRepeat.CellToPos(self:GetPos(),(self:GetEntity().Cells||{})[1])
	local out,_ = LocalToWorld(pos,Angle(0,0,0),tpos,self:GetAngles())
	return out -- Return the output without causing stack overflow
end
MapRepeat.AddHook("AllowGhostSpot","MR_GH_Ghosts",function(pos,rad) -- For GHD, where the ghost ship can be
	local s = MapRepeat.Sync
	if (pos.x < s.left+rad or pos.x > s.right-rad or 
		pos.y < s.top+rad or pos.y > s.bottom-rad or
		pos.z < s.down+rad or pos.z > s.up-rad) then return false end -- Basically, if it's in one of the cells other than the one you're in, don't allow it.
end)

if !PHYS.RealSetPos then -- Stack overflow prevention!
	PHYS.RealSetPos = PHYS.SetPos
end
function PHYS:SetPos(pos) -- Overrides SetPos
	if !MapRepeat or MapRepeat.PosWrap > 0 then
		if !MapRepeat then PHYS.SetPos = PHYS.RealSetPos end
		return self:RealSetPos(pos) -- Return the output without causing stack overflow
	end
	local cell,tpos = MapRepeat.PosToCell(pos) -- Get the cell from the position
	MapRepeat.SetCell(self:GetEntity(),cell) -- Set its cell
	self:RealSetPos(tpos) -- Set its position (without causing stack overflow)
end

if !PHYS.RealGetPos then -- Stack overflow prevention!
	PHYS.RealGetPos = PHYS.GetPos
end
function PHYS:GetPos() -- Overrides GetPos
	if !MapRepeat or MapRepeat.PosWrap > 0 then
		if !MapRepeat then PHYS.GetPos = PHYS.RealGetPos end
		return self:RealGetPos() -- Return the output without causing stack overflow
	end
	local ent = self:GetEntity()
	if SERVER and ent.Cells and #ent.Cells == 1 then
		return MapRepeat.CellToPos(self:RealGetPos(),ent.Cells[1])
	elseif CLIENT and type(MapRepeat.CelledEnts[ent]) == 'string' then
		return MapRepeat.CellToPos(self:RealGetPos(),MapRepeat.CelledEnts[ent])
	end
	return self:RealGetPos() -- Return the output without causing stack overflow
end

local VHC = FindMetaTable("Vehicle")
if !VHC.RealVSetPos then
	VHC.RealVSetPos = VHC.SetPos
end
function VHC:SetPos(pos)
	if !MapRepeat or MapRepeat.PosWrap > 0 then
		if !MapRepeat then VHC.SetPos = VHC.RealVSetPos end
		return self:RealVSetPos(pos)
	end
	local cell,tpos = MapRepeat.PosToCell(pos)
	MapRepeat.SetCell(self,cell)
	return self:RealVSetPos(tpos)
end

-- The barrel stands near the rim of an elevated panel. Its origin is
-- at the bottom of its bounds, so projection must use its actual center.
local V = {}
V.__index = V
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},V) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(v,s) return Vector(v.x*s,v.y*s,v.z*s) end
function V.__unm(v) return v * -1 end
function V:Dot(v) return self.x*v.x+self.y*v.y+self.z*v.z end
function V:Length() return math.sqrt(self:Dot(self)) end
angle_zero = {
	Forward=function() return Vector(1,0,0) end,
	Right=function() return Vector(0,-1,0) end,
	Up=function() return Vector(0,0,1) end
}
function LocalToWorld(p,_,pos) return p+pos end
function math.Clamp(n,a,b) return math.max(a,math.min(n,b)) end
function IsValid(e) return e and e.valid end
local enabled, now, traces = true, 0, 0
function CurTime() return now end
function GetConVar(name)
	assert(name=='r_shadows')
	return {GetBool=function() return enabled end}
end
EF_NOSHADOW, EF_NORECEIVESHADOW = 16, 64
RENDERMODE_NONE, MATERIAL_TRIANGLES = 10, 4
local E = {}
E.__index = E
local function entity()
	return setmetatable({valid=true,pos=Vector(100,80,60),Hull={}},E)
end
function E:GetColor() return {a=self.alpha or 255} end
function E:GetRenderMode() return self.mode or 0 end
function E:GetNoDraw() return self.hidden end
function E:IsDormant() return self.dormant end
function E:IsSolid() return not self.nonsolid end
function E:IsEffectActive(flag)
	if flag==EF_NOSHADOW then return self.disabled end
	return flag==EF_NORECEIVESHADOW and self.noReceive
end
function E:GetRealAngles() return angle_zero end
function E:RealWorldToLocal(pos) return pos-self.pos end
function E:OBBMins() return self.lo or Vector(-16,-16,-2) end
function E:OBBMaxs() return self.hi or Vector(16,16,2) end
function E:OBBCenter() return (self:OBBMins()+self:OBBMaxs())*0.5 end
local root,panel,prop,model,other = entity(),entity(),entity(),entity(),entity()
prop.lo,prop.hi = Vector(-6,-6,0),Vector(6,6,30)
local data = {S=root,shadow=model}
local target = panel
GravHull = {
	SHIPCONTENTS={[prop]=data},
	GHOSTHULLS={[panel.Hull]={S=root},[other.Hull]={S=other}},
	GetUnwrappedPos=function(e) return e.pos end
}
function GravHull.TraceLine(q)
	traces = traces+1
	assert(q.start.x==114 and q.start.y==80 and q.start.z>62)
	assert(q.endpos.z<q.start.z and not q.filter(other))
	if not q.filter(target) or q.endpos.z>62 then return {Hit=true,HitWorld=true} end
	return {Hit=true,Entity=target,HitNormal=Vector(0,0,1),HitPos=Vector(114,80,62)}
end

local draw, batches, vertices, expected, rim = nil,0,0,0,false
hook = {Add=function(event,_,fn) assert(event=='PostDrawOpaqueRenderables') draw=fn end}
render = {SetColorMaterial=function() end}
mesh = {
	Begin=function(kind,n) assert(kind==MATERIAL_TRIANGLES) batches=batches+1 expected=n*3 vertices=0 end,
	Position=function(p)
		assert(p.x>=84 and p.x<=116 and p.y>=64 and p.y<=96,'shadow overhang')
		assert(p.z>62 and p.z<63,'shadow missed deck')
		if p.x==116 then rim=true end
	end,
	Color=function(r,g,b,a) assert(a>=0 and a<=255) end,
	AdvanceVertex=function() vertices=vertices+1 end,
	End=function() assert(vertices==expected and vertices>0) end
}
dofile('lua/gravityhull/cl_deckshadow.lua')
local function project(height,changed)
	return GravHull.DeckShadow(prop,data,Vector(114,80,62+(height or 0)),angle_zero,changed~=false)
end
assert(project() and data.deckShadow.panel==panel)
local shade = data.deckShadow.alpha
draw(true,false) draw(false,true)
assert(batches==0,'shadow in depth or sky pass')
draw(false,false)
assert(batches==1 and rim)
assert(project(0,false) and traces==1,'stationary projection retraced')
assert(project(45) and data.deckShadow.alpha<shade)
assert(not project(180),'floating barrel suppressed native shadow')
target=other
assert(not project(),'unrelated panel accepted')
target=root
assert(project() and data.deckShadow.panel==root)
root.valid=false
draw(false,false)
assert(batches==1 and not project(0,false),'shadow remained after removal')
root.valid,target=true,panel
assert(project())
panel.alpha=128
assert(not project(0,false),'transparent receiver accepted')
panel.alpha=255
now=now+1
assert(project(0,false),'miss never refreshed')
for _,key in ipairs({'noReceive','nonsolid'}) do
	panel[key]=true
	assert(not project(0,false),key..' receiver retained in cache')
	assert(not project(),key..' receiver accepted by fresh trace')
	panel[key]=false
	assert(project(),'restored receiver rejected')
end
prop.disabled=true
assert(not project(0,false) and not data.deckShadow)
prop.disabled=false
assert(project())
enabled=false
assert(not project(0,false) and not data.deckShadow)
draw(false,false)
assert(batches==1)
print('PASS  deck shadow receivers, clipping, depth, lift, removal, cache and shadow toggles')

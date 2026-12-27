-- Use one horizontal axis. The physics room starts at 1000, the deck at 20.
local E = {}
E.__index = E
local function entity(x)
	return setmetatable({x=x, facing=1}, E)
end
local ship, room, ply, gun, vm = entity(20), entity(1000), entity(1001), entity(1003), entity(10)
local prop, model, proxy = entity(1040), entity(55), entity(1030)
local data = {S=ship, G=room}
local members = {[prop]={S=ship, G=room, shadow=model}}
local viewer = ply
prop.root, proxy.root, ply.target, gun.class = ship, ship, prop, 'weapon_physgun'
GravHull = {SHIPCONTENTS=members, CollisionRoot=function(e) return e.root end}
function E:IsPlayer() return self==ply end
function E:Alive() return true end
function E:IsDormant() return self.dormant end
function E:GetClass() return self.class end
function E:GetActiveWeapon() return gun end
function E:GetViewModel() return vm end
function E:ShouldDrawLocalPlayer() return false end
function E:GetAttachment(i) assert(i==1) return {Pos=self.x} end
function E:GetWeaponColor() return {x=1,y=0,z=1} end
function E:GetNW2Entity(key) assert(key=='GHBeamTarget') return self.target end
function E:GetNW2Vector(key) assert(key=='GHBeamOffset') return 2 end
function E:GetNW2Int(key, default) assert(key=='GHBeamBone') return default end
function E:RealWorldToLocal(x) return x-self.x end
function E:RealLocalToWorld(x) return self.x+self.facing*x end
E.LocalToWorld = E.RealLocalToWorld
function IsValid(e) return getmetatable(e)==E end
function LocalPlayer() return viewer end
function EyePos() return 6 end
function LerpVector(t, a, b) return a+(b-a)*t end
function CurTime() return 1 end
function Material(name) return name end
function Color(r,g,b) return {r=r,g=g,b=b} end

local hooks, settings = {}, {physgun_drawbeams=true, physgun_halo=true}
function GetConVar(key) return {GetBool=function() return settings[key] end} end
hook = {Add=function(name, id, fn) hooks[name]=fn end}
local start, hit, glow, outline
render = {
	SetMaterial=function() end,
	DrawBeam=function(a,b) assert(not hit, 'duplicate beam') start, hit = a,b end,
	DrawSprite=function(x) glow=x end
}
halo = {Add=function(list) outline=list[1] end}
dofile('lua/gravityhull/cl_physgun.lua')
local function native(target, enabled)
	return hooks.DrawPhysgunBeam(ply, gun, enabled~=false, target)
end
local function frame(from, to, highlighted)
	start, hit, glow, outline = nil,nil,nil,nil
	hooks.PostDrawTranslucentRenderables(true, false)
	hooks.PostDrawTranslucentRenderables(false, true)
	assert(not hit and not glow)
	hooks.PostDrawTranslucentRenderables(false, false)
	hooks.PreDrawHalos()
	assert(start==from and hit==to and glow==to, 'incorrect beam or glow')
	assert(outline==highlighted, 'incorrect halo target')
end

assert(native(prop)==nil) -- outside the hull
frame()
members[ply] = data
assert(native(prop, false)==nil and native(nil)==nil and native(proxy)==nil)
assert(native(prop)==false) -- suppress only the matching native beam
frame(7, 57, model) -- the visible model is behind the projected physics pose
MapRepeat = {RealEyePos=EyePos, ViewPosition=function(x) return x-10000 end}
function EyePos() return 10006 end
frame(7, 57, model) -- the camera and model are already in the view cell
EyePos, MapRepeat = MapRepeat.RealEyePos, nil
model.x, model.facing = 65, -1
frame(7, 63, model) -- follow the moving contact even if Source culls the hook
settings.physgun_drawbeams = false
frame(nil, nil, model)
settings.physgun_drawbeams, settings.physgun_halo = true, false
frame(7, 63)
settings.physgun_halo = true
viewer, ply.target = entity(0), proxy
assert(native(proxy)==false)
frame(23, 52) -- project both the remote muzzle and the collision-only proxy
function ply:GetNW2Int() return 2 end
function proxy:TranslatePhysBoneToBone(i) assert(i==2) return 5 end
function proxy:SetupBones() self.ready=true end
function proxy:GetBoneMatrix(i)
	assert(self.ready and i==5)
	return setmetatable({}, {__mul=function(_, offset) return 1060-offset end})
end
frame(23, 78) -- use the grabbed bone, not the ragdoll origin
ply.GetNW2Int = nil
proxy.root = entity(0)
assert(native(proxy)==nil)
frame()
ply.target = prop
gun.class = 'gmod_tool'
assert(native(prop)==nil)
frame()
gun.class, ply.target = 'weapon_physgun', nil
assert(native(prop)==nil)
frame()
print('PASS  localized physgun beam, contact and halo')

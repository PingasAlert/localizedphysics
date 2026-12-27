-- Simulate the camera hook chain and render-state lifetime independently
-- of Source. These tests use rotations around the vertical axis.
local V = {}
V.__index = V
function Vector(x, y, z)
	if type(x) == 'table' then return Vector(x.x, x.y, x.z) end
	return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V)
end
function V:Set(p) self.x, self.y, self.z = p.x, p.y, p.z end
function V.__sub(a, b) return Vector(a.x-b.x, a.y-b.y, a.z-b.z) end
function V.__add(a, b) return Vector(a.x+b.x, a.y+b.y, a.z+b.z) end
function V:DistToSqr(p) return (self.x-p.x)^2 + (self.y-p.y)^2 + (self.z-p.z)^2 end
local function angle(yaw) return Vector(0, yaw, 0) end
angle_zero = angle(0)
local function rotate(p, yaw)
	local s, c = math.sin(math.rad(yaw)), math.cos(math.rad(yaw))
	return Vector(c*p.x-s*p.y, s*p.x+c*p.y, p.z)
end
function WorldToLocal(pos, ang, ref, axes)
	return rotate(pos-ref, -axes.y), ang-axes
end
function LocalToWorld(pos, ang, ref, axes)
	return rotate(pos, axes.y)+ref, ang+axes
end
local function near(p, v) assert(p:DistToSqr(v)<1e-6, p.x..', '..p.y..', '..p.z) end

OBS_MODE_NONE, OBS_MODE_IN_EYE, OBS_MODE_CHASE = 0, 4, 5
local E = {}
E.__index = E
local function entity(kind, x, yaw)
	return setmetatable({kind=kind, pos=Vector(x), ang=angle(yaw), valid=true, draws=0,
		tint={r=95, g=130, b=255, a=217}, mode=1}, E)
end
function E:IsPlayer() return self.kind=='player' end
function E:IsVehicle() return self.kind=='car' end
function E:IsWeapon() return self.kind=='weapon' end
function E:GetOwner() return self.owner end
function E:GetDriver() return self.driver end
function E:GetVehicle() return self.vehicle end
function E:Alive() return not self.dead end
function E:GetViewEntity() return self.view or self end
function E:GetObserverMode() return self.modeID or OBS_MODE_NONE end
function E:GetObserverTarget() return self.target end
function E:GetRealPos() return self.pos end
function E:GetAngles() return self.ang end
E.GetRealAngles = E.GetAngles
function E:GetNoDraw() return self.hidden end
function E:GetRenderMode() return self.mode end
function E:SetNoDraw(hide) self.hidden=hide end
function E:ShouldDrawLocalPlayer() return false end
function E:GetColor() return self.tint end
function E:InVehicle() return self.vehicle ~= nil end
function E:EyeAngles() return {r=self.roll} end
function E:SetEyeAngles(ang) self.roll = ang.r end
function E:KeyDown() return false end
function E:BoundingRadius() return 15 end
function E:SetupBones() self.bones = true end
function E:DrawModel()
	assert(self.bones)
	self.draws = self.draws + 1
	if self.broken then error('broken model') end
end
local ply, root, ghost = entity('player', 1000), entity('ship', 20, 90), entity('ghost', 1000)
local function nop() end
local function active(e) return e.weapon end
function IsValid(e) return e and e.valid end
function LocalPlayer() return ply end
function CurTime() return 0 end
function FrameTime() return 0.05 end
function math.Approach(value, target, step) return math.max(target,value-step) end
local uses=0
function RunConsoleCommand(cmd) assert(cmd=='sl_external_use') uses=uses+1 end
function FrameNumber() return 1 end
function EyePos() return Vector(20, 5, 0) end
function RenderAngles() return angle(90) end
GravHull = {GetUnwrappedPos=E.GetRealPos}
local gh = GravHull
local hooks = {}
hook = {Add=function(name, id, fn) hooks[name] = fn end}
net = {Receive=nop}
function EffectData() return {SetEntity=function(self, e) self.ent=e end,
	GetEntity=function(self) return self.ent end, SetOrigin=nop} end
EFFECT = {}
util = {Effect=function(name, ed)
	assert(name=='player_rotate')
	local fx = setmetatable({valid=true, SetRenderBoundsWS=nop}, {__index=EFFECT})
	fx:Init(ed)
end}
local r, g, b, alpha, depth, errors = 0.5, 0.75, 1, 0.8, 0, 0
render = {
	GetColorModulation=function() return r, g, b end,
	SetColorModulation=function(x,y,z) r, g, b = x, y, z end,
	GetBlend=function() return alpha end,
	SetBlend=function(a) alpha = a end
}
cam = {Start3D=function() depth=depth+1 end, End3D=function() depth=depth-1 end}
function ErrorNoHalt(s) assert(s:find('broken model'),s) errors=errors+1 end
local function clean()
	assert(r==0.5 and g==0.75 and b==1 and alpha==0.8 and depth==0)
end
dofile("lua/gravityhull/cl_main.lua")
dofile("lua/effects/player_rotate/init.lua")

-- One observer and the base camera each get one turn. Simulate the
-- gamemode's FOV and weapon offsets after all non-returning hooks.
local observed, views = 0, 0
local function camera(origin, angles)
	local view = hooks.CalcView(ply, origin, angles, 72, 2, 32000)
	assert(view==nil)
	observed = observed+1
	views = views+1
	return {origin=origin+Vector(0,0,3), angles=angles, fov=72, znear=2, zfar=32000}
end
near(camera(Vector(1005), angle(10)).origin, Vector(1005,0,3))
gh.AttachShipObject(ply, false, root, ghost)
ply.roll, ply.GetActiveWeapon = 35, active
hooks.PlayerBindPress(ply, '+use', true)
hooks.PlayerBindPress(ply, '+use', false)
hooks.PlayerBindPress(ply, '-use', true)
hooks.PlayerBindPress(ply, '+use_alt', true)
assert(uses==1)
hooks.Think()
assert(ply.roll==17)
local view = camera(Vector(1005), angle(10))
assert(ply.roll==17)
hooks.Think()
assert(ply.roll==0)
near(view.origin, Vector(20, 5, 3))
near(view.angles, angle(100))
assert(observed==2 and views==2 and view.fov==72 and view.znear==2 and view.zfar==32000)
local function modelPose(old, now)
	local oldAng, nowAng = angle(10), angle(12)
	assert(hooks.CalcViewModelView({}, {}, old, oldAng, now, nowAng)==nil)
	return now+Vector(0,0,1), nowAng
end
local old = Vector(1005)
local vm, va = modelPose(old, Vector(1006))
near(old, Vector(20,5,0))
near(vm, Vector(20,6,1))
near(va, angle(102))
near(modelPose(Vector(20,5), Vector(20,6)), Vector(20,6,1))
local physicalOld = Vector(1005)
near(modelPose(physicalOld, Vector(20,6)), Vector(20,6,1))
near(physicalOld, Vector(20,5))
root.ang = angle(180)
near(camera(Vector(1005), angle(10)).origin, Vector(15,0,3))
local car, other = entity('car'), entity('player')
ply.vehicle = car
near(camera(Vector(1005), angle(10)).origin, Vector(1005,0,3))
gh.AttachShipObject(car, false, root, ghost)
near(camera(Vector(1005), angle(10)).origin, Vector(15,0,3))
ply.vehicle, ply.view = nil, other
near(camera(Vector(1005), angle(10)).origin, Vector(1005,0,3))
ply.view, ply.modeID, ply.target = nil, OBS_MODE_CHASE, car
near(camera(Vector(1005), angle(10)).origin, Vector(15,0,3))
ply.modeID = 6
near(camera(Vector(1005), angle(10)).origin, Vector(1005,0,3))
ply.modeID = 0
hooks.CalcView(ply, nil, nil)
gh.DetachShipObject(ply, false)
ply.vehicle, ply.roll = car, 30
hooks.Think()
assert(ply.roll==30)
ply.vehicle = nil
gh.DetachShipObject(car, false)

-- Simulate a tinted player switching weapons, a pre-hidden prop, a
-- vehicle with a driver, and a physical room copy.
local a, bgun = entity('weapon'), entity('weapon')
local prop, driver = entity('prop'), entity('player')
other.GetActiveWeapon, other.weapon = active, a
prop.hidden, car.driver = true, driver
gh.AttachShipObject(ghost, true, root, root)
for _,e in ipairs({other,prop,car}) do gh.AttachShipObject(e,false,root,ghost) end
local fx = gh.SHIPCONTENTS[other].effect
assert(fx:Think() and not other.hidden)
hooks.RenderScene()
assert(other.hidden and a.hidden and ghost.hidden and driver.hidden)
fx:Render()
gh.SHIPCONTENTS[car].effect:Render()
gh.SHIPCONTENTS[prop].effect:Render()
clean()
assert(other.draws==1 and a.draws==1 and car.draws==1 and driver.draws==1 and prop.draws==0)
hooks.PostRender()
assert(not other.hidden and not a.hidden and not ghost.hidden and not driver.hidden and prop.hidden)
other.weapon = bgun
hooks.RenderScene()
assert(not a.hidden and bgun.hidden)
bgun.broken = true
fx:Render()
clean()
assert(errors==1 and not bgun.hidden and not other.hidden)
hooks.RenderScene()
other.dead = true
fx:Render()
assert(not other.hidden and not bgun.hidden)
other.dead = false
hooks.RenderScene()
gh.DetachShipObject(other,false)
assert(not fx:Think() and not other.hidden and not bgun.hidden)
assert(other.tint.r==95 and other.tint.a==217 and other.mode==1)
hooks.OnReloaded()
assert(not driver.hidden and not ghost.hidden and prop.hidden)
hooks.RenderScene()
car.valid = false
gh.DetachShipObject(car,false)
assert(not driver.hidden)
hooks.ShutDown()
assert(not ghost.hidden and prop.hidden)
print('PASS  camera and viewmodel transforms, seats, spectating, weapon switches, draw errors and visibility restoration')

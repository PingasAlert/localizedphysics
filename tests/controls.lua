-- The client panel and server command should describe the same setting.
function table.Merge(target, fields)
 for key, value in pairs(fields) do target[key] = value end
end
function IsValid(ent) return ent and ent.valid end
local commands, controls, messages = {}, {}, {}
concommand = {Add = function(name, callback) commands[name] = callback end}
language = {Add = function() end}
local tool = "lua/weapons/gmod_tool/stools/localphysics.lua"
SERVER, CLIENT, TOOL = false, true, {}
dofile(tool)
TOOL.BuildCPanel({AddControl = function(_, kind, data)
 if data.Command then controls[data.Command] = data end
end})
local gravity = assert(controls.localphysics_gravity)
assert(TOOL.ClientConVar.gravity == 100 and gravity.Min == 0 and gravity.Max == 500)
assert(gravity.Label:lower():find("player"))
assert(gravity.Description:lower():find("player gravity only", 1, true))
SERVER, CLIENT, TOOL = true, false, {}
dofile(tool)
local help = assert(commands[controls.ghd_help.Command])
help(nil)
help({valid = true, ChatPrint = function(_, message) messages[message] = true end})
assert(messages[gravity.Description])
print("PASS  player gravity settings and matching tool panel and chat help")

-- Shots stay on the engine's normal path even for a player in a hull.
for _, server in ipairs({true, false}) do
 SERVER, CLIENT = server, not server
 local ship, ghost, shooter = {valid=true}, {valid=true}, {valid=true}
 local calls, bullet = 0, {}
 local function native(ent, data)
  assert(ent == shooter and data == bullet)
  calls = calls + 1
 end
 local entity = {FireBullets = native}
 setmetatable(shooter, {__index = entity})
 function FindMetaTable(name) assert(name == "Entity"); return entity end
 hook = {Add = function(event) assert(event ~= "EntityFireBullets") end}
 ents, GravHull = {}, {SHIPS = {}, SHIPCONTENTS = {}}
 dofile("lua/gravityhull/sh_entityoverrides.lua")
 if server then
  shooter.InShip = ship
  GravHull.SHIPS[ship] = {MainGhost = ghost}
 else
  GravHull.SHIPCONTENTS[shooter] = {S = ship, G = ghost}
 end
 assert(GravHull.HullFrame(shooter) == ship)
 assert(entity.FireBullets == native and not entity.RealFireBullets and not GravHull.EntityFireBullets)
 shooter:FireBullets(bullet)
 assert(calls == 1)
end
print("PASS  native firing remains untouched on client and server")

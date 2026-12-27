# Testing Gravity Hull Designator

## Local regression suite

Run `python tests/run.py` from the repository root with Python 3.8 or newer and Lua 5.4 (`lua` and `luac`) on PATH.

The runner converts the GLua operators and comments used here in a temporary directory. It parses the addon files and runs the following scripts against simulated engine calls.

- `maps.lua` runs on both realms with Infinite Maps disabled, with no repeat entity, with invalid bounds and with valid bounds. It checks trace composition and collision decisions.
- `hulls.lua` covers placement, editing, transfers, collisions, parented seats, gravity, ragdolls, stock and queued pastes, rollback and removal. It also injects errors and counts the work performed by the server hooks.
- `controls.lua` compares help with the player gravity slider and checks that a single shot still calls the original firing function once on each realm.
- `sync.lua` simulates clients joining during play. It checks a 72-object snapshot, delayed visibility, index reuse, a full update and undo during delivery.
- `spatial.lua` checks both realms for same-tick movement, trigger flags, angles, cursor aim, trace length and sphere queries.
- `tools.lua` checks dispatch, denied actions, rotated anchors, Wire Hydraulic endpoints, failed constraints and preservation of arguments and return values.
- `views.lua` checks camera and viewmodel poses, weapons, seats, spectating, prop lighting and shadows, material overrides and cleanup after drawing failures.
- `deck.lua` covers contact shadows on the hull's own panels, edge clipping, lifting, visibility, caching and shadow settings.
- `physgun.lua` checks beam placement on the visible prop, physics bones and collision copies, local and remote muzzles, halo settings and the return to native drawing.
- `performance.lua` checks the optional sampling helper with simulated clocks.
- `traces.lua` exercises repeated line, hull, entity and quick traces across seams, including corners, filters, reused output tables and moving hulls.
- `repeat_sync.lua` simulates joins during continuous movement, delayed entities, index reuse, disconnect, cleanup callbacks and gravity restoration.
- `crossings.lua` reads the six boundary brushes from the bundled map and simulates two vehicles crossing together with occupants, cargo, wheels and weapons.
- `cells.lua` reads the bundled map's rules and checks signed coordinates, delayed generation, cache limits, 26 distinct neighbors and rendering cleanup.

## In-game checks pending

Use a clean Sandbox session with one copy of the addon. The server and clients must use matching code because the ship message format changed. Check both consoles for errors during each run.

1. **Startup** — Cold-start `gm_construct`. Use the tool and check ordinary traces before and after designating a room. Repeat with `AllowMapRepeat` turned on in the autorun file. On an ordinary map the repeater should remain inactive. Restore the default afterward.
2. **Placement** — Click one end of a long welded room. Check that the whole floor supports the player. Try an oversized build, then a normal room. The failed attempt should report an error and leave no undo entry or copies.
3. **Collision** — Rotate a moving room and walk between two hulls. Check the floor, a hinged door, an NPC walking out and an unrelated prop near the hidden copy. Watch for bouncing or stale contacts.
4. **Removal** — In separate runs, undo with someone inside, remove a hidden copy, delete the root, respawn, disconnect and clean up the map. Check position, gravity and controls. Undo should preserve the build. After full removal, check that the hull and proxy tables and thaw timers return to baseline.
5. **Multiplayer** — Join a moving occupied ship from outside its visibility area. Approach, enter, leave and reconnect. Repeat with an undo during loading. Both clients should see each occupant once, with normal visibility and camera control after exit.
6. **Editing** — Rotate the room, replace a panel without changing the total count and re-weld one panel at a new offset. Turn a wall into a hinged door. Check floor direction and single-prop mode after each change.
7. **Aiming and queries** — Compare the cursor and center aim with the context menu open inside and outside the room. Check a trigger touch and a sphere touching only the tip of a long prop.
8. **Tools** — Exercise left click, right click and reload with allowed and denied targets. Weld, rope and attach hydraulics through a doorway. Undo each operation. Confirm that a failed operation leaves subsequent tools working.
9. **Seats** — Start with non-default player gravity. Test a denied entry, a chair inside the room and a vehicle outside it. Turn away during delayed use. Exit, die, respawn and undo with both ordinary and zero hull gravity.
10. **Physics** — Carry a custom-mass prop and a ragdoll through a turning doorway. Check denied pickup, freeze, unfreeze, drop and disconnect. Compare each bone's mass, motion and collisions and check that resting props stay asleep.
11. **Camera** — At 90° and 180° roll, aim down sights, enter a vehicle, spectate and switch to an external camera. Verify that the FOV and viewmodel offsets survive and a second camera hook runs once per view.
12. **Drawing** — Have a second player watch a tinted prop, NPC, driver and player switching weapons. Undo underwater. Check the dropped weapons, tint, fog and water in the following frames.
13. **Performance** — Compare the four cases below. Repeat creation and undo 20 times, then check that copy counts return to zero.
14. **Prop shadows** — Enable shadows and place two oil drums on a raised, flat hull panel on `gm_construct`. Walk toward and away from the panel. Check that each drum has a soft contact shadow on the panel and that only the panel casts a shadow onto the ground below. Lift one drum, move it to the edge, rotate the panel, disable and re-enable shadow casting, then undo. Check for lingering or doubled shadows. The contact shadow approximates the prop's footprint and fades with height.
15. **Prop lighting** — Repeat the oil drum comparison in a dim room. Check the top and sides of the drum before entry, inside the hull, after turning and after exit. They should respond to the light at the visible position even with shadow casting disabled. Apply a tint and a material override, then clear them. Watch for flicker or a second model. Props with a custom `RenderOverride` keep their own drawing code.
16. **Physgun targeting** — From outside an open platform, aim horizontally at a resting drum with sky behind it. Press primary fire, lift the drum and release. Switch to the other drum and press immediately. Repeat from 110 and 350 units away, looking down toward the panel and standing on the panel. The first press should grab only the closest visible drum. Block the shot with a wall and check that a recent grab cannot bypass it or a denied pickup.

17. **Physgun beam** — Stand on a localized platform and grab a barrel off-center. Lift it and turn the platform while holding it. The beam should stay on the same spot on the visible barrel, even when facing away from the hidden room. Release, then grab another barrel. Check that the old beam and outline disappear. Repeat outside the hull and with `physgun_drawbeams` and `physgun_halo` toggled separately.

## Infinite Maps

These in-game checks are pending. In a separate test copy, set `AllowMapRepeat` to `true` in [the loader](../lua/autorun/gravityhull_init.lua). Restart with matching code on the server and both clients. Load the bundled `gm_flatinfinite` map and check both consoles throughout. Restore the default after testing.

14. **Traces** — Reuse the same line, hull, entity and quick trace inputs on both sides of a boundary at ±13,824. Check the original vectors, mask, collision group, hit position, fraction and output table. Try no filter, one entity, entity and class lists, a callback and a whitelist. Aim inside and outside a moving hull in a nonzero cell. Repeat with StormFox 2 enabled.
15. **Joining and cleanup** — Move props across cells while a second client joins slowly. Disconnect during loading and reconnect. Check for a single spawn, finite positions and correct membership when entities become visible. Clean up with a callback and confirm it runs once. Switch to `gm_construct` and check that ordinary traces and physics work.
16. **Vehicles** — Move a stock jeep, a parented seat, a passenger and constrained cargo across each of the six faces and back. Repeat with two vehicles close together and with an occupied hull. Check speed, heading, wheel alignment, weapons and each occupant's cell. Each group should move once per crossing.
17. **Cells** — Compare both clients' roads at ±20 along each horizontal axis. Inspect negative cells and count 26 unique neighbors per drawing pass. Start with custom player gravity and a prop with gravity disabled. Travel from `10 10 9` to `10 10 10` and back, then verify both original settings.

The server sends up to 32 rows per client per tick. Longer rule lists use fragments of up to 16 rules. A trace examines at most 256 candidate cells to bound work on very long sweeps or unusually small maps. If it reaches that limit, its result covers only the tested portion.

## Addon compatibility

The automated suite uses stand-ins for engine calls and does not require third-party addons. These additional source checks ran separately under Lua with simulated engine calls. The GMod scripts came from a build marked `2026.04.29`. No live map or multiplayer session was running.

| Integration | Version or source | Result and scope |
| --- | --- | --- |
| StormFox 2 | [2.74, revision 77398bf](https://github.com/Nak2/StormFox2/blob/77398bf6776d82c7c4006c8155836de8e154dea7/lua/stormfox2/lib/sh_downfall.lua#L223-L311) | The cached rain trace originally used world X = 14,000 in the native call. With the bundled map's bounds, the same outside sample now traces at −13,648 and returns X = 14,000 on both realms. This covers functions cached after Gravity Hull loads. |
| [LVS](https://steamcommunity.com/sharedfiles/filedetails/?id=2912816023) or LFS | No installed framework build tested | Simulated nested pods, multiple occupants entering and leaving a hull, delayed seat switches, denied use and a selector that handles use itself. Framework behavior needs a live check. |
| Wiremod | [160250458](https://steamcommunity.com/sharedfiles/filedetails/?id=160250458) manifest `3626194100487758988` and [3066780663](https://steamcommunity.com/sharedfiles/filedetails/?id=3066780663) manifest `2080352391881185898` | Both Hydraulic tools resolved two endpoints inside a moving hull through their outside proxies. The first two clicks preserved bones and anchors, created the fixed option's Elastic and Slider and registered undo. Controller placement remains untested. |
| Sandbox and [Advanced Duplicator 2](https://steamcommunity.com/sharedfiles/filedetails/?id=773402917) | Stock Paste and AD2 1.1.0 revision 51, manifest `1668729081203769662` | Exercised the stock paste and AD2 queue routines with a two-prop exterior build. Each restored one hull after the weld. Removing the pasted originals left zero hidden copies. |

### In-game checks for items 18 and 19

Start on `gm_construct` with Gravity Hull alone. Repeat the relevant stock case with one integration and its required dependencies. Restart between combinations. Record the game branch and build, Gravity Hull commit, addon IDs and versions, map, realm, inside or outside position, expected and actual result and the first console error or “none”. Repeat with a second player.

1. **Weather** — Run rain under open sky and a roof. Check from outside and inside a moving room. Repeat near ±13,824 on `gm_flatinfinite` with [map repetition enabled](#infinite-maps). Check again after cleanup.
2. **Seats** — Compare a stock chair with a parented passenger pod. Move the chassis into and out of a room, switch seats and exit in both directions. Deny one entry. Each occupant should move once and recover their original gravity. Test with the framework's seat selector active.
3. **Wiremod** — Compare a stock hydraulic with a fixed Wire Hydraulic. Select two props through the doorway, move the room between clicks, place and operate the controller and undo. Check for a displaced anchor, extra constraint or leftover controller.
4. **Duplication** — Designate a welded room with a hinged door, a distinctive floor, 47 units of open floor height and 200% player gravity. Copy the real build. Rotate and paste away from the original, enter and check the floor and gravity. Expect one additional hull. Undo and compare copy counts with the baseline using [the sampler](#performance-sampling). Repeat in single-prop mode, with a cancelled paste and with the tool denied. Repeat with AD2 at a slow paste rate.
5. **Gravity and firing** — Recreate the hull at 0%, 100% and 200%. Compare a player, NPC and loose prop. Only the player's gravity multiplier should change. Verify restoration on exit and undo. Compare ordinary single shots and damage attribution with stock Sandbox. This branch adds no cross-hull shooting or inertia controls.

## Performance sampling

For a clean test session, install [ghd_performance](ghd_performance) as a separate test addon. Its early autorun file counts Lua line and hull traces, including calls from other addons. Keep it installed for all comparison runs. It stays outside the main addon's Lua directory.

Run `ghd_sample_server` from the server console and `ghd_sample_client` from the client console. Each logs ten seconds of mean and maximum wall-clock intervals, traces and final counts. The server reports failed updates during the window. Frame and tick intervals include other game work and do not isolate CPU time spent in this addon.

Use the same map, view, player count and settings across runs. Compare the sampler alone, Gravity Hull idle, one occupied hull and five occupied hulls. Verify visibility from a distant camera as well as from inside. Remove the test addon and restart after testing.

The simulated server test runs 60 updates with a single panel and one player per active hull. These counts describe the test fixture only. Live timing measurements are pending.

| Occupied hulls | Eye traces | Nearby searches | Rigid copies |
| ---: | ---: | ---: | ---: |
| 0 | 0 | 0 | 0 |
| 1 | 120 | 11 | 1 |
| 5 | 600 | 55 | 5 |

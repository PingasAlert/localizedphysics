# Testing Gravity Hull Designator

## Local regression suite

Run `python tests/run.py` from the repository root with Python 3.8 or newer and Lua 5.4 (`lua` and `luac`) on PATH.

The runner converts the GLua operators and comments used here in a temporary directory. It parses the addon files and runs the following scripts against simulated engine calls.

- `maps.lua` runs on both realms with Infinite Maps disabled, with no repeat entity, with invalid bounds and with valid bounds. It checks trace composition and collision decisions.
- `hulls.lua` covers placement, editing, rollback, transfers, collisions, seats, gravity, ragdolls and repeated removal. It also injects errors and counts the work performed by the server hooks.
- `sync.lua` simulates clients joining during play. It checks a 72-object snapshot, delayed visibility, index reuse, a full update and undo during delivery.
- `spatial.lua` checks both realms for same-tick movement, trigger flags, angles, cursor aim, trace length and sphere queries.
- `tools.lua` checks dispatch, denied actions, rotated anchors, failed constraints and preservation of arguments and return values.
- `views.lua` checks camera and viewmodel poses, weapons, seats, spectating and cleanup after drawing failures.
- `performance.lua` checks the optional sampling helper with simulated clocks.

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

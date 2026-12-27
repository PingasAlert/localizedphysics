# Testing Gravity Hull Designator

## Local regression suite

Run `python tests/run.py` from the repository root with Python 3.8 or newer and Lua 5.4 (`lua` and `luac`) on PATH.

The runner converts the GLua operators and comments used here in a temporary directory. It parses the addon files and runs three scripts against simulated engine calls.

- `maps.lua` runs on both realms with Infinite Maps disabled, with no repeat entity, with invalid bounds and with valid bounds. It checks trace composition and collision decisions.
- `hulls.lua` covers placement limits, rotated bounds, allocation failures, undo, transfers, collision pairs, lost copies, respawn, disconnect and repeated removal.
- `sync.lua` simulates clients joining during play. It checks a 72-object snapshot, delayed visibility, index reuse, a full update and undo during delivery.

## In-game checks pending

Use a clean Sandbox session with one copy of the addon. The server and clients must use matching code because the ship message format changed. Check both consoles for errors during each run.

1. **Startup** — Cold-start `gm_construct`. Use the tool and check ordinary traces before and after designating a room. Repeat with `AllowMapRepeat` turned on in the autorun file. On an ordinary map the repeater should remain inactive. Restore the default afterward.
2. **Placement** — Click one end of a long welded room. Check that the whole floor supports the player. Try an oversized build, then a normal room. The failed attempt should report an error and leave no undo entry or copies.
3. **Collision** — Rotate a moving room and walk between two hulls. Check the floor, a hinged door, an NPC walking out and an unrelated prop near the hidden copy. Watch for bouncing or stale contacts.
4. **Removal** — In separate runs, undo with someone inside, remove a hidden copy, delete the root, respawn, disconnect and clean up the map. Check position, gravity and controls. Undo should preserve the build. After full removal, check that the hull and proxy tables and thaw timers return to baseline.
5. **Multiplayer** — Join a moving occupied ship from outside its visibility area. Approach, enter, leave and reconnect. Repeat with an undo during loading. Both clients should see each occupant once, with normal visibility and camera control after exit.

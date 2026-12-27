# Gravity Hull Designator

Use the same addon version on the server and clients. This branch includes the stability, Sandbox and Infinite Maps fixes, plus changes for duplicators, passenger seats and weather traces.

## Using the tool

Choose a floor and gravity setting, then left-click a physics prop. Right-click a panel to remove its hull. **Player gravity** affects players only. Set it to 0% for near-zero gravity, 100% for normal or 200% for double. NPCs and loose props keep their existing gravity. Cross-hull gunfire and adjustable inertia are unsupported.

For a new Sandbox or Advanced Duplicator 2 copy, include the prop you originally designated and its constraints. The real prop stores the settings. Pasting rebuilds the hidden room after the constraints are ready. Undo the paste to remove it. Older saves without hull settings need a fresh designation. Automatic restoration requires a player with permission to use the tool.

Infinite Maps stays **off by default** in [the loader](lua/autorun/gravityhull_init.lua). See the [regression suite](tests/README.md), [addon compatibility checks](tests/README.md#addon-compatibility) and [repeat-map checklist](tests/README.md#infinite-maps). Live testing is pending.

## Original credits

Disclaimer:
I, David Ralphsky, do not take any credit for this collection of files or the code therein. All credit goes to SuperLlama, who wrote the original code. I worked on fixing it, but take no credit, so don't ask if I wrote the code, I didn't. I simply uploaded it to github.

Thread:
https://facepunch.com/showthread.php?t=1488775&p=49370998

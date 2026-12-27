# Gravity Hull Designator

This branch includes the core stability and Sandbox fixes, plus experimental Infinite Maps support. Infinite Maps stays **off by default** in [the loader](lua/autorun/gravityhull_init.lua).

Use matching addon versions on the server and clients. On repeat maps, clients wait for valid bounds and an initial cell snapshot. Traces can cross cell boundaries, vehicles move with their attached parts and the bundled map retains all its road rules.

See the [regression suite](tests/README.md) and [Infinite Maps checklist](tests/README.md#infinite-maps) for test setup and limits. Live multiplayer testing and [performance measurements](tests/README.md#performance-sampling) are pending.

## Original credits

Disclaimer:
I, David Ralphsky, do not take any credit for this collection of files or the code therein. All credit goes to SuperLlama, who wrote the original code. I worked on fixing it, but take no credit, so don't ask if I wrote the code, I didn't. I simply uploaded it to github.

Thread:
https://facepunch.com/showthread.php?t=1488775&p=49370998

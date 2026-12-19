# Xbox controller bridge for Apple silicon

This standalone library reads one physical Xbox controller through Apple’s
GameController framework. It reports both sticks, triggers, D-pad directions
and named buttons through the [C interface](SkaterXLGameController.h). With
zero or multiple eligible controllers, the bridge reports neutral input.

From this directory on an Apple silicon Mac with Xcode or its command line
tools installed, run the following commands.

```sh
make
make check
```

The ARM64 library and test programs stay in `build/`. Both checks run offline.
The first exercises connection changes without hardware. The second reads
snapshots for three seconds and checks thread safety and cleanup. It temporarily
enables background controller events for the test process and restores the
previous setting on exit. Results print as JSON. Look for zero `failures` in
both reports and zero `invalidReads` in the second.

To test device detection, connect one Xbox controller before running the
checks. Look for `eligibleXboxCount` equal to 1 under `observed`. Without a
controller, the checks still exercise the interface and disconnected state,
but cannot confirm physical button input. They do not send input to other
apps or change system settings.

The toolkit includes no game files, Unity project, or game-specific input
adapter. Building the library alone does not install or patch a game.

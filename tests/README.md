# Regression test harness

Entry point:

    cd(<repoRoot>)
    addpath('tests'); addpath('tests/utils'); addpath('tests/fixtures');
    results = runAllTests();

## Tag-based filtering

    runAllTests('Tags', {'Core'})              % fast smoke tests only
    runAllTests('Skip', {'ROS2PiRuntime','ROS2WSL'})  % dev iteration
    runAllTests('Tags', {'NewFeature'})        % just the seg-repo additions
    runAllTests('Tags', {'BrickSdf'})          % brick SDF build/load smoke only
    runAllTests('Tags', {'SimControlState'})   % state/pause/reset, including camera startup
    runAllTests('Tags', {'Examples'})          % shipped example models (about 2 min)

## Tags

- `Core`, `CommandInputs`, `SensorOutputs`, `XmlCache`
- `BrickSdf`
- `SimControlState` (includes two-camera keyframe/full-state initialization,
  initial pause, reset, repeated runs, and None/Local/Global visualization)
- `Rendering`, `RenderOff`, `RGB`, `Depth`, `Seg`, `Combo`
- `Examples`, `Gen3` (the Kinova Gen3 + Robotiq 2F-85 pick example), `ROS2`
  (needs ROS Toolbox but no ROS 2 host)
- `ROS2WSL`, `ROS2Linux`, `ROS2Runtime`, `ROS2PiRuntime`
- `NewFeature`, `PerCameraResolution`, `SegmentationIDs`, `SegmentationVideo`, `Xacro`

## Example baselines

`t_Examples` runs every model in `examples/` (through `utils/exampleRun.m`)
for a short stop time with pacing off and Video Viewers commented out. It
checks the behavior each example demonstrates, a wall-time budget, and
summary metrics: final sensor and state values, image channel means, depth
ranges and segmentation label counts. These are compared with
`baselines/examples_<MuJoCo version>.json`. Physics must match to 1e-6;
image metrics allow 2 intensity units and depth 5 mm for other GPUs and
drivers. It also checks that every example is saved without a user name,
uses a library-linked Plant with a path-independent MJCF name, a
fixed-step discrete solver and a finite stop time (except the
`mj_monitorTune*` tuning examples), and has no open Video Viewer (except
`mj_monitorTune_ROS`).

After an intended behavior change or a MuJoCo upgrade, regenerate the
baseline for the installed version and review the drift it prints against
the newest older-version baseline before committing:

    updateExampleBaselines()                       % all examples
    updateExampleBaselines({'mj_gen3_robotiq'})    % re-record one example

`ROS2Linux` and `ROS2PiRuntime` are hardware-gated. They skip when ROS 2 prefs,
device profiles, or the target hardware are unavailable, but they are expected
to pass end-to-end on configured lab targets. The Pi runtime test builds,
deploys, launches the generated node in normal simulation mode with external
mode off, and validates changing `/block_camera` and `/arm_imu` messages.

New-feature tests are expected to fail / be skipped before their
corresponding integration phase lands.

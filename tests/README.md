# Regression test harness

Entry point:

    cd(<repoRoot>)
    addpath('tests'); addpath('tests/utils'); addpath('tests/fixtures');
    results = runAllTests();

Test classes use `t_*.m`. Discovery is strict: an invalid class or test
parameter fails the run instead of silently excluding that class.

## Tag-based filtering

    runAllTests('Tags', {'Core'})              % fast smoke tests only
    runAllTests('Skip', {'ROS2PiRuntime','ROS2WSL'})  % dev iteration
    runAllTests('Tags', {'NewFeature'})        % just the seg-repo additions
    runAllTests('Tags', {'BrickSdf'})          % brick SDF build/load smoke only
    runAllTests('Tags', {'SimControlState'})   % state/pause/reset, including camera startup
    runAllTests('Tags', {'Examples'})          % shipped example models (about 2 min)

## Tags

- `Core`, `CommandInputs`, `SensorOutputs`, `XmlCache`
- `Compatibility` (accelerometer gravity, UTF-8 XML/include/mesh paths, XML diagnostics)
- `Performance` (explicit opt-in; excluded unless `Tags` includes `Performance`)
- `BrickSdf`
- `SimControlState` (includes two-camera keyframe/full-state initialization,
  initial pause, reset, repeated runs, None/Local/Global visualization, and
  pipelined startup/reset while paused; physics-substep clock/state
  equivalence and invalid-count checks)
- `Responsiveness` (programmatic Simulink pause/continue/stop on a paced sample)
- `Rendering`, `RenderOff`, `RGB`, `Depth`, `Seg`, `Combo`
- `ImageLayout` (packed raw slices versus parser outputs, upright markers,
  mixed resolutions, perspective/orthographic metric depth, MSAA-off
  segmentation IDs, invalid MSAA parameter rejection, and Auto/Direct
  readback equivalence at odd camera resolutions; a moving marker verifies
  one-camera-period pipelined latency for both projections)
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

## Rendering benchmarks

    addpath('tests/perf')
    timings = bench_render(Repeats=3)
    runAllTests('Tags', {'Performance'})

The benchmark uses a clean plant with terminated outputs, then adds parsers
without image logging. It covers RGB/depth/segmentation combinations,
320x240, 640x480 and mixed resolutions, slower cameras, and local visualization.
Initialization and execution timings are separate; compare execution
milliseconds per physics sample in fresh MATLAB processes on the same
GPU/driver. The performance tests use a generous desktop regression budget,
not a real-time guarantee or a substitute for application profiling.

For a faster physics loop with slower cameras:

    bench_render(Cases={'no_cameras','all3_320','parsed_320'}, ...
        PhysicsTimestep=0.002, StopTime=10, Repeats=3)

`PhysicsTimestep` changes a temporary copy of the dummy MJCF, not the
shipped asset. At 2 ms physics and 100 ms cameras, the measured costs were
0.039 ms/sample without cameras, 0.334 with image ports, and 0.338 with
parsers (`results/camera-rate-4.0.0.csv`). The approximately 0.004 ms parser
increment does not justify changing native S-function scheduling: the
Plant's existing Rate Transition blocks already run image consumers at
`cameraSampleTime`. These are average throughput numbers, not per-step
latency bounds.

The native `native/test_pixel_readback.cpp` capability check verifies that
missing OpenGL entry points select the Direct fallback without requiring a
graphics context. Compile it with the same C++17, MuJoCo and GLFW include/
library configuration as the blockset. `ImageLayout` then exercises both
readback paths through real cameras, including depth inversion and BGRA
channel packing. The package includes the benchmark/native-test folders
and README media alongside the source header.

The native `native/test_runtime_config.cpp` probe verifies generated-runtime
value parsing without a model or graphics context.
The native `native/test_mujoco_error.cpp` probe calls `mju_error` directly
and must exit normally after translating it to `MuJoCoFatalError`. Run it
in a fresh process so a regression terminates only the probe, not MATLAB.

Compare readback methods with `bench_render(ReadbackMode="Auto")` and
`bench_render(ReadbackMode="Direct")`. Paired development-GPU results were
11.14/11.03 ms/sample for RGB 640x480, 17.58/17.43 for depth, and
48.03/48.01 for the parsed mixed-resolution case (Auto/Direct,
`results/readback-comparison-final.csv`). Differences are within run-to-run
variation, so Direct remains the default. Run WSL code-generation checks
in a fresh MATLAB process to avoid state/cache contamination from camera tests.

`bench_render(CameraMode="Pipelined", PhysicsTimestep=0.002)` measures the
opt-in snapshot pipeline. At 2 ms physics / 100 ms cameras, parsed 320x240
execution measured 0.316 ms/sample synchronous versus 0.261 pipelined.
The moving-marker tests check exact one-camera-period latency, not just
throughput; startup and reset intentionally prime a fresh frame immediately.

Initial 4.0 baseline and event-driven wakeup results on Windows/MATLAB R2025a
with the development GTX 580 (three runs, 10 simulated seconds, 0.1 s
physics samples):

| Case | Baseline ms/sample | Event-driven ms/sample |
|---|---:|---:|
| No cameras | 0.057 | 0.059 |
| RGB, two 640x480 cameras, no parsers | 21.97 | 11.84 |
| RGB + depth + segmentation, two 320x240 cameras, no parsers | 21.05 | 13.56 |
| All three outputs, 1280x720 + 640x480, no parsers | 37.51 | 32.13 |
| Same mixed resolutions with all six parsers | 154.69 | 134.09 |
| Mixed resolutions with parsers, camera interval 1 s | 22.27 | 20.63 |

The full timing table is saved locally as
`results/render-4.0.0-before.csv` and `results/render-4.0.0-wakeup.csv`;
generated reports are not committed. These results only cover render
wakeups.

After native image packing and optimized MEX compilation, the targeted
three-run measurements are:

| Case | Native layout + optimized build ms/sample |
|---|---:|
| RGB, two 640x480 cameras, no parsers | 14.84 |
| All three outputs, two 320x240 cameras, no parsers | 16.04 |
| All three outputs, 1280x720 + 640x480, no parsers | 49.35 |
| Same mixed resolutions with all six parsers | 48.63 |

These are in `results/render-4.0.0-native-layout-tiled.csv`. The initial
baseline and wakeup-only measurements used the former unoptimized `-g`
MEX configuration. Packing adds CPU work for raw-only consumers, but
removes the larger parser reformatting cost. Normal builds are optimized;
use `gmake debug` explicitly when debugging native code. These measurements
precede the shared-context step below; readback optimizations remain pending.

The shared-context step passed 44 rendering/example/state checks and the
independent camera-pose checks. Its full matrix is in
`results/render-4.0.0-shared-context.csv`: RGB 640x480 is 11.67 ms/sample,
segmentation-only 640x480 is 10.27, mixed-resolution raw images are 47.96,
and the parsed mixed-resolution case is 42.08. Each camera refreshes
headlights as well as its pose; image tolerances and baselines are unchanged.

`ROS2Linux` and `ROS2PiRuntime` are hardware-gated. They skip when ROS 2 prefs,
device profiles, or the target hardware are unavailable, but they are expected
to pass end-to-end on configured lab targets. The Pi runtime test builds,
deploys, launches the generated node in normal simulation mode with external
mode off, and validates changing `/block_camera` and `/arm_imu` messages.

New-feature tests are expected to fail / be skipped before their
corresponding integration phase lands.

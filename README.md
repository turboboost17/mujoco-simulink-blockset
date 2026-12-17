# Simulink Blockset for MuJoCo Simulator 

This repository provides a Simulink&reg; C-MEX S-Function block interface to the [MuJoCo&trade; physics engine](https://mujoco.org/).

![Kinova Gen3 arm with a Robotiq 2F-85 gripper picking up and lifting a red cube](images/gen3_pick.gif)

*[`mj_gen3_robotiq`](examples/mj_gen3_robotiq.slx): a Kinova Gen3 with a Robotiq 2F-85 gripper picks up a cube, seen through the model's overview camera ([1280×720 MP4](images/gen3_pick.mp4)).*

Useful for,
1. Robot simulation (mobile, biomimetics, grippers, robotic arm)
2. Development of autonomous algorithms
3. Camera (RGB, Depth, Segmentation) rendering
4. Parametric MuJoCo SDF assets such as studded bricks loaded through engine plugins

## Installation Instructions

### MathWorks&reg; Products (https://www.mathworks.com)

- MATLAB&reg; (required)
- Simulink&reg; (required)
- Computer Vision Toolbox&trade; (optional)
- Robotics System Toolbox&trade; (optional)
- Control System Toolbox&trade; (optional)
- Simulink&reg; Coder&trade; (optional)
- ROS&reg; Toolbox&trade; (optional)

MATLAB R2024b or newer is recommended. Install MATLAB with the above products and then proceed to set up MuJoCo blocks.
- MuJoCo 4.1.0
- GLFW 3.3.7 (3.4 optional)

*Note - You will need to rebuild the S-Function when using a source checkout because the repository does not track generated binary files.*

When upgrading MuJoCo, restart MATLAB before installing and rebuilding.
All MEX files, plugins and generated ROS 2 executables must use the same
SDK; replacing only the runtime DLL/shared object is not supported.
The installer verifies the pinned MuJoCo archive SHA-256 before extraction.
See the [4.1 upgrade notes](ROADMAP.md#mujoco-41-upgrade-notes) for migration
and validation details.

## Release Tags

Release tags use `M.m.p.r`, where `M.m.p` is the bundled MuJoCo runtime
version and `r` is the blockset subrelease for that same runtime. For example,
`3.12.0.0` is the first blockset release built on MuJoCo 3.12.0, while
`3.12.0.1` would be a blockset-only patch without changing MuJoCo. These are
Git release identifiers; `install.m` remains the source of truth for the
runtime version it downloads.

Dependent projects can query and enforce the release from MATLAB:
`v = mujocoBlocksetVersion()` returns the release tag, the MuJoCo runtime
version and the blockset root, and `mujocoBlocksetVersion('3.12.0.0')` errors
with `mujoco:blockset:VersionTooOld` when this checkout is older. Bump the
release string in `tools/mujocoBlocksetVersion.m` with each release tag.

For source checkouts, `install` now also attempts to build and install the bundled parametric brick SDF plugin into the active MuJoCo runtime. If a C++ toolchain is not configured yet, `install` warns and you can finish that step later with `mex -setup c++` followed by `build_brick_sdf_plugin`.

### Simulink Blockset for MuJoCo
    
- (Linux users) Install GLFW library from Ubuntu terminal
    
    `sudo apt update && sudo apt install libglfw3 libglfw3-dev`
- Download the latest release of this repository (MATLAB Toolbox - MLTBX file)
- Open MATLAB R2022b or higher and install the downloaded MATLAB Toolbox file
- Run the setup function packaged in the toolbox. MuJoCo (and GLFW for Windows users) library is downloaded and added to MATLAB path.
    
    `>>mujoco_interface_setup`
- (Linux users) The default pathdef.m is likely not saveable in Linux. Save pathdef.m to new location as given in this [MATLAB answer](https://www.mathworks.com/matlabcentral/answers/1653435-how-to-use-savepath-for-adding-path-to-pathdef-m-in-linux).
    `savepath ~/Documents/MATLAB/pathdef.m`
    
## Usage
`>>mj_gettingStarted`
    
Open the example model and run it in normal simulation mode.

If the installation is successful, you should see a pendulum model running in a separate window. The IMU quaternion is shown on the Display block, and the last camera frames are logged to `out.rgbCamera`, `out.rgbPerspective`, `out.depthPerspective` and `out.segPerspective`. The Video Viewer chains (Computer Vision Toolbox) are commented out; uncomment one to watch a camera live.

![mj_gettingStarted block diagram: a step command drives the MuJoCo Plant, whose sensor, RGB, depth and segmentation outputs feed the parser blocks and To Workspace logs](images/gettingStarted_diagram.png)

## Examples

All examples are in [`examples/`](examples). Each one has a regression test in [`tests/t_Examples.m`](tests/t_Examples.m) that runs it with pacing off and checks its outputs against [`tests/baselines`](tests/baselines). See [`tests/README.md`](tests/README.md).

| Example | What it shows | Products beyond MATLAB and Simulink | Test tags |
|---|---|---|---|
| [`mj_gettingStarted`](examples/mj_gettingStarted.slx) | Vector control input, IMU sensor bus, and RGB, depth and segmentation from two 320×240 cameras. | Computer Vision Toolbox to view the cameras (optional). | `Examples` |
| [`mj_gettingStarted_extended`](examples/mj_gettingStarted_extended.slx) | The Simulation Control ports: keyframe `initState`, `pause`, `reset`, `time` and the keyframe `state` output. | None. | `Examples` |
| [`mj_res_test`](examples/mj_res_test.slx) | Per-camera resolutions (320×240 and 256×144) through the RGB, depth and segmentation outputs. | None. | `Examples` |
| [`mj_monitorTune`](examples/mj_monitorTune.slx) | Code generation for the host target with Monitor & Tune. | Simulink Coder. | `Examples` |
| [`mj_monitorTune_ROS`](examples/mj_monitorTune_ROS.slx) | Publishes the IMU (`/arm_imu`) and a camera image (`/block_camera`) as ROS 2 messages. | ROS Toolbox; Embedded Coder to deploy. | `Examples`, `ROS2` |
| [`mj_gen3_robotiq`](examples/mj_gen3_robotiq.slx) | Kinova Gen3 + Robotiq 2F-85 pick-and-lift from a joint-space waypoint table, with a wrist RGB-D camera, an overview camera and scene sensors. See [its README](examples/gen3_robotiq_2f85/README.md). | Robotics System Toolbox only to re-solve the waypoints. | `Examples`, `Gen3` |

![mj_gen3_robotiq block diagram: a waypoint table drives the arm and gripper through the control bus; sensor, wrist RGB, overview RGB and wrist depth outputs are logged](images/gen3_diagram.png)

The images and video on this page are rendered by [`tools/render_readme_media.m`](tools/render_readme_media.m) from a desktop MATLAB session.

## Parametric Brick SDF

This blockset now ships a built-in MuJoCo engine plugin for parametric studded bricks. The public plugin identifier is `mujoco.sdf.brick`, the compact release smoke example is `examples/brick_sdf_2x4.xml`, and the larger contact-tuning stack example is `examples/brick_sdf_stack.xml`.

From a source checkout, use the release-facing helpers below after `install`:

```matlab
artifact = build_brick_sdf_plugin;
result = smoke_brick_sdf_plugin;
```

`smoke_brick_sdf_plugin` rebuilds the plugin, verifies native plugin registration, checks `mj_sampletime` and `mj_labelmap_mex`, and runs a no-render Simulink smoke around `mj_sfun`.

*A dedicated graphics card is recommended for the best performance. Disable Video Viewer blocks if the model runs slow*

*(Linux users) - In case MATLAB crashes, it may be due to a glibc bug. Please follow this [bug report](https://www.mathworks.com/support/bugreports/2632298) for a workaround!*

### Blocks


MuJoCo Plant block steps MuJoCo engine, renders visualization window & camera, sets actuator data, and outputs sensor readings

It takes an XML (MJCF) as the main block parameter. It auto-detects the inputs, sensors, and cameras from XML to configure the block ports and sample time.

Inputs can either be a Simulink Bus or a vector.

Sensors are output as a Simulink Bus.

RGB and Depth buffers from cameras are output as vectors. These can be decoded to Simulink image/matrix using the RGB and Depth Parser blocks.  This version supports orthographic depth cameras with accurate depth measurements from inside the Depth Parser blocks.  Depth is linearized to meters in the render worker using the selected MJCF
camera's perspective or orthographic projection automatically.

The shipped plant still uses MuJoCo's classic OpenGL renderer
(`mjr_render`/`mjr_readPixels`) through a GLFW-owned context. `readbackMode`
chooses between direct classic-OpenGL readback and an optional PBO path; it
does not select a Vulkan, WebGL or Filament backend.

MuJoCo Studio and `mujoco.viewer` are separate viewer/application layers built
on the retained, asynchronous Filament `mjrf` renderer. Filament can target
OpenGL, Vulkan, WebGL, headless and software paths, but integrating it into a
Simulink S-function requires a separate renderer lifecycle and readback
contract. The official 4.1.0 binary release provides the standalone Studio
application, headers and assets, but its `mujoco.dll` does not export the
`mjrf_*` symbols. A direct Filament integration therefore requires a separate
MuJoCo/Filament source build or an external Studio process. The 4.1 upgrade
keeps classic OpenGL as the production default.

The Plant's **Offscreen MSAA samples** option uses the MJCF `offsamples`
setting at `-1` (default). Set it to `0` to disable multisampling for
segmentation/depth-heavy workloads. MSAA costs a resolve and can blend
segmentation edge colors into invalid object IDs. Positive requests are
subject to the GPU's supported sample count. This option does not change
the GUI's MSAA setting or the physics model.

**Pixel readback method** uses PBO transfers at `Auto` when the OpenGL
entry points and buffer allocation are supported; otherwise it reports the
fallback and uses MuJoCo's `mjr_readPixels`. `Direct` forces the latter for
driver troubleshooting and performance comparisons. PBO reads are queued
for all cameras before mapping/packing, so CPU conversion can overlap the
remaining GPU transfers. Readback failures raise an explicit simulation
error rather than publishing invalid frames. Both methods keep the same
image layout and depth units. `Direct` remains the default: paired tests
on the development GPU found no meaningful PBO speedup. Benchmark `Auto`
on your GPU before selecting it.

**Camera scheduling** defaults to `Synchronous`. In MATLAB simulation,
`Pipelined` renders a dedicated data snapshot while physics continues and
publishes it at the next camera hit: one camera-period latency in steady
state, independent of how quickly the worker finishes. Startup and reset
prime the camera synchronously so initial/paused models have valid images
and no pre-reset frame leaks through. Waiting for an unfinished frame is
bounded by the same 30 s rendering timeout. Generated targets retain their
existing asynchronous, nonblocking camera behavior.

### Generated-code runtime overrides

Generated ROS 2 and other Simulink Coder targets can change the baked Plant
rendering or scene settings without regenerating code. These variables are
read only by generated code; MATLAB MEX simulation keeps the mask settings.

| Variable | Accepted values | Effect |
| --- | --- | --- |
| `MUJOCO_SIMULINK_RENDERING` | `none`, `off`, `0` | Disable the viewer and all camera rendering. Image ports stay zero and no OpenGL context is initialized. |
|  | `offscreen` | Disable the viewer but retain the configured camera outputs. A display/GL context is still required. |
|  | unset or any other value | Keep the generated Plant settings. |
| `MUJOCO_SIMULINK_XML` | path or file name | Resolve and load this MJCF instead of the generated model's `xmlFile`. |
| `MUJOCO_SIMULINK_CAMERAS` | comma-separated camera names | Render only these cameras. All other camera slices stay zero. |
| `MUJOCO_SIMULINK_CAMERA_SKIP` | comma-separated camera names | Skip these cameras and leave their slices at zero. A skip wins over the allowlist. |

The override scene must preserve the generated control and sensor interface.
Keep the same cameras and dimensions when camera outputs are used. The node
prints a line for every applied override so deployment changes are visible.
Camera names are case-sensitive; an unknown camera is a startup error.

**Physics steps per sample** accepts `1..1000` (default `1`). The Plant
holds the control input for that many MuJoCo steps and reports outputs at
`steps × MJCF timestep`; the physics timestep itself is unchanged. For
example, five 2 ms physics steps give a 10 ms control period. Use that
period (or an appropriate inherited step) for the model solver, and keep
enabled camera rates compatible with it. Other faster blocks can still
determine the model's base rate, so substeps do not promise an automatic
wall-time speedup.

### Camera layout migration

The raw Plant camera ports now pack each camera in upright MATLAB
column-major order: `image(:)` for RGB/segmentation (`H`-by-`W`-by-`3`,
`uint8`) and metric depth (`H`-by-`W`, `single`). Camera order, offsets and
port widths are unchanged. The library parsers only select the camera
slice and reshape it; their output shapes and orientation are unchanged.

Rebuild the MEX files and update the library together. Custom raw-port
consumers must remove the old RGB interleaving permutation, vertical flip
and OpenGL depth conversion. The old Depth Parser projection checkbox is
retained hidden for saved-model compatibility and is no longer used.

Normal `build`/`gmake build` uses optimized MEX compilation. For native
debugging, run `gmake debug` from `tools/`; debug builds can materially slow
pixel packing and should not be used for throughput comparisons.

![Wrist camera of mj_gen3_robotiq above the cube: RGB, depth and segmentation images side by side](images/camera_modes.png)

*The `mj_gen3_robotiq` wrist camera at 640×360: RGB, depth (turbo color map, near is blue) and segmentation (one color per label).*
*Resolution changes — global `<global offwidth/offheight>`, MJCF per-camera `<camera resolution="W H">`, or the per-camera mask-driven `camWidth`/`camHeight` — now propagate to the RGB and Depth Parser blocks automatically via `mj_parser_maskinit.m`. Restarting MATLAB or manually clearing the workspace bus definitions is no longer required.*

### Simulation Control and State I/O

The MuJoCo Plant mask has a **Simulation Control** tab with optional ports. Each one is off by default, so existing models keep their port layout.

| Option | Port | Description |
|--------|------|-------------|
| Time output | `time` (out) | MuJoCo `d->time`. Drives a ROS 2 `/clock` publisher. |
| State output: Keyframe bus | `state` (out) | Bus with the MuJoCo `<key>` layout: `time`, `qpos`, `qvel`, `act`, `ctrl`, `mpos`, `mquat`. Zero-length fields are omitted. |
| State output: Full state vector | `fullState` (out) | `mjSTATE_INTEGRATION` vector for bit-exact continuation (includes warmstart and actuator history). |
| Initial state input | `initState` (in) | Keyframe vector or full state vector. Applied at start and on every reset. |
| Pause input | `pause` (in) | Nonzero holds the physics, so time stops. |
| Reset input | `reset` (in) | A rising edge resets to `initState` if enabled, otherwise to the selected keyframe or the model defaults. |

To continue a simulation where a previous one ended, log `state` or `fullState` and feed the last sample to `initState`. `mj_state2key(state, xmlFile)` also converts a keyframe-layout state into a `<key .../>` element that you can paste into the MJCF. These ports are the groundwork for model predictive control (iLQG, gradient descent) that rolls the model out from a given state.

With an initial state input enabled, camera outputs are rendered from that state
on the first output, including when physics is paused. The rendering worker
starts before this first frame request; a camera wait exceeding 30 seconds reports an
explicit simulation error instead of waiting indefinitely on the semaphore.
Shutdown still joins the renderer; this is not a watchdog for a hung GPU driver.

*Disabling an optional port removes it from the block, which deletes any lines connected to it in the parent model.*

### Optional ROS 2 Helpers (`mjRos2Lib`)

When ROS Toolbox is installed, the Library Browser also lists **MuJoCo Simulator ROS 2**. These blocks are separate from the plant, so ROS messaging stays optional:

- **MuJoCo ROS 2 Clock**: publishes the plant `time` output as `rosgraph_msgs/Clock` (default topic `/clock`). Set `use_sim_time` on other nodes to follow simulation time.
- **MuJoCo ROS 2 Sim Control**: subscribes `std_msgs/Bool` on `/mujoco/set_pause` (holds the last value, so connect it to `pause`) and `std_msgs/Empty` on `/mujoco/reset_world` (one-step pulse per message, so connect it to `reset`).

`mujoco_ros2_control` provides pause and reset as services (`~/set_pause`, `~/reset_world`). These helpers use topics with standard message types instead, so they need no custom message packages:

```bash
ros2 topic pub --once /mujoco/set_pause std_msgs/msg/Bool "{data: true}"
ros2 topic pub --once /mujoco/reset_world std_msgs/msg/Empty "{}"
```

### ROS 2 hardware-in-the-loop deployment

Large camera messages can put ROS 2 publication and transport work on the
generated model's step thread. When benchmarking real-time behavior, account
for the middleware and subscriber topology separately from MuJoCo:

- With `rmw_fastrtps`, Jazzy's synchronous publication mode can make a raw
  camera publish wait for transport work. A downstream-only deployment can
  benchmark `RMW_FASTRTPS_PUBLICATION_MODE=ASYNCHRONOUS` and compare loop
  rate, latency and delivery. This is a middleware setting, not a guarantee
  of lossless delivery.
- A subscriber on the same host with loaned/shared-memory transport can have
  materially lower overhead than a remote subscriber. Large raw images sent
  across a network may be dropped under load; monitor subscriber sequence
  counts rather than inferring delivery from node startup or `ros2 topic list`.
- The generated node's base rate is driven by a wall-clock timer and a
  counting semaphore. If work overruns, the node does not run ahead on its
  own, but it can fall behind and catch up in a burst. Use step-time and
  publication-time traces before closing a hardware loop.
- Keep a recorder close to the node for hardware validation. A local
  subscriber receiving every frame does not prove that a remote subscriber
  receives every frame.

These behaviors depend on the selected RMW implementation, QoS profile,
transport, subscriber location and host load. They are not MuJoCo Plant
errors, but they can dominate the observed ROS 2 camera rate.

### Migrating generated nodes from 3.12 to 4.1

Regenerate and rebuild a model when moving from the 3.12 runtime to 4.1:
do not deploy a 3.12-generated executable with 4.1 headers or shared
libraries. The MEX files, plugins and generated target must all use the same
MuJoCo version.

The main model-level changes to review are:

- **Raw camera layout.** Plant image ports now contain upright MATLAB
  column-major data. Remove older raw-port interleave permutations, vertical
  flips and OpenGL depth conversion; the stock parser blocks already use
  the new layout.
- **Xacro names.** Generated actuators use the joint name instead of
  `<joint>_ctrl`, and the accelerometer name is `imu_accel` instead of
  `imu_acc`. Cached artifacts are refreshed automatically, but downstream
  topic, bus and controller wiring may need the new names.
- **Camera lifecycle.** At the 4.1 baseline, every configured camera renders
  at each camera tick. Cameras within one Plant instance share one hidden
  GLFW/OpenGL context and one scene-geometry update, but still retain
  separate view state and output slices.
- **Contact behavior.** The blockset does not use the 4.1-removed
  `mjContact.H`, cone-Hessian argument, `geom_solmix` or `flex_solmix`.
  Tight-clearance scenes, convex-decomposed meshes and light or free-body
  contacts should nevertheless be rebaselined against 4.1 because contact
  parameter mixing and solver/contact internals changed. Compare penetration,
  contact force, trajectory and real-time margin rather than only model
  startup.

For the full 4.1 API audit, renderer constraints and contact/solver review,
see the [4.1 upgrade notes](ROADMAP.md#mujoco-41-upgrade-notes).

### Xacro/URDF to MJCF Naming

`generate_mujoco_from_xacro_workspace` follows the [`mujoco_ros2_control`](https://github.com/ros-controls/mujoco_ros2_control) conventions, so a controller can be tested against the Simulink plant and the ROS 2 simulator with the same names:

- Each actuator is named after its joint. With a `<ros2_control>` block, only its joints are actuated, and the first `command_interface` selects the actuator: `position` → `<position>`, `velocity` → `<velocity>`, `effort` → `<motor>`.
- Force-torque sensors are named `<name>_force`/`_torque` and IMU sensors `<name>_quat`/`_gyro`/`_accel`. The default names are `force_torque` and `imu`. The `<ros2_control>` sensor parameters `mujoco_type`, `mujoco_sensor_name` and `*_mjcf_suffix` override them.
- With an optional `<mujoco_inputs>` block, the `<raw_inputs>` and `<scene>` children are appended to the MJCF, and `<processed_inputs>/<modify_element>` sets attributes on a named element. Other processed inputs are ignored with a warning. A raw `<actuator>` block replaces the generated actuators.

*Breaking change:* earlier releases named actuators `<joint>_ctrl` and the accelerometer `imu_acc`. They are now `<joint>` and `imu_accel`. Cached artifacts are regenerated automatically.

## Z-Buffer Depth Resolution Control

To control Z-depth resolution for depth camera output, use `zfar`, `znear`, and `extent` parameters in your MJCF model.

### Depth Buffer Equations

**For Orthographic Cameras (linear depth):**
```
depth_meters = depth_buffer_value * (zfar - znear) + znear
```

**For Perspective Cameras (non-linear depth):**
```
depth_meters = znear / (1 - depth_buffer_value × (1 - znear/zfar))
```

### MuJoCo MJCF Parameter Relationships

In MuJoCo, the actual clipping planes are calculated as:
```
znear_actual = vis.map.znear × extent
zfar_actual = vis.map.zfar × extent
```

### Calculating Parameters for Required Resolution

**For 32-bit depth buffer (4,294,967,296 discrete values):**

**Orthographic Camera Resolution:**
```
resolution = (zfar_actual - znear_actual) / (2^32 - 1)
where:
zfar_actual = vis.map.zfar × extent
znear_actual = vis.map.znear × extent
```

**Example: 1 micron resolution with znear_actual = 0.054m:**
- Required zfar_actual = znear_actual + (1e-6 × (2^32 - 1)) = 0.054 + 4.295 = 4.349m
- If extent = 3: vis.map.zfar = 4.349/3 = 1.450, vis.map.znear = 0.054/3 = 0.018
- This gives actual resolution = (4.349 - 0.054) / (2^32 - 1) = 1.0 micron

**Perspective Camera Resolution (varies with depth):**
- Best resolution at znear plane: `resolution_near ≈ znear² / (zfar × 2^32)`
- Worst resolution at zfar plane: `resolution_far ≈ (zfar - znear)² / (znear × 2^32)`

### MJCF Configuration Example

```xml
<statistic extent="3" />  <!-- Required for controlling camera render depth resolution -->

<visual>
    <global offwidth="640" offheight="480" /> <!-- Camera H/V render resolution -->
    <map zfar="1.450" znear="0.018" />  <!-- For 1 micron resolution: znear_actual=0.054m, zfar_actual=4.349m -->
    <!-- <quality shadowsize="16384"/> -->
</visual>
```

**Configuration explanation:**
- `extent="3"` scales both clipping planes and depth resolution
- `znear_actual = 0.018 × 3 = 0.054m` (actual near clipping plane)
- `zfar_actual = 1.450 × 3 = 4.349m` (actual far clipping plane)
- Depth resolution = (4.349 - 0.054) / (2^32 - 1) = 1.0 micron


## Build Instructions (optional)

Steps for building/rebuilding the C-MEX S-Function code. These instructions are only required if you are cloning the repository instead of downloading the release.

### Windows:

- Install one of the following C++ Compiler
  - Microsoft&reg; Visual Studio&reg; 2022 or higher (recommended)
  - (or) [MinGW (GCC 12.2.0 or higher)](https://community.chocolatey.org/packages/mingw)
- Clone this repository
    
    `$ git clone git@github.com:turboboost17/mujoco-simulink-blockset.git`
- Launch MATLAB and open the repository folder
    - `>> install`
- Open tools/ 
    - Open setupBuild.m. In case you are using MinGW compiler, edit the file and set selectedCompilerWin to "MINGW".
    - `>> setupBuild`
    - `>> mex -setup c++`
    - `>> build`
    - `>> smoke_brick_sdf_plugin`

### Ubuntu

- Install the tools required for compiling the S-Function

    `$ sudo apt update && sudo apt install build-essential git libglfw3 libglfw3-dev `
- Clone this repository

    `$ git clone git@github.com:turboboost17/mujoco-simulink-blockset.git`
- Launch MATLAB and open the repository folder. Run the install.m script.
    - `>> install`
- Open tools/ and run the following commands in MATLAB command Windows
    - `>> setupBuild`
    - `>> mex -setup c++`
    - `>> build`
    - `>> smoke_brick_sdf_plugin`

## Performance Tuning

Benchmarks use `tests/perf/bench_render.m` on a development Windows PC
(GTX 580, MATLAB R2025a). Each value is the median of three runs of
execution time per physics sample (the benchmark model's timestep is 0.1 s),
with image logging disabled. These remain the validated MuJoCo 4.0 camera
measurements until the 4.1 MEX/runtime is installed and rebuilt; the
"optimized" column is the native-layout renderer before the 4.1 runtime bump.
Your numbers will differ with GPU, driver and model.

| Case | 4.0 original (ms/sample) | 4.0 optimized (ms/sample) |
|---|---:|---:|
| No cameras | 0.057 | 0.053 |
| Two 640x480 RGB cameras | 21.97 | 11.32 |
| Two 640x480 depth cameras | 21.70 | 17.23 |
| Two 640x480 segmentation cameras | 21.15 | 8.86 |
| RGB + depth + segmentation, 640x480 | 35.38 | 30.94 |
| RGB + depth + segmentation, 320x240 | 21.05 | 12.38 |
| 1280x720 + 640x480, raw ports (no parsers) | 37.51 | 47.97 |
| Same, with all six parsers | 154.69 | 47.31 |
| Same, one camera update per second | 8.95 | 8.03 |

The MuJoCo 4.1 DLL improved isolated C-API physics stepping on this Windows
development machine from 27.05 to 23.15 microseconds/step for `dummy.xml`
and from 50.43 to 47.78 microseconds/step for the Gen3 model. These are
physics-only A/B results; they are not Simulink camera/readback timings.

The raw-port mixed-resolution case is slower. Image packing now happens in
the render worker, so a model that reads raw camera ports pays that cost on
every camera update, while parser-based models gain substantially. Where
possible, use parser outputs or equal camera sizes for raw consumers.

Settings that matter, roughly in order of impact:

- **Camera rate and resolution.** Image cost scales with pixels times update
  rate. Use the slowest `cameraSampleTime` and the smallest camera size that
  your task needs.
- **Turn off unused channels.** Disable RGB, depth or segmentation outputs
  you do not use. Segmentation-only was the cheapest 640x480 case above.
- **Log at camera rate.** Do not log full-rate image signals. The examples
  use `To Workspace` blocks at the camera rate with a finite `MaxDataPoints`.
- **Readback method.** Keep `readbackMode` at `Direct`, the default. PBO
  (`Auto`) matched it on the development GPU, so benchmark it on your own
  hardware before enabling it.
- **Camera scheduling.** `cameraMode = Pipelined` gives one camera period of
  latency in exchange for less blocking. At 2 ms physics and 100 ms cameras,
  parsed 320x240 execution fell from 0.316 to 0.261 ms/sample. Use it only
  where that latency is acceptable.
- **Offscreen MSAA.** For segmentation- or depth-heavy setups, set
  `offscreenSamples` to `0`. Multisampling adds a resolve step and can blend
  segmentation colors. This was not separately timed here.
- **Visualization.** Use `None` for headless batch runs. A `Local` window
  shares the GPU with offscreen rendering; in one run it added about 2.5
  ms/sample at 320x240, and in another it added nothing measurable.
- **Physics steps per sample.** `physicsStepsPerSample` holds controls over
  several MuJoCo steps to cut Simulink overhead at high physics rates. It was
  not benchmarked on a full manipulator model.
- **Solver and integration settings.** Choose the timestep, integrator and
  solver tolerance deliberately, and check accuracy before loosening them.
  The shipped `dummy.xml` uses `tolerance="1e-10"` and `iterations="50"`.
- **Model initialization.** `mj_xmlcache` caches compiled MJCF and bus
  information by file content. On the Gen3 example, the first mask update
  dropped from 58 s to 5.7 s. Edits to the XML or its assets invalidate the
  cache automatically.

To reproduce the matrix, run `bench_render(Repeats=3)` from `tests/perf` in a
fresh MATLAB process. See [tests/README.md](tests/README.md) for the
performance tests and the physics-rate and readback variants.

## Tips and Tricks
- ***Code generation*** - The MuJoCo Plant block supports code generation (Simulink Coder) and monitor and tune for host target. Refer to [mj_monitorTune.slx](examples/mj_monitorTune.slx) for more info.
- ***Performance improvement*** - Mask initialization caches the compiled MJCF and its bus definitions by file content (`mj_xmlcache`), so repeated model updates do not recompile an unchanged XML. In case you want to remove the remaining mask initialization overhead, you can directly use the underlying S-Function. Select the MuJoCo Plant block and Ctrl+U to look under the subsystem mask. Make sure to call the initialization functions (whenever the MJCF XML model changes).

## Limitations:

Linux Compatibility:

This blockset is only tested in Ubuntu 22.04 and Ubuntu 20.04. Other Ubuntu versions and distros are not supported.

### Software OpenGL:

This blockset does not work with software OpenGL. You can check whether MATLAB is using hardware GL with >>opengl info command.

In case you face graphics related issues, please try updating GLFW following the instructions given below!

## Bugs/Workarounds

### MATLAB R2023b MSVC Runtime Issue (Windows)

Some users have reported crashes (often involving `MSVCP140.dll` in the stack trace) when using this blockset with MATLAB R2023b, particularly after MSVC 2022 version 17.6.6. This seems related to an incompatibility between the MSVC runtime libraries shipped with MATLAB R2023b and MuJoCo 3.x.

**Workaround:** Replace the following DLLs in your MATLAB installation's `bin/win64` directory (e.g., `C:\Program Files\Matlab\R2023b\bin\win64`) with the corresponding versions from a local Microsoft Visual Studio 2022 (Professional or Community) installation (usually found under `C:\Program Files\Microsoft Visual Studio\2022\<Edition>\VC\Redist\MSVC\<version>\x64\Microsoft.VC143.CRT`):
*   `msvcp140.dll`
*   `msvcp140_1.dll`
*   `msvcp140_2.dll`
*   `msvcp140_atomic_wait.dll`
*   `msvcp140_codecvt_ids.dll`
*   `vcruntime140.dll` (Also recommended to replace)
*   `vcruntime140_1.dll` (Also recommended to replace)

**Disclaimer:** Modifying your MATLAB installation files is done at your own risk. Ensure you back up the original files before replacing them. This workaround might need adjustment depending on specific VS 2022 and MATLAB versions.

### Rebuild GLFW From Source 

In case MATLAB crashes while running getting started model and you see the following lines in stack trace,

`#10 0x00007fdaf8619f40 in glfwCreateWindow () at /lib/x86_64-linux-gnu/libglfw.so.3`

`#11 0x00007fdaf8675c4d in MujocoGUI::initInThread(offscreenSize*, bool)`,

Updating glfw could fix the issue.

Building glfw from source ([glfw main - commit id](https://github.com/glfw/glfw/tree/46cebb5081820418f2a20f3e90b07f9b1bd44b42)) and installing fixed this issue for me,
- sudo apt remove libglfw3 libglfw3-dev # Remove existing glfw
- mkdir ~/glfwupdated
- cd ~/gflwupdated
- git clone git@github.com:glfw/glfw.git
- sudo apt install cmake-qt-gui
- cmake-gui
- Set the source directory to the root of cloned repo
- mkdir build in the cloned repo
- Set the build directory
- In Cmake Gui settings - Select "BUILD_SHARED_LIBS" as well
- Configure and then generate
- Open a terminal in the build directory and run $make in terminal
- Once build goes through without any error, run $sudo make install in terminal
- sudo ldconfig (to refresh linker cache)
- Follow the build instructions for mujoco-simulink-blockset

## License

The license is available in the license.txt file within this repository. Similiar to BSD or MIT.

## Acknowledgments
For this fork, reference the repository and release or commit used:

Simulink Blockset for MuJoCo Simulator (https://github.com/turboboost17/mujoco-simulink-blockset), GitHub. Retrieved date.

This repository builds on the original MathWorks Robotics blockset:

Manoj Velmurugan. Simulink Blockset for MuJoCo Simulator (https://github.com/mathworks-robotics/mujoco-simulink-blockset), GitHub. Retrieved date.


Refer to the [MuJoCo repository](https://github.com/deepmind/mujoco) for guidelines on citing the MuJoCo physics engine.

The sample codes and API documentation provided for [MuJoCo](https://mujoco.readthedocs.io/en/latest/overview.html) and [GLFW](https://www.glfw.org/documentation) were used as reference material during development.

MuJoCo and GLFW libraries are dynamically linked against the S-Function and are required for running this blockset.

UR5e MJCF XML from [MuJoCo Menagerie](https://github.com/deepmind/mujoco_menagerie/tree/main/universal_robots_ur5e) was used for creating demo videos.

The `mj_gen3_robotiq` example uses the Kinova Gen3 description and meshes from [Kinovarobotics/ros_kortex](https://github.com/Kinovarobotics/ros_kortex) (BSD, Copyright (c) 2018 Kinova inc.) and the Robotiq 2F-85 description and meshes from [ros-industrial/robotiq](https://github.com/ros-industrial/robotiq) (BSD, Copyright (c) 2013 ROS-Industrial). The licenses are in [`examples/gen3_robotiq_2f85`](examples/gen3_robotiq_2f85/README.md).

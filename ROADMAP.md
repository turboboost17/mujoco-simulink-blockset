# ROADMAP

Tracking current release status, remaining gaps, and upcoming work for
render-heavy domain randomization and batch GPU rendering.

## Release Versioning

Git release tags use `M.m.p.r`: `M.m.p` is the bundled MuJoCo version and
`r` is the blockset subrelease. The initial MuJoCo 3.12.0 blockset release is
`3.12.0.0`. Runtime download selection remains controlled by `MJ_VER` in
`install.m`, not by Git tag parsing.

## Current baseline

- **MuJoCo 4.1.0 target**: official Windows x86_64, Linux x86_64 and Linux
  aarch64 archives are SHA-256 pinned. All C/C++ translation units compile
  against the 4.1 headers, including the S-function and helper MEX sources.
  Classic OpenGL remains the production renderer; MuJoCo Studio/Filament is
  evaluated separately rather than treated as a drop-in `mjr_` replacement.
- **MuJoCo 4.0.0 upgrade (2026-11-11)**: matching Windows, Linux x86_64
  and aarch64 SDKs are SHA-256 verified; all six MEX targets and the brick
  plugin are rebuilt. See the 4.0 upgrade notes for local/WSL/Pi evidence,
  numeric drift and the desktop restart requirement.
- **Event-driven rendering (2026-11-11)**: a condition variable replaces
  the 1 ms polling sleep; camera requests and termination wake the render
  worker immediately, while GUI refresh uses timed waits. Frame publication
  and copying share a mutex; generated code uses a try-lock to retain
  nonblocking camera reads. Rendering initialization failures now raise an
  explicit simulation error. On the development GPU, two-camera 640x480 RGB
  execution dropped from 21.97 to 11.84 ms/sample; mixed-resolution images
  with all six parsers dropped from 154.69 to 134.09 ms/sample. Parser
  copies remain the dominant cost. See `tests/README.md` for the matrix.
- **Native image layout**: worker-side tiled packing produces upright
  MATLAB column-major RGB/segmentation and metric depth; parsers now only
  slice and reshape. Perspective/orthographic projection comes from the
  MJCF camera automatically. This changes raw-port interpretation, not
  parser outputs or port widths; see README migration instructions.
  Normal MEX builds now use compiler optimization (`gmake debug` retains
  the old debugging configuration). With both changes, the parsed
  mixed-resolution case fell to 48.63 ms/sample, versus 154.69 before
  optimization. Raw-only consumers now pay the per-frame packing cost.
  The local suite passed 90/90, and the final tiled path passed all three
  layout/orientation/projection checks. ROS 2 validation for this layout
  is still pending the final renderer pass.
- **Shared offscreen rendering**: cameras in each plant now share one
  hidden GLFW window, one GPU context/framebuffer sized to their largest
  width/height, and one scene-geometry update per camera tick. Each view
  updates both its camera and lights, preserving camera-relative headlights.
  GUI windows retain separate contexts. The 44-case rendering/example/state
  gate passed without changing image baselines; an independent-pose fixture
  also passes for perspective and orthographic cameras. Mixed-resolution
  parsed execution is 42.08 ms/sample (three-run median).
- **Offscreen MSAA option**: the Plant exposes `offscreenSamples` (`-1`
  inherits MJCF, `0` disables MSAA); positive requests remain subject to
  GPU support. A temporary rendering-model copy configures the offscreen
  context without changing physics or GUI settings. Invalid values raise
  an explicit parameter error. The fresh-process brick/example/layout/state
  gate passed 38/38; MSAA-off coverage uses an MJCF requesting four samples
  and checks unblended segmentation IDs and metric depth.
- **Camera-first scheduling**: offscreen requests are serviced before
  vsync-backed GUI swaps. Pending camera work skips a GUI draw but still
  polls window events. The rendering/example/state gate passed 45/45;
  the local-GUI 320x240 case measured 14.95 ms/sample versus 12.42 without
  visualization. Further readback/pipelining work remains separate.
- **Camera-rate port evaluation**: at 2 ms physics and 100 ms cameras,
  320x240 image ports cost 0.334 ms/sample and their native-layout parsers
  0.338 ms/sample (0.039 with cameras off). All three existing image Rate
  Transition blocks already use `cameraSampleTime`. Defer port-based
  S-function sample times: the roughly 1.2% parser increment does not
  justify the extra state/update scheduling complexity. Re-evaluate if a
  later workload shows a meaningful downstream bottleneck.
- **Optional PBO readback**: `readbackMode='Auto'` queues BGRA/depth/ID
  transfers before mapping camera buffers and falls back explicitly when
  OpenGL entry points or allocation are unavailable. Direct readback keeps
  its original packing timing and remains the default: paired tests on the
  development GPU found effectively equal performance (mixed parsed:
  Auto 48.03, Direct 48.01 ms/sample). No universal PBO speedup is claimed.
  All 47 rendering/example/state checks, nine focused layout checks and the
  native missing-entry-point check pass. WSL archive/header staging passes
  in a fresh isolated run; combining it with the camera suite once produced
  a Write Image parsing/cache failure, so keep codegen verification isolated.
  Native build failures now stop `build` immediately instead of continuing
  with missing MEX files.
- **Opt-in deterministic pipelining**: `cameraMode='Pipelined'` uses a
  dedicated `mjData` snapshot and one camera-period latency in MATLAB,
  with synchronous startup/reset priming. Default scheduling remains
  synchronous; generated code remains asynchronous. The frame-copy
  try-lock is now correctly confined to the generated-code consumer (the
  worker must never exit because a consumer briefly holds the frame lock).
  The 50-case gate passes, moving-marker tests verify exact one-period
  latency for both projections, and paused reset retains valid initial
  frames. At 2 ms physics / 100 ms cameras, parsed 320x240 throughput
  measured 0.316 ms/sample synchronous and 0.261 pipelined.
- **Physics substeps**: `physicsStepsPerSample` defaults to one and accepts
  1..1000. Controls are held across those MuJoCo steps; the Plant sample
  period is the MJCF timestep times the count. Disabled camera Rate
  Transitions are bypassed so an unused camera rate does not force the
  model back to a smaller base step. The 38-case state/example gate passes:
  five substeps reproduce fine-step full states at control hits, clocks
  advance correctly, and pause/reset and invalid-value checks pass.
  Test discovery is now strict after an invalid test helper exposed the
  runner's previous silent class-exclusion behavior.
- **Final 4.0.0 gates (2026-11-13)**: local suite 107/107 (WSL, Pi and
  Linux native excluded); WSL codegen 3/3 in an isolated process; strict
  Raspberry Pi build/deploy/runtime 1/1 with camera checks; opt-in
  performance tests 4/4; paced-sample pause/continue/stop responsiveness
  1/1. The Pi test now stops only its recorded launch PID.
- **README media (D10)**: re-rendered with the current renderer. GIF and MP4
  are pixel-equivalent to the committed files (mean differences 0.04 and
  0.04 intensity levels); the gen3 diagram is identical. `camera_modes.png`
  was re-rendered after native upright image packing landed: RGB and
  segmentation were pixel-identical, while the previously committed depth
  panel was their pre-packing vertical mirror. `t_ImageLayout` now asserts
  that an asymmetric near-field marker occupies the same upper-left region in
  RGB and metric depth. The montage still uses 98th-percentile depth clipping
  and the `turbo` color map.

- **MuJoCo 3.12.0 -> 3.17.0 upgrade (2026-10-30)**: Windows, Linux x86_64,
  and Linux aarch64 SDKs are pinned to 3.17.0. All six MEX targets and the
  brick SDF plugin rebuilt without C API source changes. The release helper
  reports blockset 3.17.0.0. See the upgrade notes below for validation status
  and model-dependent behavior watchpoints.
- **Per-camera render sizing**: `MujocoGUI::initInThread` resolves effective
  offscreen W/H from `desiredWidth/Height`, MJCF camera `resolution`, global
  offscreen size, then `640x480`, and calls `mjr_resizeOffscreen` before
  `mjr_maxViewport`.
- **Parser auto-refresh**: RGB / Depth parser mask initialization rebinds bus
  names, dropdowns, and port widths after resolution changes.
- **YOLO export smoke**: `tests/t_YoloExport.m` covers synthetic segmentation
  video to YOLO label export and normalized bounds.
- **ROS 2 Pi runtime validation (2026-10-30)**: build/deploy, node discovery,
  both publishers, three changing finite IMU samples, and three nonconstant
  320x240 `rgb8` camera images pass on 3.17.0 under `xvfb-run`. Keep the
  camera assertion enabled rather than accepting publisher presence as proof
  of valid rendered images.
- **Simulation control and state I/O (2026-11-02)**: optional plant ports
  `time`, `state` (keyframe bus), `fullState` (`mjSTATE_INTEGRATION`),
  `initState`, `pause` and `reset`; `mj_state2key` converts a logged state to
  a `<key>`. Optional `mjRos2Lib` helpers publish `/clock` and subscribe
  `std_msgs` pause/reset topics.
- **`mujoco_ros2_control` naming (2026-11-02)**: Xacro-generated actuators
  are named after their joints and typed from `<ros2_control>` command
  interfaces; sensors use `_force/_torque` and `_quat/_gyro/_accel`;
  `<mujoco_inputs>` raw/scene/`modify_element` are merged. Breaking rename:
  `<joint>_ctrl` -> `<joint>`, `imu_acc` -> `imu_accel`.
- **Regression-ready examples (2026-11-11)**: the six models in `examples/`
  run with finite stop times (except the two Monitor & Tune models), pacing
  off (except the paced Gen3 demo) and Video Viewers commented out (except in
  the ROS 2 example). `t_Examples` checks behavior and compares
  sensor, trajectory and image statistics with
  `tests/baselines/examples_<MuJoCo version>.json`; drift against the
  previous version's file is logged for upgrade A/B review. New
  `mj_gen3_robotiq` example: Kinova Gen3 + Robotiq 2F-85 pick-and-lift with
  self-contained assets in `examples/gen3_robotiq_2f85`. README media is
  rendered by `tools/render_readme_media.m` into `images/`.
- **Mask-init cache (2026-11-11)**: `mj_xmlcache` memoizes the MJCF compile
  results and bus definitions by XML/include content and asset size/mtime;
  `mj_buselements` reads bus elements without a temporary model compile.
  The Gen3 model's first update dropped from 58 s to 5.7 s with identical
  outputs.
- **Initial outputs (2026-11-11)**: `mdlStart` always calls `reset`, which
  runs `mj_forward`, so sensor outputs at t = 0 describe the initial state.
  Before, they were zero unless a keyframe was selected (for example the
  `mj_gettingStarted` IMU quaternion at t = 0).

## Verified (green)

| Area                     | Status | Notes |
|--------------------------|--------|-------|
| Core (command/sensor/version/plugin) | 8/8 | `tests/runAllTests Tags='Core'` (the tag also runs `t_XmlCache`) |
| Mask-init cache          | 10/10  | `t_XmlCache` (content-validated MJCF and bus cache) |
| Example models           | 13/13  | `t_Examples`: six examples against `tests/baselines/examples_3.17.0.json`, plus regression-readiness checks |
| Rendering combos (8)     | 8/8    | Off / RGB / Depth / Seg / RGB+Depth / Depth+Seg / Seg+RGB / AllThree |
| Segmentation IDs         | PASS   | `t_SegmentationIDs` |
| Segmentation video write | PASS   | `t_SegmentationVideo` (needs ≥64×64 frames for MPEG-4) |
| Xacro import helpers     | PASS   | `t_XacroImport` |
| Xacro `ros2_control` naming / `mujoco_inputs` | PASS | `t_XacroRos2ControlInputs`, `t_XacroGen3GripperE2E` |
| Sim control / state I/O  | PASS   | `t_SimControlState` (bit-exact continuation, pause, reset, time) |
| ROS 2 helpers (`/clock`, pause/reset) | PASS | `t_ROS2Helpers` (MATLAB loopback) |
| ROS2 WSL codegen + build | PASS   | `rtwbuild` → `.tgz` → colcon build on WSL Ubuntu + ROS 2 Humble |
| ROS2 Pi runtime deploy   | PASS*  | Build/deploy/discovery/IMU, strict nonconstant camera frames, and `/clock` advance/pause/resume/reset via `mjRos2Lib` helpers |
| Per-camera resolution (mex) | PASS | `mj_initbus(xml, widths, heights)` with scalar or vector args |

`PASS*` rows require external hardware or ROS 2 host setup. They skip with
`assumeFail`/assumptions when the target, ROS 2 prefs, or required device
profiles are unavailable, but they are verified end-to-end when the lab Pi/WSL
environment is present.

## Open work

### Unverified

- **YOLO dataset export from real simulations**: `t_YoloExport` covers a
  synthetic 2-frame segmentation video through YOLO labels. A longer
  end-to-end smoke using a real model/rendered dataset is still useful.

### Known limitations

- **`set_param` is a no-op for mask init when the new value matches the
  saved value**: documented in tests; force re-init via `bdclose all` in
  `TestMethodSetup` or by touching `xmlFile` (which always triggers init).

1. **MuJoCo 3.12 comparison harness**: add quantitative A/B baselines for
  contact-sensitive brick stacks, `implicitfast` free-body motion, and finite
  textured primitives. The existing smoke tests prove functionality but do not
  freeze exact trajectory or pixel baselines. The shipped examples now have
  such baselines (`t_Examples`, `tests/baselines/`); brick stacks and the
  other cases above still need them.
2. **Device profile packaging**: keep generated `*.mat` device profiles out
  of git because they can contain lab host/user settings. If public examples
  are needed, add sanitized templates or an export script rather than tracking
  local profile snapshots.
3. **ROS 2 Pi host CI hook**: document how to point tests at a lab host via
   `setenv('MJ_ROS2_PI_HOST', '...')` in a preflight script.
4. **ROS 2 Linux host CI hook**: document how to point tests at a native Linux
  ROS 2 host via `setenv('MJ_ROS2_LINUX_HOST', '...')` in a preflight script.
5. **`.gitignore` audit**: verify all generated artifacts (`slprj/`,
   `*_ert_rtw/`, `*_grt_rtw/`, `*.slxc`) are properly scoped per-folder.
6. **Xacro converter defaults**: `generate_mujoco_from_xacro_workspace`
   applies joint damping 100, armature 0.1 and position gains kp/kv 300/40 to
   every robot. On the Gen3, damping 100 with the 9 N·m wrist effort limits
   capped the wrist joints at 0.09 rad/s; the example overrides them through
   `<mujoco_inputs>`. Consider deriving damping from the URDF effort and
   velocity limits and gains from the link inertia, or warn when the defaults
   would limit joint speed.

### Environment / supply chain

- **MuJoCo 4.1.0**: current target. It adds faster CPU kernels, global
  contact-parameter mixing, new camera fisheye/distortion support, Filament
  appearance corrections and an orthographic free/tracking-camera change.
  The shipped code does not use the removed contact-H, cone-Hessian argument
  or per-geom/per-flex `solmix` APIs. Rebuild every MEX/plugin/generated target
  and rerun the behavior/media baselines before release.
- **MuJoCo 4.0.0**: previous validated target. Keep `multiccd` A/B checks from 3.8;
  additionally review nonzero `gap`, free-body `implicitfast`, DC motors,
  custom texture assets, finite textured primitives, and mocap contact/raycast
  behavior when those features appear in user models. Since 3.12.0.1 the
  control bus has one element per control (`nu`), so multi-input actuators
  such as `<orientation input="quat">` get `<actuator>_<input>` elements.
- **MuJoCo 3.17**: reviewed 2026-10-24 as a low-impact fast forward. Its
  breaking changes (`mjs_*` spec API, resource provider and decoder renames,
  `mjNEQDATA`, flex implicit integration, `dampratio` with reflected inertia,
  solver termination scaling) touch no API the blockset calls. The upgrade is
  an `MJ_VER` bump in `install.m`, a MEX and plugin rebuild, a ROS 2 target
  SDK refresh, and new numeric baselines where models use `dampratio` or rely
  on solver iteration counts.
- **GLFW 3.4**: optional bump from 3.3.7 (minor API additions, non-breaking).

### Build artifact policy

- **`tools/win64.mk` stays untracked**: it is generated by `tools/setupBuild.m`
  and contains machine-local MATLAB, MuJoCo, and GLFW paths. Keep the current
  `tools/.gitignore` rule. If onboarding needs a checked-in artifact later,
  add a sanitized `win64.mk.example` or improve `setupBuild` prompts instead of
  committing a real local `win64.mk`.

### Future: MJX / Warp batch rendering

- **MJX-Warp batch renderer prototype**: evaluate `mujoco-mjx[warp]` for
  high-throughput RGB/depth camera observations across many parallel worlds.
  The likely first prototype is a Python sidecar or dataset-generation tool that
  loads exported MJCF, creates a fixed-size `create_render_context`, calls
  `mjx.refit_bvh` + `mjx.render`, and returns batched frames to MATLAB or files.
- **Scope constraints to verify**: MJX-Warp is NVIDIA-GPU oriented, its render
  context fixes `nworld` at creation time, and public docs focus on RGB/depth.
  Segmentation/ID output support needs a proof of concept before promising full
  parity with the current C/OpenGL segmentation pipeline.
- **JAX backend role**: MJX-JAX remains interesting for differentiable or
  accelerator-batched physics workflows, while MJX-Warp looks more attractive
  for high-throughput rendering/contact-heavy simulation. Treat them as
  complementary backends, not a replacement for the Simulink S-function path.

### Future: native controller blocks

These are roadmap items, not implemented blocks or real-time guarantees.
The Gen3 + Robotiq example is the initial fixture; keep the native C++ plant
and classic renderer independent of Python, JAX and controller dependencies.

1. **Shared kinematics/dynamics utilities.** Add a C++ library with a thin
   MEX interface for site poses, `mj_jacSite`, `mj_jacDot`, inertia through
   `mj_fullM`/`mj_solveM`, and bias forces. Use named arm joints and sites,
   not positional slices of `qpos`: the gripper and free objects are also in
   the model. This supports damped IK, task-space retargeting and OSC
   without a differentiable/JAX runtime. Test Jacobians against finite
   differences, quaternion/tangent-space conventions, singular
   configurations, torque limits and the seven-joint Gen3 chain.
2. **Batch-rollout MEX, then iLQR/predictive-sampling MPC.** Give the
   controller its own `mjModel` and data, separate from the plant and GL
   thread. Wrap the native [MuJoCo batch API](https://github.com/google-deepmind/mujoco/blob/4.0.0/include/mujoco/mjbatch.h)
   (`mjb_makeBatch`, `mjb_rollout`, per-world `mjb_status`/`mjb_error`) rather
   than creating many Simulink plants or another rollout thread pool.
   Pack MATLAB arrays explicitly into the API's world/time/component
   layout; check dimensions and report individual rollout failures.
   Preserve integration state, warm starts, plugins and sleep history;
   use persistent per-world data when required. Include runtime version,
   model fingerprint and state signature in snapshots.
   Use `mjd_transitionFD` for local linearizations; its `2*nv+na` tangent
   state is not the full integration-state vector or a raw `qpos` vector.
   Begin with synchronous deterministic operation and a configurable
   horizon; investigate 50-100 Hz and a 0.5 s horizon on the Gen3. An
   opt-in asynchronous worker should publish sequence numbers, solution
   age, deadline misses and solve status. Define stale-solution and failed
   solve handling explicitly; do not silently reuse controls indefinitely.
3. **OSC + CBF safety-filter block.** Use
   [StanfordASL/oscbf](https://github.com/StanfordASL/oscbf) as the formulation
   reference, not a required Python dependency. Its public implementation
   uses URDF-derived dynamics and manually defined collision geometry;
   do not assume an MJCF adapter or complete collision constraints exist.
   Implement the selected formulation in C++ over the shared dynamics
   library and evaluate an embedded QP solver:
   [DAQP](https://github.com/darnstrom/daqp),
   [ProxQP](https://github.com/Simple-Robotics/proxsuite), or
   [OSQP](https://github.com/osqp/osqp).
   Review the exact version's license, transitive dependencies, generated
   code and target support before selection; avoid an LGPL dependency.
   Treat 1 kHz as a target to measure, not a portable promise. Exercise
   joint/torque limits, task consistency, singularities, constraint
   infeasibility and missed deadlines; return explicit status and use a
   separately validated supervisory fallback. The sample's position
   actuators are not torque inputs: create a distinct torque-controlled
   fixture before evaluating a torque-domain OSCBF controller.
4. **Simulink/ROS 2 integration and acceptance.** Start with a MATLAB MEX
   prototype and fixed-size C++ S-functions, then code generation for
   Linux PC, WSL and Raspberry Pi. Use Rate Transition blocks and bounded
   buffers between the MPC and faster OSC rates. Measure worst-case
   latency, allocation behavior and thread oversubscription on each
   target with camera load both on and off; lower MPC rate/horizon on Pi
   if necessary. Compare batch and serial rollouts, deterministic replay,
   derivatives, Gen3 tracking and deadline diagnostics before deployment.
   Hardware use additionally requires actuator-interface, model-error and
   independent safety validation; simulation constraint satisfaction
   alone does not establish hardware safety.

**MATLAB/MPC Toolbox interop:** `nlmpc`/`nlmpcMultistage` can call a MuJoCo
state function or custom solver, but do not provide a built-in MuJoCo batch
rollout controller. `parsim`/`batchsim` are for offline simulation, not an
in-cycle real-time rollout service. Keep the rollout interface reusable
from MATLAB optimization experiments and from the native controller block.

Related simulation-control follow-ups:
- **`mujoco_ros2_control` parity**: `~/step_simulation` (single step while
  paused) and `~/set_free_joint_state` have no Simulink counterpart yet.
  `reset_world` keyframe selection by name and `state_overrides` are not
  mapped; the reset topic resets to `initState` or the mask keyframe.
- **ROS 2 helper internals**: `mj_ros2helper_maskinit` refreshes nested ROS 2
  Subscribe/Publish blocks through internal MathWorks APIs
  (`ros.slros2.internal.*`). Recheck after each MATLAB release.

### Future: domain randomization

- **MATLAB/Simulink front end**: add a randomization config layer for model
  parameters, camera intrinsics/extrinsics, lighting/materials, sensor noise,
  initial conditions, and controller inputs. Include deterministic seeds and a
  manifest so exported datasets can be reproduced.
- **Runtime vs structural changes**: numeric `mjModel`/`mjData` perturbations
  can be applied at runtime for the C/MEX path; structural changes such as body
  topology, mesh assets, camera counts, or MJCF include graph should remain
  compile/export-time changes.
- **MJX batching path**: represent per-world randomized numeric fields as
  batched `mjx.Model`/`mjx.Data` arrays where possible. Avoid randomizing MJX
  structural numpy fields inside a tight loop because those force recompilation.
  This fits naturally with the future batch-rendering sidecar above.

## MuJoCo 4.1 Upgrade Notes

Target: MuJoCo 4.1.0, released 2026-12-01; planned blockset release
`4.1.0.0`. The three supported binary archives (Windows x86_64, Linux
x86_64 and Linux aarch64) are pinned in `tools/links.json` and verified by
SHA-256 before extraction. MuJoCo 4.1 includes the Studio executable,
Filament headers and assets, but the official Windows `mujoco.dll` does not
export the `mjrf_*` Filament API. The prebuilt Studio application therefore
does not make Filament directly linkable from this MEX build; a C++ Filament
integration would require a separate MuJoCo source build or an
external-process bridge.

The blockset's graphics path remains `GLFW + mjrContext + mjr_render +
mjr_readPixels` with an optional classic-OpenGL PBO readback. It does not run
MuJoCo Studio or Python `mujoco.viewer`. Studio is an independent application
and plugin framework layered over Filament's retained/asynchronous `mjrf`
API. OpenGL, Vulkan, headless/software and WebGL are Studio/Filament backends,
not values of the current Plant `readbackMode`. WebGL is a browser/WASM path
and is not a native MATLAB MEX renderer.

The 4.1 API audit found no source use of the removed `mjContact.H`,
`flg_coneHessian` argument, `geom_solmix` or `flex_solmix`. All S-function,
helper-MEX and shared renderer C++ units compile against the 4.1 headers.
The 4.1 runtime, plugin, generated-target, behavior-baseline, WSL, native
Linux and Pi runtime gates remain release acceptance criteria.

An isolated Windows C-ABI benchmark of the shipped models loaded the 4.0 and
4.1 DLLs in separate processes. MuJoCo 4.1 reported `mj_version() = 4001000`;
the dummy model improved from 27.05 to 23.15 microseconds/step and the Gen3
model from 50.43 to 47.78 microseconds/step (about 14.4% and 5.3%). These are
physics-only measurements, not Simulink camera/sample timings.

4.1-specific behavior to verify:

- CPU stepping performance versus the 4.0 benchmark, especially the
  camera-dominated matrix where upstream kernel gains may be diluted by
  rendering and pixel packing;
- free/tracking orthographic camera semantics after 4.1 began deriving the
  view height from camera distance and `global/fovy`;
- classic-renderer behavior for fisheye/distorted fixed cameras;
- cable and flex trajectories only where new 4.1 examples use the affected
  features;
- Filament RGB/depth/segmentation parity, if it is used experimentally.

Studio/Filament feasibility is tracked separately from the production 4.1
upgrade. A later in-process backend must own a `mjrfContext`, retained model
resources, render targets and asynchronous read requests, and must first
solve the missing binary-library linkage. The existing `mjr_*` PBO helper
does not transfer to that path. Classic OpenGL remains the default.

The README's 3.12-to-4.1 migration checklist and ROS 2 hardware-in-the-loop
notes should be kept with the release. In particular, regenerated 4.1 code
uses a shared hidden OpenGL window per Plant camera set, but the baseline
still renders every configured camera at each camera tick. Remote Fast DDS
subscribers, large raw-image QoS and generated-node catch-up behavior can
affect real-time rate independently of the renderer.

## MuJoCo 4.0 Compatibility Review (2026-11-09)

Review target: [4.0.0](https://github.com/google-deepmind/mujoco/releases/tag/4.0.0),
released 2026-11-06. This review preceded the runtime upgrade; the independent
keyframe initialization fix was first validated on 3.17.0. The installer now
targets 4.0.0; see the upgrade notes below for runtime validation.
Sources: [4.0 changelog](https://mujoco.readthedocs.io/en/4.0.0/changelog.html),
[state definitions](https://github.com/google-deepmind/mujoco/blob/4.0.0/include/mujoco/mjtype.h),
and [batch API](https://github.com/google-deepmind/mujoco/blob/4.0.0/include/mujoco/mjbatch.h).

### Initialization freeze (independent of the upgrade)

`mdlOutputs` runs before `mdlUpdate`. Applying `initState` forces a camera
frame immediately, but the worker previously started only in `mdlUpdate`.
The simulation therefore waited on a semaphore whose producer had not been
started. This also affects named keyframes with an initial time beyond the
camera interval. Camera-disabled state tests could not expose the deadlock.

Start the worker in `mdlOutputs` before any frame request and bound the
camera wait to 30 seconds with an explicit simulation error. Initialize named
keyframes through the existing reset helper so `mj_forward` computes camera
and body poses before that first frame. Regression
coverage includes keyframe/full-state input, two cameras with RGB/depth/ID
outputs, initial pause, reset while paused, repeated simulation, and
None/Local/Global visualization. The supplied extended example was later
trimmed and promoted to `examples/mj_gettingStarted_extended.slx`.

Validation on MATLAB R2025a with the 3.17.0 SDK: 30/30 tests in
`t_SimControlState`, `t_RenderingModes`, `t_CommandInputs` and
`t_SensorOutputs` passed, with no incomplete tests. The supplied extended
example (keyframe-vector `initState`, RGB/depth/segmentation cameras)
completed its full 10-second simulation in about 29 s wall time. Programmatic
`pause`, `continue` and `stop` each took effect within 0.15 s, and simulation
time stayed fixed while paused. Code Analyzer reported no
findings in the modified test class. Native semaphore checks covered timeout,
release-before-wait, token consumption and delayed notification.

### Upgrade risks and required checks

| Change in 4.0 | Repository impact / recommended action |
| --- | --- |
| Public structs gain fields, including plastic state and contact surface velocity | Rebuild all six MEX targets, the brick plugin, and generated Windows/Linux/aarch64 executables against matching SDKs. Never replace only the DLL/shared object. Add a header/runtime version check before loading models. Update `install.m` and `tools/mujocoBlocksetVersion.m` together only after validation. |
| `mjSTATE_PLASTIC` is included in `mjSTATE_INTEGRATION` | The existing `mj_stateSize`/`mj_getState`/`mj_setState` wrappers automatically include it after rebuilding. Do not hard-code a new vector length. Keyframe-layout vectors and `mj_state2key` do not capture plastic/rod reference state; use full state for continuation. Store runtime version, model fingerprint and state signature alongside snapshots; equal vector length alone does not establish compatibility. |
| Cable plugin and `<composite>` removed; 1D rods gain twist bodies/joints and reference state; flex stiffness/contact laws change | Migrate affected user models to `flexcomp`/elasticity, regenerate buses and keyframes, and address joints by name. Rod elasticity no longer supports `implicit`/`implicitfast`; use `discrete` or small-step Euler. `discrete` no longer accepts flex edge stiffness/damping: migrate to continuum elasticity or edge equality. No such elements were found in the shipped block/example/test sources reviewed. |
| Flex compiler restrictions and removed `flexvert` constraints | Audit unpinned flexes under articulated ancestors, materials indexed per element, and custom flex consumers. These are model/plugin concerns, not a reason to alter the generic sensor bus layout. Add deformable fixtures before claiming coverage. |
| Tendon `sidesite` wrapping semantics change | Review side-site placement and tendon-length trajectories for tendon-driven user robots. No `sidesite` usage was found in the shipped sources reviewed. |
| RK4 free/ball-joint orientation correction; saturated actuator implicit derivatives removed; convex collision fixes | Rebaseline free-body and actuator saturation trajectories. The brick stack explicitly uses RK4 with free bodies, so rerun its quantitative penetration/angular-speed checks, not just load/simulation smokes. Light force-limited links may require armature or a smaller timestep. |
| Static/mocap accelerometers now report gravitational proper acceleration | Add static, mocap and dynamic-at-rest sensor checks; update expected ROS IMU data deliberately rather than treating changed values as a bus failure. |
| Duplicate includes through different paths and previously invalid models now rejected | Validate generated Xacro/attach MJCF, height fields, tendon definitions, and camera sensor resolution. Preserve MuJoCo's actual XML compiler diagnostic in the plant error rather than only reporting an initialization failure. |
| Windows paths are interpreted as UTF-8 | Centralize MATLAB-to-UTF-8 conversion across S-function and helper MEX files; current `mxGetString`/`toAscii` and filesystem `.string()` paths are not a Unicode-safe contract. Test non-ASCII XML, asset and plugin paths. |
| Python distribution split into `mujoco-core`/`mujoco-studio`; Python 3.10 support removed | Does not affect the native installer. Review optional Python probes/sidecars separately and follow upstream's clean-upgrade instructions; do not make Python a plant dependency. |
| Filament rendering and headlight defaults change | Keep classic OpenGL as the supported baseline. Explicitly configure lighting for reproducible datasets. If adding Filament, validate depth conventions, `segid + 1`, resolution and pixel orientation rather than assuming byte-for-byte parity. |

### Feature priorities

1. **Native CPU batch rollouts first.** The `mjBatch` API already exists in
   3.17 and supplies threaded `mjb_rollout`, per-world model expansion,
   observations and per-world errors. Use a separate MEX for MPC, parameter
   sweeps and domain randomization instead of constructing many Simulink
   plants or a new hand-written worker pool. Use persistent data when sleep
   is enabled; benchmark control/state copy costs and deterministic results.
2. **Versioned state snapshots and diagnostics.** Add a snapshot helper with
   model/version metadata, fuller state continuation tests (history,
   plugins, sleep and plasticity), and warning/solver-timing output.
   Explicit errors and populated camera buffers are required acceptance
   criteria; successful node discovery or model startup is insufficient.
3. **Opt-in speculative contacts.** Add fast convex-object/thin-obstacle
   examples and compare tunneling, accuracy and wall time before enabling
   the MJCF flag. This is not a blanket remedy for SDF brick contacts or an
   arbitrarily large timestep: sweeps use pre-step velocity and ignore
   acceleration.
4. **Richer sensors and deformation examples.** Exercise contact/tactile and
   multi-ray rangefinder sensors through the existing dimension-driven bus
   machinery before introducing special ports. Add rod/cloth/plasticity
   examples with full-state replay and scene-object segmentation checks.
5. **Keep alternate rendering/batching optional.** Prototype Filament for
   dataset quality and MJX/Warp for large GPU batches as separate backends.
   Preserve the native plant and classic renderer, particularly on Pi/ROS 2;
   verify feature support, segmentation, memory use and transfer latency.
   Per-geom `castshadow` is a low-cost MJCF option worth documenting.
6. **Native model editing later.** A small `mjSpec` MEX could eventually
   replace the Windows-only `compile.exe` dependency in Xacro conversion.
   Keep structural changes outside the real-time step and rebuild buses and
   cached model artifacts when topology or runtime version changes.

Release gates: fresh MATLAB session for runtime/plugin replacement; matching
SDKs on all platforms; all local core/state/rendering tests; numeric brick
and actuator/IMU baselines; generated ROS 2 build plus strict changing
camera/clock checks on WSL/Pi. Do not advertise 4.0 support from this review
alone.

## MuJoCo 4.0 Upgrade Notes

The installer targets 4.0.0 on Windows x86_64, Linux x86_64 and Linux aarch64;
the blockset release identifier is 4.0.0.0. All three archives were verified
against the published SHA-256 files and GitHub release digests. The installer
now checks pinned hashes before deleting an installed SDK, and preserves
device-profile preferences during SDK replacement.

All six MEX targets (including the label-map helper), the brick SDF plugin
and its native smoke/stability executables build against the 4.0 headers.
The shared model loader checks the header/runtime version before loading
plugins or XML and preserves MuJoCo's XML compiler diagnostic. MATLAB
character paths use UTF-8 in the S-function and metadata MEX helpers;
filesystem plugin-directory discovery also preserves UTF-8. Generated
non-inlined S-functions convert their character-code-unit parameters to
UTF-8 rather than truncating them to single-byte characters.

The renderer remains classic OpenGL and explicitly uses
`mjDEPTH_ZERONEAR`; existing parsers therefore retain their depth convention.
Example MJCF files already pin `headlight active="1"`. No removed cable
plugin, `<composite>`, `flexvert`, flex or `sidesite` usage was found in the
shipped model sources. The Gen3 MJCF compiles without regeneration.
Full-state widths still come from `mj_stateSize(mjSTATE_INTEGRATION)`,
including plastic state on models that use it; keyframe vectors are not
full-state snapshots.

The five executable example scenarios passed their behavior checks before
recording `tests/baselines/examples_4.0.0.json`. Compared with 3.17, physics
metrics differ by at most 2.6e-15, depth and segmentation metrics are
unchanged, and the largest RGB channel-mean change is 0.302/255. The Gen3
cube lift remains 0.1483 m. New compatibility tests cover gravity readings
for fixed, mocap and dynamic-at-rest accelerometers, non-ASCII XML/include/
mesh paths through the helpers and plant, and preservation of an invalid
XML attribute in the compiler error.

The native RK4 brick-stack checker passes without changing the model or
thresholds: RMS angular speed 0.22685 rad/s, peak penetration 0.14082 mm,
and zero warnings (3.17: 0.228 rad/s and 0.141 mm).

The regression run recorded 90 passes, one failure and no incomplete tests
(`tests/results/upgrade-4.0.0.json`); the sole failure was a one-tick clock
change in the Pi pause assertion. The isolated strict Pi rerun passed
without code or threshold changes
(`tests/results/upgrade-4.0.0-pi-retry.json`), including build/deploy, three
nonconstant 320x240 images, changing IMU data, clock pause/resume and reset.
Keep that pause-command/clock delivery timing sensitivity visible rather
than treating the initial full run as entirely green. WSL package generation
passed; native Ubuntu deployment was excluded from this run. An isolated
negative ABI test also confirmed a 4.0 MEX rejects a 3.17 runtime with an
explicit header/runtime mismatch before loading XML.

Use a fresh MATLAB process for this ABI upgrade. On Windows, `clear mex`
does not necessarily unload registered plugin DLLs; restart desktop MATLAB
before simulating with rebuilt MEX files. Do not mix 3.17 plugins or
generated executables with the 4.0 runtime.

## MuJoCo 3.17 Upgrade Notes

Target: MuJoCo 3.17.0, released 2026-10-22; planned blockset version 3.17.0.0.
Baseline: public `main` at `3f8db89` (blockset 3.12.0.1).

Public history had been rewritten. The old local `main` at `f781b7f` had the
same tree as rewritten public commit `66ed4c8`, but was not its ancestor.
It is preserved as `archive/2026-10-30-main-before-public-sync`; `main` now
tracks `public/main` and `git pull --ff-only` succeeds. No remote history or
release tag was rewritten.

Review of the [3.13](https://github.com/google-deepmind/mujoco/releases/tag/3.13.0),
[3.14](https://github.com/google-deepmind/mujoco/releases/tag/3.14.0),
[3.15](https://github.com/google-deepmind/mujoco/releases/tag/3.15.0),
[3.16](https://github.com/google-deepmind/mujoco/releases/tag/3.16.0), and
[3.17](https://github.com/google-deepmind/mujoco/releases/tag/3.17.0) releases
found no required migration of the C APIs used by this wrapper. All MEX files,
plugins, and generated target executables must nevertheless be rebuilt against
matching headers and libraries because public struct layouts changed.

Model-dependent watchpoints remain: elastic flexes under implicit integrators
must migrate to `discrete`; actuator `dampratio` and shortcut-default inheritance
changed; weld/tendon force sensors and collision handling were corrected; solver
termination scaling changed. Existing exact dynamics baselines may need review.
The current classic OpenGL path does not use the renamed Filament APIs.

Execution gates (2026-10-30):

1. Rebuild public main with 3.12.0 in desktop MATLAB via `setupBuild; build`.
2. Record baseline local, WSL archive, and Pi runtime test results.
3. Update the installer, release helper, and all three platform SDK assets.
4. Use a fresh MATLAB session for the runtime swap; never replace a loaded
  brick SDF plugin and reuse it in the same process.
5. Rebuild and repeat the same regressions with
  `setenv('MJ_STRICT_PI_CAMERA','1')` so three nonconstant images are required.

Validation status: all three 3.17.0 SDK archives verified against published
SHA-256 digests; installation, six-target MEX rebuild, plugin rebuild, and
both release-version tests passed. The full regression recorded 38 passes,
one failure, and zero incomplete tests. Local rendering, camera sizing,
multi-input controls, Xacro conversion, and WSL archive generation passed.
The strict Pi test initially failed only on nonconstant camera content.

Root cause (2026-10-30): the Pi device profile disabled RGB output, which
removed the plant's RGB port; re-enabling RGB recreated the port without
reconnecting the downstream parser, so generated code published a
zero-filled image. Standalone MuJoCo 3.17 rendering on the Pi
(`tools/pi_render_probe.py` under `xvfb-run`, Mesa llvmpipe) produced valid
frames, isolating the fault to the Simulink port wiring. The runtime test now
applies RGB settings without the off/on transition and asserts the parser is
connected before building; the strict run then received three nonconstant
320x240 images. The underlying mask `replacer()` connection loss is tracked
for a fix with the plant state/control ports work.

Generated reports (ignored test artifacts):
- `tests/results/baseline-3.12-public-main.json`
- `tests/results/baseline-3.12-pi-discovery-before-stream.json`
- `tests/results/upgrade-3.17.0.json`
- `tests/results/upgrade-3.17.0-pi-headless.json`

Baseline observations: public main passed 38 tests, with the Pi graph check
failing despite message receipt. Discovering the graph before creating reliable
image subscribers resolved that failure. Strict testing then exposed constant
camera frames on 3.12.0; the test now requires three changing IMU samples and
three nonconstant images without weakening graph assertions. The 3.12 brick
stack had zero warnings but exceeded its existing RMS angular-speed threshold
(0.322 rad/s versus 0.25 rad/s); keep this as a numerical comparison point.
With 3.17.0, the same native stack checker passed without model changes:
RMS angular speed 0.228 rad/s, peak penetration 0.141 mm, and zero warnings.

## MuJoCo 3.12 Upgrade Notes

Upgrade review covered 3.9.0 through 3.12.0 against this repository's C API and
MJCF usage:

| Release | Relevant change | Blockset disposition |
| --- | --- | --- |
| 3.9 | `mjtnum.h` renamed to `mjtype.h` | Brick SDF include migrated. |
| 3.9 | `margin`/`gap` semantics changed | Shipped models use default `gap=0`; no migration required. |
| 3.10 | Threading API removed; `mj_fullM` changed | APIs are not used by the wrapper. |
| 3.11 | `mjv_moveCamera` dropped `mjvScene` | Both GUI call sites migrated. |
| 3.11 | `implicitfast` free-body integration changed | Brick SDF smoke covers finite contact behavior; add quantitative baseline later. |
| 3.12 | Custom binary textures removed; primitive UVs changed | No custom binary textures; shipped textured plane is infinite and retains origin anchoring. |
| 3.12 | DC motor semantics, flex contacts, mocap weld groups changed | Features are absent from shipped models; keep as user-model migration checks. |
| 3.12 | Box-box collision fixes | Rendering/core and brick contact smokes pass; add stack trajectory baseline later. |

Validation completed on 2026-08-23:

1. `install('ros2')` installed 3.12.0 headers and libraries for win64,
  linux-x86_64, and linux-aarch64.
2. MATLAB R2025a `setupBuild; build` rebuilt all six MEX targets with MSVC 2022.
3. `smoke_brick_sdf_plugin` passed native registration, label-map/sample-time,
  and Simulink `mj_sfun` execution.
4. `Core`, `Rendering`, and `NewFeature` tags passed 32/32 with no incomplete tests.
5. Remote WSL/Humble `rtwbuild` passed; the deployed executable resolves
  `libmujoco.so.3.12.0` and system GLFW after standard runtime staging.
6. The aarch64 Python target passed MuJoCo 3.12.0 falling-box/contact physics
  and a nonconstant 64x64 EGL render in an isolated Python 3.12 environment.
7. The Raspberry Pi/Jazzy `t_ROS2_PiRuntime` regression passed build, deploy,
  graph discovery, publisher, IMU, and camera checks against the 3.12 runtime.

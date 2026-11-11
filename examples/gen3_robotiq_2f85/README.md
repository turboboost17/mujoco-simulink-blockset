# Kinova Gen3 + Robotiq 2F-85 example assets

Robot assets for [`mj_gen3_robotiq.slx`](../mj_gen3_robotiq.slx): a Kinova Gen3 7-DoF arm with a
Robotiq 2F-85 gripper, a wrist RealSense D405 (colour and depth) and a fixed RealSense D435i
overview camera. The model picks a 4 cm cube off a table and lifts it by about 15 cm in 8 s.

| File | Purpose |
| --- | --- |
| `gen3_robotiq_2f85.xml`, `meshes/` | Generated MuJoCo model (do not edit by hand; regenerate instead). |
| `gen3_robotiq_2f85.urdf.xacro` | Wrapper xacro: robot arguments plus the example's MuJoCo overrides. |
| `build_gen3_robotiq_example.m` | Regenerates the MJCF and meshes from the vendored robot description. |
| `solve_gen3_pick_ik.m` | Re-derives the arm poses in [`gen3_pick_waypoints.m`](../gen3_pick_waypoints.m). |
| `LICENSE-kinova`, `LICENSE-robotiq` | Licences of the robot description and meshes. |

The scene [`mj_gen3_robotiq.xml`](../mj_gen3_robotiq.xml) includes the robot and adds the
table, the cube, the scene sensors and the `home` keyframe.

## Running the example

Open and run `examples/mj_gen3_robotiq.slx`. The **Pick reference** block plays the waypoint
table returned by `gen3_pick_waypoints` (loaded by the model workspace) into the Plant's control
bus:

- `joint_1` ... `joint_7`: position setpoints in rad;
- `rq_fingers_actuator`: gripper command, 0 (open) to 0.8 (closed).

The model logs:

- the sensor bus to `gen3Sensors` (timeseries; `cube_pos`, `cube_quat` and `gripper_pos` are
  added by the scene);
- the last camera frames to `rgbWrist`, `rgbOverview` and `depthWrist` (424×240 at 10 Hz).

Set **MaxDataPoints** on the camera To Workspace blocks to `inf` to keep every frame.

After a run, the cube is about 0.148 m above its start (`gen3Sensors.cube_pos`) and the gripper
holds it at about 0.52 rad (`gen3Sensors.gripper_pos`). The first camera frame of a run is
black because rendering is asynchronous: each frame arrives one camera sample later.

## Regenerating the robot model

```matlab
build_gen3_robotiq_example          % Windows only: calls MuJoCo's compile tool
```

This converts `gen3_robotiq_2f85.urdf.xacro` with `generate_mujoco_from_xacro_workspace`. It
resolves `$(find kortex_description)` against the vendored fixture in
`tests/fixtures/gen3_robotiq_ros2`. It then replaces `gen3_robotiq_2f85.xml`, `meshes/` and the
licence copies in this folder, keeping only the meshes that the MJCF references. Running the
example needs neither the script nor the fixture.

The `<mujoco_inputs>` block in the wrapper layers example-specific settings on top of the
unmodified robot description:

- `gravcomp="1"` on the arm links, like the gravity compensation of the Gen3's low-level
  controller.
- Joint damping of 1 N·m·s/rad. The converter's generic default of 100, combined with the
  9 N·m wrist effort limits, would cap the wrist joints at 0.09 rad/s.
- Position-actuator gains matching the MuJoCo Menagerie Gen3 model: kp/kv 2000/100 on the large
  actuators and 500/50 on the small ones. They replace the converter's generic 300/40.
- The D435i imager is moved off the arm to a fixed overview pose, with the D435i colour
  sensor's 42° vertical field of view.

Use the same `modify_element` mechanism to tune other robots converted with
`generate_mujoco_from_xacro_workspace`. The converter's defaults are deliberately conservative.

## Changing the pick

`gen3_pick_waypoints.m` stores the joint rows, so the example needs no toolbox to run. To move
the cube or change the heights, re-solve the poses (requires Robotics System Toolbox):

```matlab
pick = solve_gen3_pick_ik('CubeXY', [0.45 0.05]);   % prints rows for gen3_pick_waypoints.m
```

The helper rebuilds the portable URDF in a temporary folder (Windows only). Pass
`'Robot', importrobot(urdf, 'DataFormat', 'row')` to reuse an existing tree. If you move the
cube, also move it in `mj_gen3_robotiq.xml` (body `cube` and the `home` keyframe).

The gripper approaches top-down and closes along world x. Heights refer to the centre of the
finger pads, which sit 0.0196 m beyond `tool_frame`. Closing on the cube lowers the pads by
about 1 cm.

> **Tip: sensors on frame bodies.** `framepos`/`framequat` with `objtype="body"` report the
> body's inertial frame (`xipos`). For the generated massless frame bodies, such as
> `tool_frame` and `end_effector_link`, that frame does not coincide with the frame origin. Use
> `objtype="xbody"` to read the frame origin. That reading matches the URDF kinematics.

## Provenance and licences

- **Kinova Gen3 description and meshes**: `Kinovarobotics/ros_kortex` (`kortex_description`),
  BSD licence, Copyright (c) 2018 Kinova inc. See `LICENSE-kinova`.
- **Robotiq 2F-85 description and meshes**: `ros-industrial/robotiq`, BSD licence, Copyright
  (c) 2013 ROS-Industrial. See `LICENSE-robotiq` and the fixture's
  `kortex_description/grippers/robotiq_2f_85/README.md`.
- The sensor xacro and the MuJoCo gripper descriptor, which adds the closed-chain linkage and
  the actuator, are local additions in the vendored test fixture. See
  `tests/fixtures/gen3_robotiq_ros2/README.md`.

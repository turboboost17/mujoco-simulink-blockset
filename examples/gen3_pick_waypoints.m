function pick = gen3_pick_waypoints()
%gen3_pick_waypoints Joint-space pick-and-lift reference for mj_gen3_robotiq.
%   pick = gen3_pick_waypoints() returns the actuator setpoints that the
%   mj_gen3_robotiq model plays back through a From Workspace block
%   (linear interpolation, final value held):
%
%     pick.names  actuator names in control-bus order
%     pick.t      breakpoint times (s)
%     pick.ctrl   one row per breakpoint: joint_1..joint_7 (rad) and
%                 rq_fingers_actuator (0 = open .. 0.82 = closed)
%
%   Sequence: hold the Kinova "Home" pose, move above the 4 cm cube at
%   (0.5, 0, 0.02), descend, close the gripper, lift the cube by about
%   15 cm and hold.
%
%   The arm poses are top-down grasps solved with solve_gen3_pick_ik
%   (Robotics System Toolbox) on the example's URDF. The values are stored
%   here so that the example runs without that toolbox.
%
%   See also solve_gen3_pick_ik.

home  = [ 0.0000 0.2600 3.1400 -2.2700  0.0000  0.9600 1.5700];
above = [-0.0018 0.6158 3.1488 -1.5693 -0.0051 -0.9566 1.5777];
grasp = [-0.0017 0.7758 3.1485 -1.6542 -0.0074 -0.7116 1.5797];
lift  = [-0.0026 0.5538 3.1500 -1.4985 -0.0050 -1.0894 1.5777];
open = 0;
closed = 0.8;

pick.names = {'joint_1', 'joint_2', 'joint_3', 'joint_4', 'joint_5', ...
    'joint_6', 'joint_7', 'rq_fingers_actuator'};
pick.t = [0; 0.5; 2.5; 3.5; 4.0; 4.8; 5.3; 6.5; 8.0];
pick.ctrl = [
    home  open      % hold
    home  open
    above open      % approach
    grasp open      % descend
    grasp open      % settle
    grasp closed    % close
    grasp closed    % settle grip
    lift  closed    % lift
    lift  closed    % hold
    ];
end

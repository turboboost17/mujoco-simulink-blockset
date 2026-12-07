function pick = solve_gen3_pick_ik(varargin)
%solve_gen3_pick_ik Re-derive the arm poses stored in gen3_pick_waypoints.m.
%   pick = solve_gen3_pick_ik() rebuilds the example's portable URDF in a
%   temporary folder (build_gen3_robotiq_example, Windows only), solves
%   top-down grasp poses for the cube with inverseKinematics (Robotics System
%   Toolbox), prints the joint rows for gen3_pick_waypoints.m and returns a
%   waypoint struct with the same layout and timing.
%
%   The gripper approaches with tool_frame z pointing down and closes along
%   world x. Heights refer to the center of the finger pads with the gripper
%   open. The pad centers sit 0.0196 m beyond tool_frame along its z axis
%   (measured on the rq_*_finger_pad geoms in MuJoCo). Closing on the 4 cm
%   cube lowers them by about 1 cm, so the default grasp height of 0.04 m
%   holds the cube near its middle and keeps the pads clear of the table.
%
%   Name-value options:
%     'Robot'   rigidBodyTree of the portable URDF (DataFormat 'row'); skips
%               the rebuild.
%     'CubeXY'  cube position on the table in m (default [0.5 0]).
%     'AboveZ', 'GraspZ', 'LiftZ'  pad-center heights in m
%               (defaults 0.14, 0.04, 0.19).
%
%   See also gen3_pick_waypoints, build_gen3_robotiq_example,
%   inverseKinematics.

p = inputParser;
p.addParameter('Robot', [], @(x) isempty(x) || isa(x, 'rigidBodyTree'));
p.addParameter('CubeXY', [0.5 0], @(x) isnumeric(x) && numel(x) == 2);
p.addParameter('AboveZ', 0.14, @(x) isnumeric(x) && isscalar(x));
p.addParameter('GraspZ', 0.04, @(x) isnumeric(x) && isscalar(x));
p.addParameter('LiftZ', 0.19, @(x) isnumeric(x) && isscalar(x));
p.parse(varargin{:});
opt = p.Results;

robot = opt.Robot;
if isempty(robot)
    tmpOut = tempname;
    info = build_gen3_robotiq_example('OutputDir', tmpOut, 'KeepBuild', true);
    cleanup = onCleanup(@() localRemove({tmpOut, info.BuildDir}));
    robot = importrobot(info.PortableUrdfFile, 'DataFormat', 'row');
end

padOffset = 0.0196;
R = [[0; 1; 0] [1; 0; 0] [0; 0; -1]];   % tool x, y, z in world: close along x, point down

ref = gen3_pick_waypoints();
home = ref.ctrl(1, 1:7);
ik = inverseKinematics('RigidBodyTree', robot);
ik.SolverParameters.MaxIterations = 2000;
seed = homeConfiguration(robot);
seed(1:7) = home;

heights = [opt.AboveZ opt.GraspZ opt.LiftZ];
poses = zeros(3, 7);
for k = 1:3
    padCentre = [opt.CubeXY(:); heights(k)];
    T = [R, padCentre - padOffset * R(:, 3); 0 0 0 1];
    [q, sol] = ik('tool_frame', T, ones(1, 6), seed);
    if ~strcmp(sol.Status, 'success')
        error('solve_gen3_pick_ik:noSolution', ...
            'No IK solution for a pad-center height of %.3f m (%s).', heights(k), sol.Status);
    end
    poses(k, :) = q(1:7);
    seed = q;
end

names = {'above', 'grasp', 'lift'};
for k = 1:3
    fprintf('%-5s = [%s];\n', names{k}, strjoin(compose('%.4f', poses(k, :)), ' '));
end

pick = ref;
pick.ctrl(:, 1:7) = [home; home; poses(1, :); repmat(poses(2, :), 4, 1); poses(3, :); poses(3, :)];
end

function localRemove(folders)
for k = 1:numel(folders)
    if ~isempty(folders{k}) && isfolder(folders{k})
        try
            rmdir(folders{k}, 's');
        catch
        end
    end
end
end

function [metrics, simOut, info] = exampleRun(name)
%EXAMPLERUN Run a shipped example model for regression and summarize it.
%   [metrics, simOut, info] = EXAMPLERUN(name) runs examples/<name>.slx for
%   its regression stop time with pacing off and Video Viewers commented
%   out (in memory only; the model is closed without saving) and returns
%     metrics  struct of named numeric column vectors that t_Examples
%              compares with tests/baselines/examples_<MuJoCo version>.json
%     simOut   the Simulink.SimulationOutput
%     info     struct with fields stopTime and wallTime (s)
%
%   names = EXAMPLERUN() returns the names of the examples it can run.
%
%   The metric name prefix selects the comparison tolerance:
%     rgb_*    image channel mean / overall std (0-255)
%     depth_*  depth [min median max] (m)
%     seg_*    number of distinct segmentation labels
%     others   physics and state values
%
%   See also t_Examples, updateExampleBaselines, tRunSim.

stopTimes = struct( ...
    'mj_gettingStarted', '2', ...
    'mj_gettingStarted_extended', '4', ...
    'mj_res_test', '1', ...
    'mj_monitorTune', '1', ...
    'mj_gen3_robotiq', '8');
if nargin == 0
    metrics = fieldnames(stopTimes)';
    return
end
assert(isfield(stopTimes, name), 'exampleRun:unknownExample', ...
    'No regression settings for example "%s".', name);
modelFile = which([name '.slx']);
assert(~isempty(modelFile), 'exampleRun:notFound', '%s.slx is not on the MATLAB path.', name);

info.stopTime = stopTimes.(name);
[simOut, meta] = tRunSim(modelFile, StopTime=info.stopTime, Pacing='off', CommentViewers=true);
info.wallTime = meta.wallTime;

m = struct();
switch name
    case 'mj_gettingStarted'
        imu = squeeze(simOut.imu);
        m.imu_final = imu(:, end);
        m = addRgb(m, 'rgb_camera', simOut.rgbCamera);
        m = addRgb(m, 'rgb_perspective', simOut.rgbPerspective);
        m.depth_perspective = depthStats(simOut.depthPerspective);
        m.seg_perspective = segLabels(simOut.segPerspective);
    case 'mj_gettingStarted_extended'
        m.time_final = simOut.mjTime(end);
        m.state_final = simOut.keyframe(end, :)';
        m = addRgb(m, 'rgb_frame', simOut.rgbFrame);
    case 'mj_res_test'
        m = addRgb(m, 'rgb_camera', simOut.rgbCamera);
        m = addRgb(m, 'rgb_perspective', simOut.rgbPerspective);
        m.depth_perspective = depthStats(simOut.depthPerspective);
        m.seg_camera = segLabels(simOut.segCamera);
    case 'mj_monitorTune'
        m = addRgb(m, 'rgb_frame', simOut.rgbFrame);
    case 'mj_gen3_robotiq'
        s = simOut.gen3Sensors;
        cube = squeeze(s.cube_pos.Data);
        m.cube_final = cube(:, end);
        m.cube_lift = cube(3, end) - cube(3, 1);
        m.gripper_final = s.gripper_pos.Data(end);
        joints = zeros(7, 1);
        for k = 1:7
            joints(k) = s.(sprintf('joint_%d_pos', k)).Data(end);
        end
        m.joints_final = joints;
        m = addRgb(m, 'rgb_wrist', simOut.rgbWrist);
        m = addRgb(m, 'rgb_overview', simOut.rgbOverview);
        m.depth_wrist = depthStats(simOut.depthWrist);
end
metrics = m;
end

function m = addRgb(m, prefix, img)
img = double(img(:, :, :, end));
m.([prefix '_mean']) = squeeze(mean(img, [1 2]));
m.([prefix '_std']) = std(img(:));
end

function v = depthStats(depth)
d = double(depth(:, :, end));
v = [min(d(:)); median(d(:)); max(d(:))];
end

function n = segLabels(seg)
px = reshape(seg(:, :, :, end), [], size(seg, 3));
n = size(unique(px, 'rows'), 1);
end

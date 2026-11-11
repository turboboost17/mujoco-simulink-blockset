classdef t_Examples < matlab.unittest.TestCase
    % Shipped example models as regression tests.
    %
    % Each example runs for a short stop time with pacing off and Video
    % Viewers commented out (see exampleRun). The tests check what the
    % example demonstrates, keep a wall-time budget and compare summary
    % metrics with the baseline for the installed MuJoCo version,
    % tests/baselines/examples_<MuJoCo version>.json.
    %
    % After an intended change or a MuJoCo upgrade, review the behavior
    % checks and the drift printed by updateExampleBaselines, then commit
    % the regenerated baseline. Drift against the newest older-version
    % baseline is also logged at Detailed verbosity; it never fails a test.

    properties (Constant)
        % Physics is bit-identical between runs on one machine and rendered
        % metrics differ by < 1e-3; the image tolerances leave room for
        % other GPUs and drivers.
        PhysAbsTol = 1e-6
        PhysRelTol = 1e-6
        RgbTol = 2         % channel mean / std, 0-255 intensity units
        DepthTol = 5e-3    % m
        WallBudget = 60    % s per example run, twice that for Gen3
    end

    properties (TestParameter)
        Example
    end

    properties
        Current
        Previous
    end

    methods (Static, TestParameterDefinition)
        function Example = listExampleModels()
            files = dir(fullfile(fileparts(fileparts(mfilename('fullpath'))), 'examples', '*.slx'));
            Example = erase({files.name}, '.slx');
        end
    end

    methods (TestClassSetup)
        function setupEnv(testCase)
            testCase.applyFixture(MujocoEnvFixture());
            [testCase.Current, testCase.Previous] = exampleBaselines();
        end
    end

    methods (Test, TestTags = {'Examples'})

        function baselineFileForCurrentVersion(testCase)
            testCase.assertNotEmpty(testCase.Current.data, sprintf( ...
                'Missing %s. Run updateExampleBaselines and review the results.', ...
                testCase.Current.file));
            testCase.verifyEqual(sort(fieldnames(testCase.Current.data.examples))', ...
                sort(exampleRun()), 'The baseline does not cover every example.');
        end

        function modelIsRegressionReady(testCase, Example)
            file = which([Example '.slx']);
            info = Simulink.MDLInfo(file);
            testCase.verifyEqual(info.LastModifiedBy, 'MuJoCo Simulink Blockset', ...
                'Saved with a user name; set ModifiedByFormat before saving.');
            isRos = contains(Example, 'ROS');
            if isRos
                testCase.assumeNotEmpty(ver('ros'), 'ROS Toolbox is not installed.');
            else
                testCase.verifyTrue(ismember(Example, exampleRun()), ...
                    'The example has no regression run in exampleRun.');
            end

            load_system(file);
            testCase.addTeardown(@() close_system(Example, 0));
            testCase.verifyEqual(get_param(Example, 'Creator'), 'MuJoCo Simulink Blockset');
            testCase.verifyEqual(get_param(Example, 'Solver'), 'FixedStepDiscrete');
            if ~contains(Example, 'monitorTune')
                testCase.verifyTrue(isfinite(str2double(get_param(Example, 'StopTime'))), ...
                    'Only the interactive tuning examples run forever.');
            end
            if ~strcmp(Example, 'mj_gen3_robotiq')
                testCase.verifyEqual(get_param(Example, 'EnablePacing'), 'off');
            end

            plants = find_system(Example, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
                'ReferenceBlock', 'mjLib/MuJoCo Plant');
            testCase.verifyNotEmpty(plants, 'No library-linked MuJoCo Plant block.');
            for i = 1:numel(plants)
                xml = get_param(plants{i}, 'xmlFile');
                testCase.verifyEmpty(fileparts(xml), ...
                    sprintf('%s uses a folder-specific MJCF path "%s".', plants{i}, xml));
                testCase.verifyNotEmpty(which(xml), sprintf('%s is not on the path.', xml));
            end

            viewers = find_system(Example, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
                'BlockType', 'VideoViewer', 'Commented', 'off');
            if ~isRos
                testCase.verifyEmpty(viewers, 'Video Viewers open windows during tests.');
            end
        end
    end

    methods (Test, TestTags = {'Examples', 'ROS2'})

        function monitorTuneRosUpdates(testCase)
            testCase.assumeNotEmpty(ver('ros'), 'ROS Toolbox is not installed.');
            load_system('mj_monitorTune_ROS');
            testCase.addTeardown(@() close_system('mj_monitorTune_ROS', 0));
            set_param('mj_monitorTune_ROS', 'SimulationCommand', 'update');
        end
    end

    methods (Test, TestTags = {'Examples', 'Rendering'})

        function gettingStarted(testCase)
            [m, out] = testCase.runExample('mj_gettingStarted');
            imu = squeeze(out.imu);
            testCase.verifyEqual(vecnorm(imu), ones(1, size(imu, 2)), 'AbsTol', 1e-6, ...
                'The imu framequat is not a unit quaternion.');
            testCase.verifyGreaterThan(max(max(imu, [], 2) - min(imu, [], 2)), 0.01, ...
                'The arm does not move.');
            testCase.verifyImage(m, 'rgb_camera');
            testCase.verifyImage(m, 'rgb_perspective');
            testCase.verifyDepth(m.depth_perspective);
            testCase.verifyGreaterThanOrEqual(m.seg_perspective, 3, ...
                'Too few segmentation labels.');
        end

        function gettingStartedExtended(testCase)
            [m, out] = testCase.runExample('mj_gettingStarted_extended');
            t = out.tout;
            mjTime = out.mjTime(:);
            state = out.keyframe;
            at = @(x) find(abs(t - x) < 1e-9, 1);

            % initState is the 'raised' key (qpos(1) = 1.2)
            testCase.verifyEqual([mjTime(at(0)) state(at(0), 2)], [0 1.2], 'AbsTol', 1e-9, ...
                'The model does not start from the initState input.');
            testCase.verifyEqual(mjTime(at(0.9)), 0.9, 'AbsTol', 1e-9);
            testCase.verifyEqual([mjTime(at(1)) state(at(1), 2)], [0 1.2], 'AbsTol', 1e-9, ...
                'The reset at t = 1 s does not restore initState.');
            paused = (at(2):at(2.5))';
            testCase.verifyEqual(state(paused, :), repmat(state(paused(1), :), numel(paused), 1), ...
                'Time or state changes while paused (t = 2 to 2.5 s).');
            testCase.verifyEqual(mjTime(paused(1)), 1, 'AbsTol', 1e-9);
            testCase.verifyEqual(m.time_final, 2.5, 'AbsTol', 1e-9);
            testCase.verifyImage(m, 'rgb_frame');
        end

        function resolutionTest(testCase)
            [m, out] = testCase.runExample('mj_res_test');
            % camWidth [320 256] and camHeight [240 144] in the model
            testCase.verifySize(out.rgbPerspective, [240 320 3]);
            testCase.verifySize(out.depthPerspective, [240 320]);
            testCase.verifySize(out.rgbCamera, [144 256 3]);
            testCase.verifySize(out.segCamera, [144 256 3]);
            testCase.verifyImage(m, 'rgb_camera');
            testCase.verifyImage(m, 'rgb_perspective');
            testCase.verifyDepth(m.depth_perspective);
            testCase.verifyGreaterThanOrEqual(m.seg_camera, 3, 'Too few segmentation labels.');
        end

        function monitorTune(testCase)
            m = testCase.runExample('mj_monitorTune');
            testCase.verifyImage(m, 'rgb_frame');
        end
    end

    methods (Test, TestTags = {'Examples', 'Rendering', 'Gen3'})

        function gen3Robotiq(testCase)
            [m, out] = testCase.runExample('mj_gen3_robotiq', 2);
            pick = gen3_pick_waypoints();
            testCase.verifyGreaterThan(m.cube_lift, 0.05, 'The cube was not lifted.');
            testCase.verifyEqual(m.gripper_final, 0.52, 'AbsTol', 0.05, ...
                'The gripper is not closed on the cube.');
            testCase.verifyEqual(m.joints_final, pick.ctrl(end, 1:7)', 'AbsTol', 0.02, ...
                'The arm did not reach the lift pose.');

            s = out.gen3Sensors;
            quat = squeeze(s.imu_quat.Data);
            testCase.verifyEqual(vecnorm(quat), ones(1, size(quat, 2)), 'AbsTol', 1e-6, ...
                'imu_quat is not a unit quaternion.');
            ft = [squeeze(s.force_torque_force.Data); squeeze(s.force_torque_torque.Data)];
            testCase.verifyTrue(all(isfinite(ft), 'all'), 'Force/torque is not finite.');
            testCase.verifyImage(m, 'rgb_wrist');
            testCase.verifyImage(m, 'rgb_overview');
            testCase.verifyDepth(m.depth_wrist);
        end
    end

    methods (Access = private)

        function [m, out] = runExample(testCase, name, budgetScale)
            if nargin < 3
                budgetScale = 1;
            end
            [m, out, info] = exampleRun(name);
            testCase.verifyLessThan(info.wallTime, budgetScale * testCase.WallBudget, ...
                sprintf('%s s of simulation took %.1f s.', info.stopTime, info.wallTime));
            testCase.verifyBaseline(name, m);
            testCase.logDrift(name, m);
        end

        function verifyBaseline(testCase, name, m)
            if isempty(testCase.Current.data) || ~isfield(testCase.Current.data.examples, name)
                testCase.log(matlab.unittest.Verbosity.Terse, ...
                    sprintf('No %s baseline in %s.', name, testCase.Current.file));
                return
            end
            base = testCase.Current.data.examples.(name);
            testCase.verifyEqual(sort(fieldnames(m)), sort(fieldnames(base)), ...
                'Metrics differ from the baseline; run updateExampleBaselines after review.');
            fields = intersect(fieldnames(m), fieldnames(base));
            for i = 1:numel(fields)
                f = fields{i};
                msg = sprintf('%s.%s differs from %s.', name, f, testCase.Current.file);
                if startsWith(f, 'rgb_')
                    testCase.verifyEqual(m.(f), base.(f), 'AbsTol', testCase.RgbTol, msg);
                elseif startsWith(f, 'depth_')
                    testCase.verifyEqual(m.(f), base.(f), 'AbsTol', testCase.DepthTol, msg);
                elseif startsWith(f, 'seg_')
                    testCase.verifyEqual(m.(f), base.(f), msg);
                else
                    testCase.verifyEqual(m.(f), base.(f), 'AbsTol', testCase.PhysAbsTol, ...
                        'RelTol', testCase.PhysRelTol, msg);
                end
            end
        end

        function logDrift(testCase, name, m)
            if isempty(testCase.Previous.data) || ~isfield(testCase.Previous.data.examples, name)
                return
            end
            old = testCase.Previous.data.examples.(name);
            fields = intersect(fieldnames(m), fieldnames(old));
            lines = cell(numel(fields), 1);
            for i = 1:numel(fields)
                f = fields{i};
                if isequal(size(m.(f)), size(old.(f)))
                    lines{i} = sprintf('  %-24s max |diff| %.3g', f, max(abs(m.(f)(:) - old.(f)(:))));
                else
                    lines{i} = sprintf('  %-24s size %s -> %s', f, ...
                        mat2str(size(old.(f))), mat2str(size(m.(f))));
                end
            end
            testCase.log(matlab.unittest.Verbosity.Detailed, sprintf('%s drift against MuJoCo %s:\n%s', ...
                name, testCase.Previous.version, strjoin(lines, newline)));
        end

        function verifyImage(testCase, m, prefix)
            testCase.verifyGreaterThan(m.([prefix '_std']), 5, [prefix ' is nearly uniform.']);
            testCase.verifyGreaterThan(min(m.([prefix '_mean'])), 5, [prefix ' is nearly black.']);
        end

        function verifyDepth(testCase, depth)
            % depth is [min; median; max] in m
            testCase.verifyGreaterThan(depth(1), 0, 'Depth is not positive.');
            testCase.verifyGreaterThan(depth(3), depth(1), 'Depth is uniform.');
        end
    end
end

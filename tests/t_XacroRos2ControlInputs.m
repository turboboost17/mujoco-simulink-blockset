classdef t_XacroRos2ControlInputs < matlab.unittest.TestCase
    % Xacro -> MJCF handling of the optional <ros2_control> and
    % <mujoco_inputs> blocks, following mujoco_ros2_control conventions.
    %
    % Windows-only: the converter invokes the bundled compile.exe under
    % lib/win64/mujoco/bin.

    properties
        MjcfText char = ''
        Result struct = struct()
    end

    methods (TestClassSetup)
        function buildArtifacts(testCase)
            testCase.applyFixture(MujocoEnvFixture());
            testCase.assumeTrue(ispc, ...
                'compile.exe is Windows-only (lib/win64); skipping.');

            fixtureRoot = fullfile(fileparts(mfilename('fullpath')), ...
                'fixtures', 'ros2_control_inputs');
            xacro = fullfile(fixtureRoot, 'robot.urdf.xacro');
            outDir = tempname;
            testCase.addTeardown(@() t_XacroRos2ControlInputs.safeRmdir(outDir));

            res = testCase.verifyWarning(@() generate_mujoco_from_xacro_workspace(xacro, ...
                'WorkspaceRoot', fixtureRoot, ...
                'OutputDir', outDir, ...
                'Gripper', '', ...
                'ForceRebuild', true), ...
                'mujoco:xacro:unsupportedProcessedInputs');
            testCase.Result = res;
            testCase.MjcfText = fileread(res.PortableMjcfFile);
        end
    end

    methods (Test, TestTags = {'NewFeature', 'Xacro'})

        function actuatorsNamedAfterRos2ControlJoints(testCase)
            names = regexp(testCase.MjcfText, '<general name="([^"]+)"', 'tokens');
            names = cellfun(@(c) c{1}, names, 'UniformOutput', false);
            testCase.verifyEqual(names, {'joint1', 'joint2', 'joint3'});
            testCase.verifyEqual(cellstr(testCase.Result.ActuatedJoints(:)'), ...
                {'joint1', 'joint2', 'joint3'});
        end

        function actuatorTypeFromCommandInterface(testCase)
            % Compiled MJCF normalizes <position>/<velocity>/<motor> to <general>.
            testCase.verifyMatches(testCase.actuator('joint1'), 'biasprm="0 -300 -40"');
            testCase.verifyMatches(testCase.actuator('joint2'), 'biasprm="0 0 -40"');
            testCase.verifyEmpty(regexp(testCase.actuator('joint3'), 'bias', 'once'), ...
                'effort joint should be a plain motor');
        end

        function ros2ControlSensorNaming(testCase)
            for name = {'tool_imu_quat', 'tool_imu_gyro', 'tool_imu_accel', ...
                    'wrist_ft_f', 'wrist_ft_torque'}
                testCase.verifyMatches(testCase.MjcfText, ['name="' name{1} '"']);
            end
            testCase.verifyEmpty(regexp(testCase.MjcfText, 'imu_acc"', 'once'));
        end

        function rawAndSceneInputsMerged(testCase)
            testCase.verifyMatches(testCase.MjcfText, '<option timestep="0.004"');
            testCase.verifyMatches(testCase.MjcfText, '<jointpos[^>]*name="joint1_raw_pos"');
            testCase.verifyMatches(testCase.MjcfText, '<geom name="scene_floor"');
        end

        function modifyElementApplied(testCase)
            testCase.verifyMatches(testCase.MjcfText, '<joint name="joint1"[^>]*damping="2.5"');
        end
    end

    methods (Access = private)
        function txt = actuator(testCase, name)
            txt = regexp(testCase.MjcfText, ...
                ['<general name="' name '"[^>]*>'], 'match', 'once');
            testCase.assertNotEmpty(txt, ['actuator ' name ' missing']);
        end
    end

    methods (Static, Access = private)
        function safeRmdir(folder)
            if isfolder(folder)
                try
                    rmdir(folder, 's');
                catch
                end
            end
        end
    end
end

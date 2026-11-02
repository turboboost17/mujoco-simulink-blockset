classdef t_ROS2Helpers < matlab.unittest.TestCase
    % mjRos2Lib helpers in normal-mode simulation: the Clock helper publishes
    % plant time on /clock and the Sim Control helper pauses and resets the
    % plant from std_msgs topics. Runs a paced (real-time) simulation and
    % talks to it from a MATLAB ROS 2 node.

    properties
        XmlPath
    end

    methods (TestClassSetup)
        function addFixture(testCase)
            testCase.assumeNotEmpty(ver('ros'), 'ROS Toolbox not installed');
            testCase.applyFixture(MujocoEnvFixture());
            tmp = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            testCase.XmlPath = fullfile(tmp, 'ros2_helpers.xml');
            fid = fopen(testCase.XmlPath, 'w');
            fprintf(fid, ['<mujoco><option timestep="0.002"/><worldbody>' ...
                '<body name="arm" pos="0 0 1"><joint name="hinge" type="hinge" axis="0 1 0"/>' ...
                '<geom type="capsule" fromto="0 0 0 0.3 0 0" size="0.03"/></body></worldbody>' ...
                '<actuator><motor name="hinge" joint="hinge"/></actuator>' ...
                '<sensor><jointpos name="hinge_pos" joint="hinge"/></sensor></mujoco>']);
            fclose(fid);
        end
    end

    methods (Test, TestTags = {'ROS2Helpers','NewFeature'})

        function clockPauseResetLoopback(testCase)
            ns = sprintf('/mjtest_%d', randi(1e6));
            mdl = testCase.buildModel(ns);

            node = ros2node(sprintf('mj_helpers_tester_%d', randi(1e6)));
            clockSub = ros2subscriber(node, [ns '/clock'], 'rosgraph_msgs/Clock', ...
                'History', 'keeplast', 'Depth', 1);
            pausePub = ros2publisher(node, [ns '/set_pause'], 'std_msgs/Bool');
            resetPub = ros2publisher(node, [ns '/reset_world'], 'std_msgs/Empty');
            testCase.addTeardown(@() delete(node));

            set_param(mdl, 'SimulationCommand', 'start');
            testCase.addTeardown(@() t_ROS2Helpers.stopSim(mdl));
            readClock = @() double(clockSub.LatestMessage.clock.sec) + ...
                1e-9 * double(clockSub.LatestMessage.clock.nanosec);

            testCase.waitUntil(@() ~isempty(clockSub.LatestMessage) && readClock() > 0.3, 15);
            running = readClock();
            testCase.verifyGreaterThan(running, 0);

            m = ros2message(pausePub); m.data = true; send(pausePub, m);
            pause(0.5);
            held = readClock();
            pause(0.5);
            testCase.verifyEqual(readClock(), held, 'Clock must hold while paused');

            m.data = false; send(pausePub, m);
            testCase.waitUntil(@() readClock() > held + 0.2, 10);
            beforeReset = readClock();

            send(resetPub, ros2message(resetPub));
            testCase.waitUntil(@() readClock() < beforeReset - 0.1, 10);
            testCase.verifyLessThan(readClock(), beforeReset, 'Reset must restart plant time');
        end
    end

    methods (Access = private)
        function mdl = buildModel(testCase, ns)
            mdl = sprintf('tROS2Helpers_%d', randi(1e6));
            new_system(mdl);
            testCase.addTeardown(@() close_system(mdl, 0));
            load_system('mjLib'); load_system('mjRos2Lib');
            blk = [mdl '/plant'];
            add_block('mjLib/MuJoCo Plant', blk, 'Position', [300 100 500 300]);
            set_param(blk, 'xmlFileRel', testCase.XmlPath, 'xmlFile', testCase.XmlPath, ...
                'renderingType', 'None', 'rgbOutOption', 'off', 'depthOutOption', 'off', ...
                'segmentationOutOption', 'off', 'controlInterfaceType', 'Vector', ...
                'timeOutOption', 'on', 'stateOutOption', 'None', 'initStateInOption', 'None', ...
                'pauseInOption', 'on', 'resetInOption', 'on');
            set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
                'StopTime', '30', 'EnablePacing', 'on', 'PacingRate', '1');
            add_block('simulink/Sources/Constant', [mdl '/u'], 'Value', '0.5', 'Position', [50 100 80 120]);
            add_line(mdl, 'u/1', 'plant/1');
            add_block('mjRos2Lib/MuJoCo ROS 2 Sim Control', [mdl '/simctl'], ...
                'Position', [80 180 220 260], 'sampleTime', '0.002', ...
                'pauseTopic', [ns '/set_pause'], 'resetTopic', [ns '/reset_world']);
            add_line(mdl, 'simctl/1', 'plant/2');
            add_line(mdl, 'simctl/2', 'plant/3');
            add_block('mjRos2Lib/MuJoCo ROS 2 Clock', [mdl '/clock'], ...
                'Position', [600 150 720 200], 'clockTopic', [ns '/clock']);
            ph = get_param(blk, 'PortHandles');
            timePort = str2double(get_param([blk '/time'], 'Port'));
            add_line(mdl, ph.Outport(timePort), get_param([mdl '/clock'], 'PortHandles').Inport(1));
        end

        function waitUntil(testCase, cond, timeout)
            t = tic;
            while toc(t) < timeout
                try
                    if cond(), return; end
                catch
                end
                pause(0.05);
            end
            testCase.assertFail('Timed out waiting for condition');
        end
    end

    methods (Static, Access = private)
        function stopSim(mdl)
            if bdIsLoaded(mdl) && ~strcmp(get_param(mdl, 'SimulationStatus'), 'stopped')
                set_param(mdl, 'SimulationCommand', 'stop');
                t = tic;
                while ~strcmp(get_param(mdl, 'SimulationStatus'), 'stopped') && toc(t) < 10
                    pause(0.1);
                end
            end
        end
    end
end

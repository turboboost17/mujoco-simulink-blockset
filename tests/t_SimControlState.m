classdef t_SimControlState < matlab.unittest.TestCase
    % Simulation control and state I/O of the MuJoCo Plant block:
    % time output, keyframe/full state outputs, initial state input,
    % pause and reset inputs.

    properties
        TmpDir
        XmlPath
        CameraXmlPath
    end

    properties (TestParameter)
        cameraInitMode = {'Keyframe vector', 'Full state vector'}
        cameraRendering = {'None', 'Local', 'Global'}
        invalidPhysicsSteps = {'0', '1.5', '1001', 'NaN'}
    end

    methods (TestClassSetup)
        function addFixture(testCase)
            testCase.applyFixture(MujocoEnvFixture());
            testCase.TmpDir = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            testCase.XmlPath = fullfile(testCase.TmpDir, 'sim_control_state.xml');
            fid = fopen(testCase.XmlPath, 'w');
            % Contact (ball on floor) makes warmstart matter; mocap body exercises mpos/mquat
            fprintf(fid, ['<mujoco>\n' ...
                '  <option timestep="0.002"/>\n' ...
                '  <worldbody>\n' ...
                '    <geom name="floor" type="plane" size="2 2 0.1"/>\n' ...
                '    <body name="target" mocap="true" pos="0.5 0 0.5"><geom type="box" size="0.02 0.02 0.02" contype="0" conaffinity="0"/></body>\n' ...
                '    <body name="arm" pos="0 0 1">\n' ...
                '      <joint name="hinge" type="hinge" axis="0 1 0" damping="0.1"/>\n' ...
                '      <geom type="capsule" fromto="0 0 0 0.3 0 0" size="0.03"/>\n' ...
                '    </body>\n' ...
                '    <body name="ball" pos="0.6 0 0.3">\n' ...
                '      <freejoint name="ball_free"/>\n' ...
                '      <geom type="sphere" size="0.05" mass="0.2"/>\n' ...
                '    </body>\n' ...
                '  </worldbody>\n' ...
                '  <actuator>\n' ...
                '    <motor name="hinge" joint="hinge" gear="1"/>\n' ...
                '  </actuator>\n' ...
                '  <sensor>\n' ...
                '    <jointpos name="hinge_pos" joint="hinge"/>\n' ...
                '  </sensor>\n' ...
                '  <keyframe>\n' ...
                '    <key name="home" time="0" qpos="0.3 0.6 0 0.3 1 0 0 0" ctrl="0" mpos="0.5 0 0.5" mquat="1 0 0 0"/>\n' ...
                '  </keyframe>\n' ...
                '</mujoco>\n']);
            fclose(fid);
            testCase.CameraXmlPath = fullfile(testCase.TmpDir, 'sim_control_cameras.xml');
            xml = strrep(fileread(testCase.XmlPath), '<worldbody>', ...
                ['<visual><global offwidth="64" offheight="48"/></visual><worldbody>' ...
                 '<camera name="front" pos="0 -3 2" xyaxes="1 0 0 0 0.3 1"/>' ...
                 '<camera name="top" pos="0 0 3"/>']);
            xml = strrep(xml, 'name="home" time="0"', 'name="home" time="9"');
            fid = fopen(testCase.CameraXmlPath, 'w');
            fprintf(fid, '%s', xml);
            fclose(fid);
        end
    end

    methods (Test, TestTags = {'Core','SimControlState','NewFeature'})

        function stateDimsMatchModel(testCase)
            [~, ~, ~, ~, ~, ~, stateDims] = mj_initbus(testCase.XmlPath);
            % nq=1+7, nv=1+6, na=0, nu=1, nmocap=1
            testCase.verifyEqual(stateDims(1:5), [8 7 0 1 1]);
            testCase.verifyEqual(stateDims(6), 1 + 8 + 7 + 0 + 1 + 3 + 4);
            testCase.verifyGreaterThan(stateDims(7), stateDims(6));
            [busName, layout] = mj_statebus(stateDims);
            bus = evalin('base', busName);
            testCase.verifyEqual({bus.Elements.Name}, {'time','qpos','qvel','ctrl','mpos','mquat'});
            testCase.verifyEqual(sum([layout.length]), stateDims(6));
        end

        function portsFollowMaskOptions(testCase)
            [mdl, blk] = testCase.buildModel('Both', 'Full state vector', true, true);
            testCase.verifyEqual(get_param([blk '/time'], 'BlockType'), 'Outport');
            testCase.verifyEqual(get_param([blk '/state'], 'BlockType'), 'Outport');
            testCase.verifyEqual(get_param([blk '/fullState'], 'BlockType'), 'Outport');
            testCase.verifyEqual(get_param([blk '/initState'], 'BlockType'), 'Inport');
            testCase.verifyEqual(get_param([blk '/pause'], 'BlockType'), 'Inport');
            testCase.verifyEqual(get_param([blk '/reset'], 'BlockType'), 'Inport');
            ph = get_param(blk, 'PortHandles');
            testCase.verifyEqual(numel(ph.Inport), 4);   % u, initState, pause, reset
            testCase.verifyEqual(numel(ph.Outport), 4);  % sensor, time, state, fullState

            set_param(blk, 'timeOutOption', 'off', 'stateOutOption', 'None', ...
                'initStateInOption', 'None', 'pauseInOption', 'off', 'resetInOption', 'off');
            set_param(mdl, 'SimulationCommand', 'update');
            ph = get_param(blk, 'PortHandles');
            testCase.verifyEqual(numel(ph.Inport), 1);
            testCase.verifyEqual(numel(ph.Outport), 1);
        end

        function timeOutputMatchesSimulationTime(testCase)
            mdl = testCase.buildModel('None', 'None', false, false);
            out = sim(mdl, 'StopTime', '0.1');
            t = testCase.signal(out, 'time');
            testCase.verifyEqual(t.Data(:), t.Time(:), 'AbsTol', 1e-9);
        end

        function keyframeStateBusStartsAtKeyframe(testCase)
            mdl = testCase.buildModel('Keyframe bus', 'None', false, false);
            out = sim(mdl, 'StopTime', '0.02');
            s = testCase.signal(out, 'state');
            testCase.verifyEqual(s.qpos.Data(:, :, 1), [0.3 0.6 0 0.3 1 0 0 0]', 'AbsTol', 1e-12);
            testCase.verifyEqual(s.mpos.Data(:, :, 1), [0.5 0 0.5]', 'AbsTol', 1e-12);
            testCase.verifyEqual(s.time.Data(1), 0, 'AbsTol', 1e-12);
        end

        function fullStateContinuationIsBitExact(testCase)
            nSteps = 100; dt = 0.002;
            mdl = testCase.buildModel('Full state vector', 'None', false, false);
            ref = testCase.matrix(testCase.signal(sim(mdl, 'StopTime', num2str(2*nSteps*dt)), 'fullState'));
            first = testCase.matrix(testCase.signal(sim(mdl, 'StopTime', num2str(nSteps*dt)), 'fullState'));
            xN = first(end, :);
            testCase.verifyEqual(xN, ref(nSteps+1, :), 'Split run must reproduce the reference');

            close_system(mdl, 0);
            mdl = testCase.buildModel('Full state vector', 'Full state vector', false, false);
            set_param([mdl '/x0'], 'Value', mat2str(xN', 17));
            cont = testCase.matrix(testCase.signal(sim(mdl, 'StopTime', num2str(nSteps*dt)), 'fullState'));
            testCase.verifyEqual(cont(1, :), xN);
            testCase.verifyEqual(cont, ref(nSteps+1:end, :), ...
                'Continuation from the full state must be bit-exact');
        end

        function keyframeVectorInitAndState2Key(testCase)
            mdl = testCase.buildModel('Keyframe bus', 'Keyframe vector', false, false);
            [~, ~, ~, ~, ~, ~, stateDims] = mj_initbus(testCase.XmlPath);
            x0 = zeros(stateDims(6), 1);
            x0(1) = 1.5;                  % time
            x0(2:9) = [0.1 0.2 0 0.4 1 0 0 0];  % qpos
            x0(end-6:end) = [0.1 0.2 0.3 1 0 0 0];  % mpos, mquat
            set_param([mdl '/x0'], 'Value', mat2str(x0, 17));
            out = sim(mdl, 'StopTime', '0.01');
            s = testCase.signal(out, 'state');
            testCase.verifyEqual(s.time.Data(1), 1.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(s.qpos.Data(:, :, 1), x0(2:9), 'AbsTol', 1e-12);

            keyXml = mj_state2key(x0, stateDims, 'resume');
            testCase.verifySubstring(keyXml, 'name="resume"');
            testCase.verifySubstring(keyXml, 'time="1.5"');
            testCase.verifySubstring(keyXml, 'mpos="0.10000000000000001 0.20000000000000001 0.29999999999999999"');
            testCase.verifyFalse(contains(keyXml, 'act='));
        end

        function pauseHoldsState(testCase)
            mdl = testCase.buildModel('None', 'None', true, false);
            set_param([mdl '/pauseSig'], 'Time', '0.05', 'Before', '0', 'After', '1');
            out = sim(mdl, 'StopTime', '0.1');
            t = testCase.signal(out, 'time');
            simT = t.Time(:); mjT = t.Data(:);
            paused = simT > 0.05 + 0.003;
            testCase.verifyEqual(numel(unique(round(mjT(paused), 9))), 1, 'MuJoCo time must stop while paused');
            testCase.verifyLessThan(max(mjT), 0.06);
        end

        function resetReturnsToKeyframe(testCase)
            mdl = testCase.buildModel('Keyframe bus', 'None', false, true);
            set_param([mdl '/resetSig'], 'Time', '0.05', 'Before', '0', 'After', '1');
            out = sim(mdl, 'StopTime', '0.1');
            t = testCase.signal(out, 'time');
            s = testCase.signal(out, 'state');
            idx = find(t.Time >= 0.05 - 1e-9, 1);
            testCase.verifyEqual(t.Data(idx), 0, 'AbsTol', 1e-12, 'Reset must restore keyframe time');
            testCase.verifyEqual(s.qpos.Data(:, :, idx), [0.3 0.6 0 0.3 1 0 0 0]', 'AbsTol', 1e-12);
            % Single rising edge: time advances again after reset
            testCase.verifyGreaterThan(t.Data(end), 0.04);
        end
    end

    methods (Test, TestTags = {'Rendering','SimControlState'})
        function cameraKeyframeBeforeFirstUpdate(testCase, cameraRendering)
            [mdl, blk] = testCase.buildModel('Both', 'None', true, true, true);
            set_param(blk, 'renderingType', cameraRendering);
            set_param([mdl '/pauseSig'], 'Before', '1', 'After', '1');
            set_param([mdl '/resetSig'], 'Time', '0.004', 'Before', '0', 'After', '1');
            testCase.verifyCameraRun(mdl);
            testCase.verifyCameraRun(mdl);
        end

        function cameraInitializationAndReset(testCase, cameraInitMode, cameraRendering)
            reference = testCase.buildModel('Both', 'None', false, false);
            out = sim(reference, 'StopTime', '0');
            x0 = testCase.cameraInitialState(out, cameraInitMode);
            [mdl, blk] = testCase.buildModel('Both', cameraInitMode, true, true, true);
            set_param(blk, 'renderingType', cameraRendering);
            set_param([mdl '/x0'], 'Value', mat2str(x0, 17));
            % Hold physics from the first output; reset while still paused.
            set_param([mdl '/pauseSig'], 'Before', '1', 'After', '1');
            set_param([mdl '/resetSig'], 'Time', '0.004', 'Before', '0', 'After', '1');
            testCase.verifyCameraRun(mdl);
            testCase.verifyCameraRun(mdl);
        end
    end

    methods (Test, TestTags = {'Core', 'SimControlState'})
        function physicsSubstepsAdvanceAtControlRate(testCase)
            [mdl, plant] = testCase.buildModel('Both', 'None', false, false);
            set_param(plant, 'physicsStepsPerSample', '5');
            set_param(mdl, 'FixedStep', '0.01');
            out = sim(mdl, 'StopTime', '0.05');
            time = testCase.signal(out, 'time');
            testCase.verifyEqual(str2double(get_param(plant, 'sampleTime')), 0.01, 'AbsTol', 1e-12);
            testCase.verifyEqual(time.Data(:), (0:0.01:0.05)', 'AbsTol', 1e-12);
        end

        function physicsSubstepsMatchFineStepStates(testCase)
            [mdl, plant] = testCase.buildModel('Full state vector', 'None', false, false);
            fine = testCase.matrix(testCase.signal(sim(mdl, 'StopTime', '0.1'), 'fullState'));
            set_param(plant, 'physicsStepsPerSample', '5');
            set_param(mdl, 'FixedStep', '0.01');
            coarse = testCase.matrix(testCase.signal(sim(mdl, 'StopTime', '0.1'), 'fullState'));
            testCase.verifyEqual(coarse, fine(1:5:end, :), 'AbsTol', 1e-12);
        end

        function physicsSubstepsHoldWhilePaused(testCase)
            [mdl, plant] = testCase.buildModel('Full state vector', 'None', true, true);
            set_param(plant, 'physicsStepsPerSample', '5');
            set_param([mdl '/pauseSig'], 'Time', '0', 'SampleTime', '0.01');
            set_param([mdl '/resetSig'], 'Time', '0.02', 'SampleTime', '0.01');
            set_param(mdl, 'FixedStep', '0.01');
            out = sim(mdl, 'StopTime', '0.05');
            state = testCase.matrix(testCase.signal(out, 'fullState'));
            testCase.verifyEqual(state, repmat(state(1, :), size(state, 1), 1), 'AbsTol', 1e-12);
        end

        function invalidPhysicsStepCountsAreRejected(testCase, invalidPhysicsSteps)
            [mdl, plant] = testCase.buildModel('None', 'None', false, false);
            message = testCase.physicsOptionError(mdl, plant, invalidPhysicsSteps);
            testCase.verifySubstring(message, 'physicsStepsPerSample');
        end
    end

    methods (Test, TestTags = {'Core', 'SimControlState', 'Rendering'})
        function pipelinedStartupAndResetWhilePaused(testCase)
            [mdl, plant] = testCase.buildModel('Both', 'None', true, true, true);
            set_param(plant, 'cameraMode', 'Pipelined');
            set_param([mdl '/pauseSig'], 'Time', '0');
            set_param([mdl '/resetSig'], 'Time', '0.004');
            testCase.verifyCameraRun(mdl);
        end

    end

    methods (Access = private)
        function x0 = cameraInitialState(testCase, out, mode)
            if strcmp(mode, 'Full state vector')
                x0 = testCase.matrix(testCase.signal(out, 'fullState')).';
            else
                s = testCase.signal(out, 'state');
                x0 = [s.time.Data(1); s.qpos.Data(:); s.qvel.Data(:); ...
                    s.ctrl.Data(:); s.mpos.Data(:); s.mquat.Data(:)];
            end
            x0(1) = 9;
        end

        function verifyCameraRun(testCase, mdl)
            started = tic;
            out = sim(mdl, 'StopTime', '0.008');
            testCase.verifyLessThan(toc(started), 30, 'Camera startup/reset must not block');
            t = testCase.signal(out, 'time');
            testCase.verifyEqual(t.Data(:), 9 * ones(numel(t.Data), 1), 'AbsTol', 1e-12);
            names = {'rgb', 'depth', 'segment'};
            channels = [3 1 3];
            for k = 1:numel(names)
                data = testCase.matrix(testCase.signal(out, names{k}));
                cameraWidth = 64 * 48 * channels(k);
                testCase.assertSize(data, [5, 2 * cameraWidth + 1]);
                testCase.verifyTrue(all(isfinite(data(:))));
                for camera = 1:2
                    firstFrame = data(1, (camera-1)*cameraWidth + (1:cameraWidth));
                    testCase.verifyTrue(any(firstFrame ~= 0), 'First camera frame must be populated');
                end
            end
        end

        function [mdl, blk] = buildModel(testCase, stateOut, initIn, pauseOn, resetOn, camerasOn)
            if nargin < 6
                camerasOn = false;
            end
            xmlPath = testCase.XmlPath;
            if camerasOn
                xmlPath = testCase.CameraXmlPath;
            end
            mdl = matlab.lang.makeValidName(['tSimCtrl_' char(java.util.UUID.randomUUID)]);
            mdl = mdl(1:min(end, 40));
            new_system(mdl);
            testCase.addTeardown(@() close_system(mdl, 0));
            load_system('mjLib');
            blk = [mdl '/plant'];
            add_block('mjLib/MuJoCo Plant', blk, 'Position', [200 100 400 300]);
            onoff = {'off', 'on'};
            set_param(blk, 'xmlFileRel', xmlPath, 'xmlFile', xmlPath, ...
                'renderingType', 'None', 'rgbOutOption', onoff{camerasOn+1}, 'depthOutOption', onoff{camerasOn+1}, ...
                'segmentationOutOption', onoff{camerasOn+1}, 'keyframeName', '''home''', 'controlInterfaceType', 'Vector', ...
                'camWidth', '64', 'camHeight', '48', 'cameraSampleTime', '0.002', ...
                'timeOutOption', 'on', 'stateOutOption', stateOut, 'initStateInOption', initIn, ...
                'pauseInOption', onoff{pauseOn+1}, 'resetInOption', onoff{resetOn+1});
            set_param(mdl, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
                'SaveOutput', 'on', 'SaveFormat', 'Dataset', 'ReturnWorkspaceOutputs', 'on');

            % Drive the hinge so the state evolves
            add_block('simulink/Sources/Constant', [mdl '/u'], 'Value', '0.5', 'Position', [50 100 80 120]);
            add_line(mdl, 'u/1', 'plant/1');
            inIdx = 2;
            if ~strcmp(initIn, 'None')
                [~, ~, ~, ~, ~, ~, stateDims] = mj_initbus(testCase.XmlPath);
                n = stateDims(6 + strcmp(initIn, 'Full state vector'));
                add_block('simulink/Sources/Constant', [mdl '/x0'], 'Value', sprintf('zeros(%d,1)', n), 'Position', [50 150 80 170]);
                add_line(mdl, 'x0/1', sprintf('plant/%d', inIdx)); inIdx = inIdx + 1;
            end
            if pauseOn
                add_block('simulink/Sources/Step', [mdl '/pauseSig'], 'Time', '1e9', 'SampleTime', '0.002', 'Position', [50 200 80 220]);
                add_line(mdl, 'pauseSig/1', sprintf('plant/%d', inIdx)); inIdx = inIdx + 1;
            end
            if resetOn
                add_block('simulink/Sources/Step', [mdl '/resetSig'], 'Time', '1e9', 'SampleTime', '0.002', 'Position', [50 250 80 270]);
                add_line(mdl, 'resetSig/1', sprintf('plant/%d', inIdx));
            end

            % Name model outports after the plant outports for lookup
            set_param(mdl, 'SimulationCommand', 'update');
            ph = get_param(blk, 'PortHandles');
            outNames = {'sensor', 'rgb', 'depth', 'segment', 'time', 'state', 'fullState'};
            present = cellfun(@(n) strcmp(get_param([blk '/' n], 'BlockType'), 'Outport'), outNames);
            outNames = outNames(present);
            for k = 1:numel(outNames)
                % order by the plant outport number
                portNum = str2double(get_param([blk '/' outNames{k}], 'Port'));
                ob = [mdl '/' outNames{k}];
                add_block('simulink/Sinks/Out1', ob, 'Position', [500 60+60*k 530 80+60*k]);
                add_line(mdl, ph.Outport(portNum), get_param(ob, 'PortHandles').Inport);
            end
        end
    end

    methods (Static, Access = private)
        function message = physicsOptionError(model, plant, value)
            message = '';
            try
                set_param(plant, 'physicsStepsPerSample', value);
                set_param(model, 'SimulationCommand', 'update');
            catch exception
                message = getReport(exception, 'extended', 'hyperlinks', 'off');
            end
        end

        function v = signal(out, name)
            ds = out.yout;
            for k = 1:ds.numElements
                el = ds.getElement(k);
                bp = el.BlockPath.getBlock(1);
                if endsWith(bp, ['/' name])
                    v = el.Values;
                    return;
                end
            end
            error('t_SimControlState:signal', 'Output %s not logged', name);
        end

        function m = matrix(ts)
            d = ts.Data;
            if ndims(d) == 3
                d = permute(d, [3 1 2]);
                d = reshape(d, size(d, 1), []);
            end
            m = d;
        end
    end
end

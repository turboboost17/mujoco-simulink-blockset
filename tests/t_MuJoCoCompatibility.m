classdef t_MuJoCoCompatibility < matlab.unittest.TestCase
    properties (TestParameter)
        Body = struct( ...
            'fixed', struct('attributes', '', 'joint', ''), ...
            'mocap', struct('attributes', 'mocap="true"', 'joint', ''), ...
            'dynamic', struct('attributes', 'gravcomp="1"', 'joint', '<freejoint/>'))
    end

    properties
        Folder
    end

    methods (TestClassSetup)
        function setupEnv(testCase)
            testCase.applyFixture(MujocoEnvFixture());
        end
    end

    methods (TestMethodSetup)
        function makeFolder(testCase)
            testCase.Folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
        end
    end

    methods (Test, TestTags = {'Core', 'Compatibility'})
        function accelerometerReportsGravityAtRest(testCase, Body)
            xml = fullfile(testCase.Folder, 'accelerometer.xml');
            writeText(xml, ['<mujoco><option timestep="0.002"/><worldbody>' ...
                driveBody() '<body name="measured" pos="0 0 1" ' Body.attributes '>' ...
                Body.joint '<geom type="sphere" size="0.1"/><site name="imu"/>' ...
                '</body></worldbody><actuator><motor name="drive" joint="drive"/></actuator>' ...
                '<sensor><accelerometer name="accel" site="imu"/></sensor></mujoco>']);

            out = testCase.runPlant(xml, 'accel');
            data = reshape(out.sensor, 3, []);
            testCase.verifyEqual(data, repmat([0; 0; 9.81], 1, size(data, 2)), ...
                'AbsTol', 1e-10);
        end

        function unicodePathsLoadAcrossHelpersAndPlant(testCase)
            unicode = char([109 111 100 232 108 101 95 26426]);
            folder = fullfile(testCase.Folder, unicode);
            mkdir(folder);
            meshName = [unicode '.obj'];
            includeName = [unicode '_asset.xml'];
            writeText(fullfile(folder, meshName), sprintf( ...
                'v 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\nf 1 3 2\nf 1 2 4\nf 1 4 3\nf 2 3 4\n'));
            writeText(fullfile(folder, includeName), ...
                ['<mujoco><asset><mesh name="part" file="' meshName ...
                '" scale="0.1 0.1 0.1"/></asset></mujoco>']);
            xml = fullfile(folder, [unicode '.xml']);
            writeText(xml, ['<mujoco><option timestep="0.002"/><include file="' ...
                includeName '"/><worldbody><body><joint name="drive"/>' ...
                '<geom type="mesh" mesh="part"/></body></worldbody>' ...
                '<actuator><motor name="drive" joint="drive"/></actuator>' ...
                '<sensor><jointpos name="position" joint="drive"/></sensor></mujoco>']);

            [~, ~, ~, ~, ~, widths] = mj_initbus(xml);
            dt = mj_sampletime(xml);
            [near, far] = mj_depth_near_far(xml);
            [names, ~, ngeom] = mj_labelmap_mex(xml);
            out = testCase.runPlant(xml, 'position');
            testCase.verifyEqual(dt, 0.002, 'AbsTol', 1e-12);
            testCase.verifyEqual(double(widths(1:2)), [1; 1]);
            testCase.verifyGreaterThan(far, near);
            testCase.verifyNumElements(names, ngeom);
            testCase.verifyTrue(all(isfinite(out.sensor(:))));
        end

        function xmlCompilerDiagnosticIsPreserved(testCase)
            xml = fullfile(testCase.Folder, 'invalid.xml');
            writeText(xml, '<mujoco><option not_a_mujoco_option="1"/></mujoco>');
            message = loadError(xml);
            testCase.verifySubstring(message, 'not_a_mujoco_option');
        end
    end

    methods (Access = private)
        function out = runPlant(testCase, xml, sensor)
            [~, leaf] = fileparts(tempname);
            model = ['compat_' leaf];
            new_system(model);
            testCase.addTeardown(@() close_system(model, 0));
            load_system('mjLib');
            plant = [model '/plant'];
            add_block('mjLib/MuJoCo Plant', plant);
            set_param(plant, 'xmlFileRel', xml, 'xmlFile', xml, ...
                'renderingType', 'None', 'rgbOutOption', 'off', ...
                'depthOutOption', 'off', 'segmentationOutOption', 'off', ...
                'controlInterfaceType', 'Vector');
            add_block('simulink/Sources/Constant', [model '/u'], 'Value', '0');
            add_block('simulink/Signal Routing/Bus Selector', [model '/select'], ...
                'OutputSignals', sensor);
            add_block('simulink/Sinks/To Workspace', [model '/sensorLog'], ...
                'VariableName', 'sensor', 'SaveFormat', 'Array');
            add_line(model, 'u/1', 'plant/1');
            add_line(model, 'plant/1', 'select/1');
            add_line(model, 'select/1', 'sensorLog/1');
            set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
                'StopTime', '0.006', 'ReturnWorkspaceOutputs', 'on');
            out = sim(model);
        end
    end
end

function text = driveBody()
text = ['<body pos="1 0 0"><joint name="drive"/>' ...
    '<geom type="sphere" size="0.1"/></body>'];
end

function writeText(file, text)
fid = fopen(file, 'w', 'n', 'UTF-8');
assert(fid >= 0, 'compatibility:write', 'Cannot open test fixture.');
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s', text);
end

function message = loadError(xml)
message = '';
try
    mj_sampletime(xml);
catch exception
    message = exception.message;
end
end

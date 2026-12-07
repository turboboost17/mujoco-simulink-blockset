classdef t_ImageLayout < matlab.unittest.TestCase
    properties (TestParameter)
        Projection = {'perspective', 'orthographic'}
        InvalidSamples = {'-2', '1.5', 'NaN'}
    end

    methods (TestClassSetup)
        function setupEnv(testCase)
            testCase.applyFixture(MujocoEnvFixture());
        end
    end

    methods (Test, TestTags = {'Rendering', 'ImageLayout'})
        function packedImagesAreNativeAndUpright(testCase, Projection)
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            xml = fullfile(folder, 'layout.xml');
            writeScene(xml, Projection);
            [model, plant] = testCase.makeModel(xml);
            [~, ~, bus] = mj_initbus(xml, [72 96], [48 64]);
            [cameras, ~] = mj_buselements(bus);
            addImageLogs(model, plant, cameras);
            out = sim(model, 'StopTime', '0.01');

            rgb1 = out.rgb1;
            rgb2 = out.rgb2;
            depth1 = out.depth1;
            depth2 = out.depth2;
            seg1 = out.seg1;
            seg2 = out.seg2;
            testCase.verifySize(rgb1, [48 72 3]);
            testCase.verifySize(rgb2, [64 96 3]);
            testCase.verifyClass(rgb1, 'uint8');
            testCase.verifyClass(depth1, 'single');
            testCase.verifyEqual(lastVector(out.raw1, 3*(72*48+96*64)+1), ...
                [rgb1(:); rgb2(:); uint8(0)]);
            testCase.verifyEqual(lastVector(out.raw2, 72*48+96*64+1), ...
                [depth1(:); depth2(:); single(0)], 'AbsTol', single(1e-6));
            testCase.verifyEqual(lastVector(out.raw3, 3*(72*48+96*64)+1), ...
                [seg1(:); seg2(:); uint8(0)]);
            testCase.verifyEqual(double(median(depth1(:))), 3, 'AbsTol', 1e-3);

            red = double(rgb1(:, :, 1));
            green = double(rgb1(:, :, 2));
            blue = double(rgb1(:, :, 3));
            [rows, cols] = find(red > green + 30 & red > blue + 30);
            testCase.assertNotEmpty(rows, 'Red orientation marker was not visible.');
            testCase.verifyLessThan(mean(rows), size(rgb1, 1)/2);
            testCase.verifyLessThan(mean(cols), size(rgb1, 2)/2);
            [depthRows, depthCols] = find(depth1 < 2.9);
            testCase.assertNotEmpty(depthRows, 'Near-field depth marker was not visible.');
            testCase.verifyLessThan(mean(depthRows), size(depth1, 1)/2, ...
                'Depth image is vertically inverted relative to RGB.');
            testCase.verifyLessThan(mean(depthCols), size(depth1, 2)/2, ...
                'Depth image is horizontally inverted relative to RGB.');
            [~, otherCols] = find(double(rgb2(:, :, 1)) > double(rgb2(:, :, 2)) + 30 & ...
                double(rgb2(:, :, 1)) > double(rgb2(:, :, 3)) + 30);
            testCase.assertNotEmpty(otherCols);
            testCase.verifyLessThan(mean(otherCols)/size(rgb2, 2), ...
                mean(cols)/size(rgb1, 2) - 0.02, ...
                'The second camera must use its own pose, not the shared scene camera.');
        end

        function parsersContainOnlySliceAndReshape(testCase)
            load_system('mjLib');
            rgb = find_system('mjLib/MuJoCo RGB Parser', 'SearchDepth', 1, ...
                'LookUnderMasks', 'all', 'Type', 'block');
            depth = find_system('mjLib/MuJoCo Depth Parser', 'SearchDepth', 1, ...
                'LookUnderMasks', 'all', 'Type', 'block');
            testCase.verifyEqual(numel(rgb), 5);
            testCase.verifyEqual(numel(depth), 5);
        end

        function disablingMsaaPreservesSegmentationIds(testCase)
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            xml = fullfile(folder, 'no_msaa.xml');
            writeScene(xml, 'perspective', 4);
            [model, plant] = testCase.makeModel(xml);
            set_param(plant, 'offscreenSamples', '0');
            [~, ~, bus] = mj_initbus(xml, [72 96], [48 64]);
            [cameras, ~] = mj_buselements(bus);
            addImageLogs(model, plant, cameras);
            out = sim(model, 'StopTime', '0.01');
            labels = unique(reshape(out.seg1, [], 3), 'rows');
            testCase.verifyEqual(size(labels, 1), 2, ...
                'With MSAA off only the floor and red-box IDs should be present.');
            testCase.verifyEqual(double(median(out.depth1(:))), 3, 'AbsTol', 1e-3);
        end

        function invalidMsaaValuesAreRejected(testCase, InvalidSamples)
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            xml = fullfile(folder, 'invalid_msaa.xml');
            writeScene(xml, 'perspective');
            [model, plant] = testCase.makeModel(xml);
            message = optionError(model, plant, InvalidSamples);
            testCase.verifySubstring(message, 'offscreenSamples');
        end

        function automaticAndDirectReadbackMatch(testCase, Projection)
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            xml = fullfile(folder, 'readback.xml');
            writeScene(xml, Projection);
            [model, plant] = testCase.makeModel(xml);
            set_param(plant, 'camWidth', '[73 95]', 'camHeight', '[49 63]');
            [~, ~, bus] = mj_initbus(xml, [73 95], [49 63]);
            [cameras, ~] = mj_buselements(bus);
            addImageLogs(model, plant, cameras);
            set_param(plant, 'readbackMode', 'Auto');
            automatic = sim(model, 'StopTime', '0.01');
            set_param(plant, 'readbackMode', 'Direct');
            direct = sim(model, 'StopTime', '0.01');
            testCase.verifySize(automatic.rgb1, [49 73 3]);
            testCase.verifySize(automatic.rgb2, [63 95 3]);
            testCase.verifyEqual(automatic.rgb1, direct.rgb1);
            testCase.verifyEqual(automatic.rgb2, direct.rgb2);
            testCase.verifyEqual(automatic.seg1, direct.seg1);
            testCase.verifyEqual(automatic.seg2, direct.seg2);
            testCase.verifyEqual(automatic.depth1, direct.depth1, 'AbsTol', single(1e-6));
            testCase.verifyEqual(automatic.depth2, direct.depth2, 'AbsTol', single(1e-6));
        end

        function pipelinedFramesHaveOneCameraPeriodLatency(testCase, Projection)
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture).Folder;
            xml = fullfile(folder, 'moving_marker.xml');
            writeMotionScene(xml, Projection);
            [model, plant] = testCase.makeModel(xml);
            set_param(plant, 'cameraSampleTime', '0.02');
            [~, ~, bus] = mj_initbus(xml, [72 96], [48 64]);
            [cameras, ~] = mj_buselements(bus);
            addImageLogs(model, plant, cameras);
            logs = find_system(model, 'BlockType', 'ToWorkspace');
            setCameraLogs(logs);
            reference = sim(model, 'StopTime', '0.1');
            set_param(plant, 'cameraMode', 'Pipelined');
            pipelined = sim(model, 'StopTime', '0.1');
            testCase.verifySize(pipelined.rgb1, [48 72 3 6]);
            testCase.verifyNotEqual(reference.rgb1(:, :, :, 1), reference.rgb1(:, :, :, end), ...
                'The marker must move so latency is observable.');
            testCase.verifyEqual(pipelined.rgb1(:, :, :, 1), reference.rgb1(:, :, :, 1));
            testCase.verifyEqual(pipelined.rgb1(:, :, :, 2:end), reference.rgb1(:, :, :, 1:end-1));
            testCase.verifyEqual(pipelined.rgb2(:, :, :, 2:end), reference.rgb2(:, :, :, 1:end-1));
            testCase.verifyEqual(pipelined.seg1(:, :, :, 2:end), reference.seg1(:, :, :, 1:end-1));
            testCase.verifyEqual(pipelined.depth1(:, :, 2:end), reference.depth1(:, :, 1:end-1), ...
                'AbsTol', single(1e-6));
        end
    end

    methods (Access = private)
        function [model, plant] = makeModel(testCase, xml)
            [~, leaf] = fileparts(tempname);
            model = ['layout_' leaf];
            new_system(model);
            testCase.addTeardown(@() close_system(model, 0));
            load_system('mjLib');
            plant = [model '/plant'];
            add_block('mjLib/MuJoCo Plant', plant);
            set_param(plant, 'xmlFileRel', xml, 'xmlFile', xml, ...
                'renderingType', 'None', 'rgbOutOption', 'on', ...
                'depthOutOption', 'on', 'segmentationOutOption', 'on', ...
                'camWidth', '[72 96]', 'camHeight', '[48 64]', ...
                'cameraSampleTime', '0.01', 'keyframeName', '''view''', ...
                'controlInterfaceType', 'Vector');
            add_block('simulink/Sources/Constant', [model '/u'], 'Value', '0');
            add_line(model, 'u/1', 'plant/1');
            set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
                'ReturnWorkspaceOutputs', 'on');
        end
    end
end

function writeScene(file, projection, samples)
if nargin < 3
    samples = 0;
end
ortho = '';
if strcmp(projection, 'orthographic')
    ortho = ' projection="orthographic" fovy="3"';
end
text = ['<mujoco><option timestep="0.01"/><visual><headlight active="1"/>' ...
    sprintf('<quality offsamples="%d"/>', samples) '</visual><worldbody>' ...
    '<geom name="floor" type="plane" size="5 5 0.1" rgba="0.7 0.7 0.7 1"/>' ...
    '<geom name="red" type="box" pos="-0.5 0.5 0.15" size="0.2 0.2 0.15" rgba="1 0 0 1"/>' ...
    '<camera name="front" pos="0 0 3"' ortho '/>' ...
    '<camera name="other" pos="0.3 0 3"' ortho '/>' ...
    '<body pos="3 0 0.2"><joint name="drive"/><geom type="sphere" size="0.1"/></body>' ...
    '</worldbody><actuator><motor name="drive" joint="drive"/></actuator>' ...
    '<sensor><jointpos name="position" joint="drive"/></sensor>' ...
    '<keyframe><key name="view" time="1"/></keyframe></mujoco>'];
fid = fopen(file, 'w');
assert(fid >= 0, 't_ImageLayout:write', 'Cannot create layout fixture.');
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s', text);
end

function addImageLogs(model, plant, cameras)
ports = get_param(plant, 'PortHandles');
for output = 1:3
    raw = sprintf('%s/raw%d', model, output);
    addLog(raw, ['raw' num2str(output)]);
    add_line(model, ports.Outport(output+1), get_param(raw, 'PortHandles').Inport);
    kind = 'rgb';
    prefix = 'rgb';
    library = 'mjLib/MuJoCo RGB Parser';
    if output == 2
        kind = 'depth';
        prefix = 'depth';
        library = 'mjLib/MuJoCo Depth Parser';
    elseif output == 3
        prefix = 'seg';
    end
    for camera = 1:2
        parser = sprintf('%s/parser%d_%d', model, output, camera);
        add_block(library, parser);
        add_line(model, ports.Outport(output+1), get_param(parser, 'PortHandles').Inport);
        mj_parser_maskinit(parser, kind);
        set_param(parser, 'selectedCamera', cameras{camera});
        log = [parser '_log'];
        addLog(log, [prefix num2str(camera)]);
        add_line(model, get_param(parser, 'PortHandles').Outport, ...
            get_param(log, 'PortHandles').Inport);
    end
end
end

function addLog(block, variable)
add_block('simulink/Sinks/To Workspace', block, ...
    'VariableName', variable, 'SaveFormat', 'Array', 'MaxDataPoints', '1');
end

function vector = lastVector(data, width)
vector = reshape(data, width, []);
vector = vector(:, end);
end

function message = optionError(model, plant, value)
message = '';
try
    set_param(plant, 'offscreenSamples', value);
    set_param(model, 'SimulationCommand', 'update');
catch exception
    message = getReport(exception, 'extended', 'hyperlinks', 'off');
end
end

function setCameraLogs(logs)
for k = 1:numel(logs)
    set_param(logs{k}, 'MaxDataPoints', 'inf', 'SampleTime', '0.02');
end
end

function writeMotionScene(file, projection)
writeScene(file, projection);
text = fileread(file);
text = strrep(text, ...
    '<geom name="red" type="box" pos="-0.5 0.5 0.15" size="0.2 0.2 0.15" rgba="1 0 0 1"/>', ...
    ['<body pos="-0.5 0.5 0.15"><joint name="marker" type="slide" axis="1 0 0"/>' ...
    '<geom name="red" type="box" size="0.2 0.2 0.15" rgba="1 0 0 1"/></body>']);
text = strrep(text, '<key name="view" time="1"/>', '<key name="view" time="1" qvel="3 0"/>');
fid = fopen(file, 'w');
assert(fid >= 0, 't_ImageLayout:write', 'Cannot write moving-marker fixture.');
cleanup = onCleanup(@() fclose(fid));
fprintf(fid, '%s', text);
end

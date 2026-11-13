function results = bench_render(opts)
%BENCH_RENDER Measure camera and parser execution cost without image logging.
%   results = BENCH_RENDER() returns initialization time, execution time and
%   milliseconds per physics sample for each case. Run before and after a
%   renderer change in fresh MATLAB processes on the same GPU/driver.
%   BENCH_RENDER(Cases={'all3_320'}, Repeats=3, StopTime=10) selects cases.
%   Timing includes the render worker; initialization is reported separately.
%   PhysicsTimestep overrides the dummy model in a temporary XML copy for
%   measuring camera/physics rate separation (zero keeps the model default).
arguments
    opts.Cases cell = {}
    opts.Repeats (1,1) double {mustBeInteger, mustBePositive} = 3
    opts.StopTime (1,1) double {mustBePositive} = 10
    opts.PhysicsTimestep (1,1) double {mustBeNonnegative} = 0
    opts.ReadbackMode (1,1) string {mustBeMember(opts.ReadbackMode, ["Auto","Direct"])} = "Direct"
    opts.CameraMode (1,1) string {mustBeMember(opts.CameraMode, ["Synchronous","Pipelined"])} = "Synchronous"
end

root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
addpath(fullfile(root, 'blocks'), fullfile(root, 'examples'));
load_system('mjLib');
xml = which('dummy.xml');
if opts.PhysicsTimestep > 0
    text = regexprep(fileread(xml), 'timestep="[^"]+"', ...
        ['timestep="' num2str(opts.PhysicsTimestep, 17) '"'], 'once');
    xml = [tempname '.xml'];
    fid = fopen(xml, 'w');
    assert(fid >= 0, 'bench_render:xml', 'Cannot write benchmark fixture.');
    closeFile = onCleanup(@() fclose(fid));
    fwrite(fid, text);
    delete(closeFile);
    deleteXml = onCleanup(@() delete(xml));
end
cases = {
    'no_cameras',    0, 0, 0, '320',        '240',       '0.1', 0, 'None'
    'rgb_640',       1, 0, 0, '640',        '480',       '0.1', 0, 'None'
    'depth_640',     0, 1, 0, '640',        '480',       '0.1', 0, 'None'
    'seg_640',       0, 0, 1, '640',        '480',       '0.1', 0, 'None'
    'rgbd_640',      1, 1, 0, '640',        '480',       '0.1', 0, 'None'
    'all3_640',      1, 1, 1, '640',        '480',       '0.1', 0, 'None'
    'all3_320',      1, 1, 1, '320',        '240',       '0.1', 0, 'None'
    'all3_mixed',    1, 1, 1, '[1280 640]', '[720 480]', '0.1', 0, 'None'
    'all3_slow',     1, 1, 1, '[1280 640]', '[720 480]', '1',   0, 'None'
    'parsed_320',    1, 1, 1, '320',        '240',       '0.1', 1, 'None'
    'parsed_mixed',  1, 1, 1, '[1280 640]', '[720 480]', '0.1', 1, 'None'
    'parsed_slow',   1, 1, 1, '[1280 640]', '[720 480]', '1',   1, 'None'
    'local_320',     1, 1, 1, '320',        '240',       '0.1', 0, 'Local'
    };
if ~isempty(opts.Cases)
    assert(all(ismember(opts.Cases, cases(:, 1))), 'bench_render:case', ...
        'Unknown benchmark case.');
    cases = cases(ismember(cases(:, 1), opts.Cases), :);
end

init = zeros(size(cases, 1), opts.Repeats);
execution = init;
samples = floor(opts.StopTime / mj_sampletime(xml)) + 1;
for k = 1:size(cases, 1)
    [model, cleanup] = makeModel(cases(k, :), xml, opts.ReadbackMode, opts.CameraMode);
    for repetition = 1:opts.Repeats
        out = sim(model, 'StopTime', num2str(opts.StopTime, 17));
        timing = out.SimulationMetadata.TimingInfo;
        init(k, repetition) = timing.InitializationElapsedWallTime;
        execution(k, repetition) = timing.ExecutionElapsedWallTime;
    end
    fprintf('[bench_render] %-16s %.3f ms/sample\n', cases{k, 1}, ...
        1000 * median(execution(k, :)) / samples);
    delete(cleanup);
end
results = table(string(cases(:, 1)), median(init, 2), median(execution, 2), ...
    1000 * median(execution, 2) / samples, ...
    'VariableNames', {'Case', 'InitializationSeconds', 'ExecutionSeconds', 'MsPerSample'});
if opts.PhysicsTimestep > 0
    delete(deleteXml);
end
end

function [model, cleanup] = makeModel(c, xml, readbackMode, cameraMode)
[~, leaf] = fileparts(tempname);
model = ['perf_' leaf];
new_system(model);
cleanup = onCleanup(@() close_system(model, 0));
plant = [model '/plant'];
add_block('mjLib/MuJoCo Plant', plant);
onoff = {'off', 'on'};
set_param(plant, 'xmlFileRel', xml, 'xmlFile', xml, 'renderingType', c{9}, ...
    'rgbOutOption', onoff{c{2}+1}, 'depthOutOption', onoff{c{3}+1}, ...
    'segmentationOutOption', onoff{c{4}+1}, 'camWidth', c{5}, 'camHeight', c{6}, ...
    'cameraSampleTime', c{7}, 'controlInterfaceType', 'Vector');
set_param(plant, 'readbackMode', char(readbackMode), 'cameraMode', char(cameraMode));
set_param(model, 'SolverType', 'Fixed-step', 'Solver', 'FixedStepDiscrete', ...
    'SaveOutput', 'off', 'SaveTime', 'off', 'SignalLogging', 'off', ...
    'ReturnWorkspaceOutputs', 'on', 'EnablePacing', 'off');
add_block('simulink/Sources/Constant', [model '/u'], 'Value', '0');
add_line(model, 'u/1', 'plant/1');
ports = get_param(plant, 'PortHandles');
for p = 1:numel(ports.Outport)
    sink = sprintf('%s/sink%d', model, p);
    add_block('simulink/Sinks/Terminator', sink);
    add_line(model, ports.Outport(p), get_param(sink, 'PortHandles').Inport);
end
if c{8}
    [~, ~, rgbBus, ~] = mj_initbus(xml, str2num(c{5}), str2num(c{6})); %#ok<ST2NM>
    [cameras, ~] = mj_buselements(rgbBus);
    for output = 1:3
        port = output + 1;
        for camera = 1:numel(cameras)
            parser = sprintf('%s/parser%d_%d', model, output, camera);
            kind = 'rgb';
            library = 'mjLib/MuJoCo RGB Parser';
            if output == 2
                kind = 'depth';
                library = 'mjLib/MuJoCo Depth Parser';
            end
            add_block(library, parser);
            add_line(model, ports.Outport(port), get_param(parser, 'PortHandles').Inport);
            mj_parser_maskinit(parser, kind);
            set_param(parser, 'selectedCamera', cameras{camera});
            sink = [parser '_sink'];
            add_block('simulink/Sinks/Terminator', sink);
            add_line(model, get_param(parser, 'PortHandles').Outport, ...
                get_param(sink, 'PortHandles').Inport);
        end
    end
end
end

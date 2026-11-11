function files = render_readme_media(opts)
%RENDER_README_MEDIA Render the README images and video into images/.
%   files = RENDER_README_MEDIA() simulates examples/mj_gen3_robotiq.slx
%   with higher camera resolutions and writes
%     images/gen3_pick.gif              overview camera, 480x270, 10 fps
%     images/gen3_pick.mp4              overview camera, 1280x720, 20 fps
%     images/camera_modes.png           wrist camera RGB | depth | segmentation
%     images/gettingStarted_diagram.png mj_gettingStarted block diagram
%     images/gen3_diagram.png           mj_gen3_robotiq block diagram
%   and returns a table of the files and their sizes.
%
%   All model changes are made in memory and the models are closed without
%   saving. Run it in a desktop MATLAB session (offscreen rendering needs
%   OpenGL); it uses only MATLAB and Simulink.
%
%   files = RENDER_README_MEDIA(Name=Value) options:
%     OutputFolder  folder to write to (default <repo>/images)
%     MontageTime   wrist camera frame time for camera_modes.png (default
%                   2.5 s, the pre-grasp pose above the cube)
%
%   The files are checked against size budgets and scanned for the current
%   user name and profile path before the function returns.

arguments
    opts.OutputFolder (1,:) char = fullfile(repoRoot(), 'images')
    opts.MontageTime (1,1) double {mustBeNonnegative} = 2.5
end

outDir = opts.OutputFolder;
if ~isfolder(outDir)
    mkdir(outDir);
end
ensurePath();

cameraDt = 0.05;
wristSize = [360 640];
overviewSize = [720 1280];
frames = simulateGen3(cameraDt, wristSize, overviewSize);

% The first camera sample is rendered before the scene is drawn.
overview = frames.rgbOverview(:, :, :, 2:end);
writeMp4(fullfile(outDir, 'gen3_pick.mp4'), overview, 1 / cameraDt);
writeGif(fullfile(outDir, 'gen3_pick.gif'), overview(:, :, :, 1:2:end), [270 480], 2 * cameraDt);

k = min(round(opts.MontageTime / cameraDt) + 2, size(frames.rgbWrist, 4));
writeCameraModes(fullfile(outDir, 'camera_modes.png'), frames.rgbWrist(:, :, :, k), ...
    frames.depthWrist(:, :, k), frames.segWrist(:, :, :, k));

printDiagram('mj_gettingStarted', fullfile(outDir, 'gettingStarted_diagram.png'));
printDiagram('mj_gen3_robotiq', fullfile(outDir, 'gen3_diagram.png'));

names = {'gen3_pick.gif'; 'gen3_pick.mp4'; 'camera_modes.png'; ...
    'gettingStarted_diagram.png'; 'gen3_diagram.png'};
files = checkOutputs(outDir, names);
end

function frames = simulateGen3(cameraDt, wristSize, overviewSize)
model = 'mj_gen3_robotiq';
closeUnmodified(model);
load_system(model);
cleanup = onCleanup(@() close_system(model, 0));

plant = [model '/MuJoCo Plant'];
set_param(plant, ...
    'camWidth', mat2str([wristSize(2) overviewSize(2)]), ...
    'camHeight', mat2str([wristSize(1) overviewSize(1)]), ...
    'cameraSampleTime', num2str(cameraDt), ...
    'segmentationOutOption', 'on', ...
    'renderingType', 'None');

% Segmentation is off in the shipped example; log the wrist camera's.
seg = [model '/Wrist seg'];
add_block('mjLib/MuJoCo RGB Parser', seg, 'Position', [560 420 680 460]);
add_block('simulink/Sinks/To Workspace', [model '/segWristLog'], ...
    'Position', [740 425 830 455], 'VariableName', 'segWrist', 'SaveFormat', 'Array');
add_line(model, 'MuJoCo Plant/4', 'Wrist seg/1');
add_line(model, 'Wrist seg/1', 'segWristLog/1');
mj_parser_maskinit(seg, 'rgb');
set_param(seg, 'selectedCamera', get_param([model '/Wrist RGB'], 'selectedCamera'));

% Keep every camera frame, sampled at the camera rate.
logs = {'rgbWristLog', 'rgbOverviewLog', 'depthWristLog', 'segWristLog'};
for i = 1:numel(logs)
    set_param([model '/' logs{i}], 'MaxDataPoints', 'inf', 'Decimation', '1', ...
        'SampleTime', num2str(cameraDt));
end
viewers = find_system(model, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
    'BlockType', 'VideoViewer');
for i = 1:numel(viewers)
    set_param(viewers{i}, 'Commented', 'on');
end
set_param(model, 'EnablePacing', 'off', 'FastRestart', 'off');

out = sim(model, 'ReturnWorkspaceOutputs', 'on');
frames = struct('rgbOverview', out.rgbOverview, 'rgbWrist', out.rgbWrist, ...
    'depthWrist', out.depthWrist, 'segWrist', out.segWrist);
end

function writeMp4(file, video, fps)
deleteIfExists(file);
writer = VideoWriter(file, 'MPEG-4');
writer.FrameRate = fps;
writer.Quality = 75;
open(writer);
closer = onCleanup(@() close(writer));
for i = 1:size(video, 4)
    writeVideo(writer, video(:, :, :, i));
end
end

function writeGif(file, video, outSize, delay)
deleteIfExists(file);
n = size(video, 4);
small = zeros([outSize 3 n], 'uint8');
for i = 1:n
    small(:, :, :, i) = areaResize(video(:, :, :, i), outSize);
end
% One palette for the whole loop avoids colour flicker between frames.
sample = reshape(permute(small(:, :, :, 1:4:end), [1 4 2 3]), [], outSize(2), 3);
[~, map] = rgb2ind(sample, 255, 'nodither');
for i = 1:n
    idx = rgb2ind(small(:, :, :, i), map, 'nodither');
    frameDelay = delay;
    if i == n
        frameDelay = 1;
    end
    if i == 1
        imwrite(idx, map, file, 'gif', 'LoopCount', Inf, 'DelayTime', frameDelay);
    else
        imwrite(idx, map, file, 'gif', 'WriteMode', 'append', 'DelayTime', frameDelay);
    end
end
end

function writeCameraModes(file, rgb, depth, seg)
d = double(depth);
sorted = sort(d(:));
far = sorted(max(1, round(0.98 * numel(sorted))));
levels = round(rescale(min(d, far), 1, 256));
depthRgb = uint8(255 * ind2rgb(levels, turbo(256)));

px = reshape(seg, [], 3);
[labels, ~, id] = unique(px, 'rows');
hue = mod((0:size(labels, 1) - 1)' * 0.618034, 1);
palette = hsv2rgb([hue, 0.65 * ones(size(hue)), 0.95 * ones(size(hue))]);
palette(all(labels == 0, 2), :) = 0.15;
segRgb = uint8(255 * reshape(palette(id, :), size(seg)));

gap = 255 * ones(size(rgb, 1), 8, 3, 'uint8');
imwrite([rgb, gap, depthRgb, gap, segRgb], file);
end

function printDiagram(model, file)
closeUnmodified(model);
open_system(model);
cleanup = onCleanup(@() close_system(model, 0));
deleteIfExists(file);
print(['-s' model], '-dpng', '-r110', file);
end

function files = checkOutputs(outDir, names)
budget = containers.Map({'gen3_pick.gif', 'gen3_pick.mp4'}, {4e6, 8e6});
bytes = zeros(numel(names), 1);
for i = 1:numel(names)
    file = fullfile(outDir, names{i});
    info = dir(file);
    assert(~isempty(info), 'render_readme_media:missing', '%s was not written.', names{i});
    bytes(i) = info.bytes;
    if isKey(budget, names{i}) && bytes(i) > budget(names{i})
        warning('render_readme_media:size', '%s is %.1f MB (budget %.0f MB).', ...
            names{i}, bytes(i) / 1e6, budget(names{i}) / 1e6);
    end
    assertNoUserInfo(file);
end
if sum(bytes) > 15e6
    warning('render_readme_media:size', 'Media total is %.1f MB (budget 15 MB).', sum(bytes) / 1e6);
end
files = table(string(names), bytes / 1e6, 'VariableNames', {'File', 'MB'});
end

function assertNoUserInfo(file)
% Media is committed to the repository, so it must not carry the local user
% name or profile path in metadata or embedded text.
fid = fopen(file, 'r');
raw = lower(char(fread(fid, Inf, 'uint8=>uint8')'));
fclose(fid);
needles = lower({getenv('USERNAME'), getenv('USER'), getenv('USERPROFILE'), getenv('HOME')});
needles = needles(strlength(needles) >= 3);
for i = 1:numel(needles)
    assert(~contains(raw, needles{i}), 'render_readme_media:userInfo', ...
        '%s contains local user information; not writing it to the repository.', file);
end
end

function out = areaResize(img, outSize)
% Area-averaging resize that does not need the Image Processing Toolbox.
rows = areaWeights(size(img, 1), outSize(1));
cols = areaWeights(size(img, 2), outSize(2));
out = zeros([outSize size(img, 3)]);
for c = 1:size(img, 3)
    out(:, :, c) = rows * double(img(:, :, c)) * cols';
end
out = uint8(out);
end

function w = areaWeights(n, m)
edges = (0:m) * n / m;
w = zeros(m, n);
for i = 1:m
    for j = floor(edges(i)) + 1:ceil(edges(i + 1))
        w(i, j) = min(edges(i + 1), j) - max(edges(i), j - 1);
    end
end
w = w ./ sum(w, 2);
end

function closeUnmodified(model)
if bdIsLoaded(model)
    assert(strcmp(get_param(model, 'Dirty'), 'off'), 'render_readme_media:dirty', ...
        'Save or close %s before rendering media.', model);
    close_system(model, 0);
end
end

function deleteIfExists(file)
if isfile(file)
    delete(file);
end
end

function ensurePath()
root = repoRoot();
if isempty(which('mjLib'))
    addpath(fullfile(root, 'blocks'));
end
if isempty(which('mj_gen3_robotiq.slx'))
    addpath(fullfile(root, 'examples'));
end
end

function root = repoRoot()
root = fileparts(fileparts(mfilename('fullpath')));
end

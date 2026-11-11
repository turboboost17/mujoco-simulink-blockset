function [cur, prev] = exampleBaselines(mjVersion)
%EXAMPLEBASELINES Locate the example metric baselines.
%   [cur, prev] = EXAMPLEBASELINES() returns the baseline for the installed
%   MuJoCo version (cur) and the newest baseline recorded for an older
%   MuJoCo version (prev). Each is a struct with fields
%     version  MuJoCo version 'M.m.p' ('' for prev when there is none)
%     file     tests/baselines/examples_<version>.json ('' when none)
%     data     decoded JSON, [] when the file does not exist
%
%   EXAMPLEBASELINES(mjVersion) uses mjVersion instead of the installed
%   version.
%
%   See also exampleRun, updateExampleBaselines, t_Examples.

if nargin < 1
    v = mujocoBlocksetVersion();
    mjVersion = v.MuJoCo;
end
mjVersion = char(mjVersion);
dirName = fullfile(fileparts(fileparts(mfilename('fullpath'))), 'baselines');

cur = struct('version', mjVersion, ...
    'file', fullfile(dirName, ['examples_' mjVersion '.json']), 'data', []);
if isfile(cur.file)
    cur.data = jsondecode(fileread(cur.file));
end

prev = struct('version', '', 'file', '', 'data', []);
files = dir(fullfile(dirName, 'examples_*.json'));
versions = regexprep({files.name}, '^examples_(.*)\.json$', '$1');
best = [];
for i = 1:numel(versions)
    p = versionParts(versions{i});
    if isempty(p) || compareParts(p, versionParts(mjVersion)) >= 0
        continue
    end
    if isempty(best) || compareParts(p, best) > 0
        best = p;
        prev.version = versions{i};
    end
end
if ~isempty(prev.version)
    prev.file = fullfile(dirName, ['examples_' prev.version '.json']);
    prev.data = jsondecode(fileread(prev.file));
end
end

function p = versionParts(s)
p = str2double(strsplit(s, '.'));
if any(isnan(p))
    p = [];
end
end

function c = compareParts(x, y)
n = max(numel(x), numel(y));
x(end+1:n) = 0;
y(end+1:n) = 0;
d = find(x ~= y, 1);
if isempty(d)
    c = 0;
else
    c = sign(x(d) - y(d));
end
end

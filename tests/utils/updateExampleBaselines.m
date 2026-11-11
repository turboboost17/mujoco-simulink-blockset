function file = updateExampleBaselines(names)
%UPDATEEXAMPLEBASELINES Record example metrics as the regression baseline.
%   file = UPDATEEXAMPLEBASELINES() runs every example that exampleRun
%   supports and writes tests/baselines/examples_<MuJoCo version>.json for
%   the installed MuJoCo version. It prints the drift against the newest
%   baseline for an older MuJoCo version; review it (and the t_Examples
%   behavior checks) before committing the file.
%
%   UPDATEEXAMPLEBASELINES(names) re-records only the named examples and
%   keeps the others from the existing file.
%
%   See also exampleRun, exampleBaselines, t_Examples.

if nargin < 1
    names = exampleRun();
end
names = cellstr(names);
[cur, prev] = exampleBaselines();

examples = struct();
if ~isempty(cur.data)
    examples = cur.data.examples;
end
for i = 1:numel(names)
    fprintf('[baseline] %s ...\n', names{i});
    [metrics, ~, info] = exampleRun(names{i});
    examples.(names{i}) = metrics;
    fprintf('[baseline] %s: %s s simulated in %.1f s\n', names{i}, info.stopTime, info.wallTime);
end
examples = orderfields(examples);

baseline = struct( ...
    'mujocoVersion', cur.version, ...
    'matlabRelease', version('-release'), ...
    'created', char(datetime('now', 'Format', 'yyyy-MM-dd')), ...
    'examples', examples);
if ~isfolder(fileparts(cur.file))
    mkdir(fileparts(cur.file));
end
fid = fopen(cur.file, 'w');
assert(fid > 0, 'updateExampleBaselines:write', 'Cannot write %s.', cur.file);
fwrite(fid, jsonencode(baseline, 'PrettyPrint', true));
fclose(fid);
file = cur.file;
fprintf('[baseline] wrote %s\n', file);

if ~isempty(prev.data)
    fprintf('[baseline] drift against MuJoCo %s:\n', prev.version);
    for i = 1:numel(names)
        if ~isfield(prev.data.examples, names{i})
            continue
        end
        old = prev.data.examples.(names{i});
        new = examples.(names{i});
        fields = fieldnames(new);
        for k = 1:numel(fields)
            f = fields{k};
            if ~isfield(old, f)
                fprintf('  %-28s %-24s new metric\n', names{i}, f);
            elseif ~isequal(size(old.(f)), size(new.(f)))
                fprintf('  %-28s %-24s size %s -> %s\n', names{i}, f, ...
                    mat2str(size(old.(f))), mat2str(size(new.(f))));
            else
                fprintf('  %-28s %-24s max |diff| %.3g\n', names{i}, f, ...
                    max(abs(new.(f)(:) - old.(f)(:))));
            end
        end
    end
end
end

classdef t_BlocksetVersion < matlab.unittest.TestCase
    % Validate mujocoBlocksetVersion against install.m and the release-tag rule.

    properties (TestParameter)
        Architecture = {'win64', 'glnxa64', 'linux-x86_64', 'linux-aarch64'}
    end

    methods (Test, TestTags = {'Core','Version'})

        function releaseMatchesInstallRuntime(testCase)
            % The first three release fields are the MuJoCo version install.m fetches.
            v = mujocoBlocksetVersion();
            tok = regexp(fileread(fullfile(v.Root, 'install.m')), ...
                'MJ_VER\s*=\s*''([0-9.]+)''', 'tokens', 'once');
            testCase.assertNotEmpty(tok, 'MJ_VER not found in install.m');
            parts = strsplit(v.Release, '.');
            testCase.verifyNumElements(parts, 4);
            testCase.verifyEqual(strjoin(parts(1:3), '.'), tok{1});
        end

        function minimumReleaseCheck(testCase)
            v = mujocoBlocksetVersion();
            mujocoBlocksetVersion(v.Release);   % equal passes
            mujocoBlocksetVersion('3.3.1');     % older passes, short form
            testCase.verifyError(@() mujocoBlocksetVersion('99.0.0.0'), 'mujoco:blockset:VersionTooOld');
            testCase.verifyError(@() mujocoBlocksetVersion('3.x'), 'mujoco:blockset:BadVersion');
        end

        function releaseArchiveIsPinned(testCase, Architecture)
            v = mujocoBlocksetVersion();
            entry = localReleaseEntry(v.Root, Architecture, v.Release);
            testCase.assertNotEmpty(entry, sprintf( ...
                'No release archive pin for %s %s.', Architecture, v.Release));
            testCase.verifyNotEmpty(entry.sha256);
            testCase.verifyMatches(entry.sha256, '^[0-9a-f]{64}$');
            parts = strsplit(v.Release, '.');
            runtime = strjoin(parts(1:3), '.');
            testCase.verifySubstring(entry.downloadLink, ...
                ['/releases/download/' runtime '/']);
        end
    end
end

function entry = localReleaseEntry(root, arch, release)
data = jsondecode(fileread(fullfile(root, 'tools', 'links.json')));
if ~iscell(data.files)
    data.files = num2cell(data.files);
end
entry = struct.empty;
for k = 1:numel(data.files)
    candidate = data.files{k};
    if strcmp(candidate.name, 'mujoco') && ...
            strcmp(candidate.arch, arch) && ...
            strcmp(candidate.version, release(1:find(release == '.', 1, 'last') - 1)) && ...
            isfield(candidate, 'sha256')
        entry = candidate;
        return;
    end
end
end

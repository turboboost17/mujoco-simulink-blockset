function install(target)
% INSTALL Download MuJoCo and GLFW libraries for local MEX build and
%   optionally for ROS2 cross-compilation targets.
%
%   install()        - Download libraries for the current platform (Windows/Linux)
%   install('ros2')  - Also download Linux aarch64 MuJoCo for ROS2 deployment

%% Run this script once and follow the instructions
% Make sure you run this script from this folder.

arguments
    target {mustBeMember(target, {'', 'ros2'})} = ''
end

MJ_VER = '4.1.0';
GLFW_VER = '3.3.7';
urlsList = fileread("tools/links.json");
blockPath = './blocks/';
examplePath = './examples/';
srcPath = './src/';
toolPath = './tools/';

glfwRunTimeLib = 'lib-static-ucrt';
% Universal C Run Time (UCRT) is installed in windows 10 or beyond by
% default

%% DOWNLOAD MUJOCO
clear mex %#ok<CLMEX>
mjPath = downloader(urlsList, "mujoco", MJ_VER);
if ~ispc
    folder = fullfile(mjPath, ['mujoco-', MJ_VER]);
    copyfile(fullfile(folder, '*'), mjPath);
    rmdir(folder, 's');
end

%% DOWNLOAD GLFW
if ispc
    glfwTopPath = downloader(urlsList, "glfw", GLFW_VER);
end

%% MATLAB PATH ADDITION
addpath(blockPath);
addpath(examplePath);
addpath(toolPath);
savepath
disp(' ')
disp("MuJoCo block library and examples added to MATLAB path and saved");

%% SHARED LIB COPY PATH ADDITION
% Alternatively you can add the dll location to system path
mujocoIncPath = fullfile(mjPath, 'include');
mujocoImportLibPath = fullfile(mjPath, 'lib');

if ispc
    mujocoDll = fullfile(mjPath, 'bin', 'mujoco.dll');
    safeCopyDll(mujocoDll, blockPath);

    glfwPath = fullfile(glfwTopPath, ['glfw-', GLFW_VER, '.bin.WIN64']);
    glfwIncPath = fullfile(glfwPath, 'include');
    glfwImportLibPath = fullfile(glfwPath, glfwRunTimeLib);

    glfwDll = fullfile(glfwImportLibPath, 'glfw3.dll');
    safeCopyDll(glfwDll, blockPath);
else
    mjSo = fullfile(mjPath, 'lib', ['libmujoco.so.', MJ_VER]);
    copyfile(mjSo, blockPath);
    ensureLinuxLibmujocoSymlink(fullfile(mjPath, 'lib'), MJ_VER);
end

%% Path (MATLAB)
addpath(srcPath);
addpath(mujocoIncPath);
if ispc
    addpath(glfwIncPath);
    linkPaths = {glfwImportLibPath, mujocoImportLibPath};
    incPaths = {mujocoIncPath, fullfile(pwd, srcPath), glfwIncPath};
else
    linkPaths = {mujocoImportLibPath};
    incPaths = {mujocoIncPath, fullfile(pwd, srcPath)};
end
savepath

%% MEX Build configuration
% Replace only the prefs install owns; device-profile prefs such as
% ros2TargetArch and ros2CredentialCache must survive an SDK upgrade.
installPrefs = {'MJ_VER', 'linkPaths', 'incPaths', 'srcPaths', ...
    'glfwIncPath', 'glfwImportLibPath', 'ros2Archs', 'ros2Paths', 'ros2SrcPaths'};
for k = 1:numel(installPrefs)
    if ispref('mujoco', installPrefs{k})
        rmpref('mujoco', installPrefs{k});
    end
end

addpref('mujoco', 'MJ_VER', MJ_VER);
addpref('mujoco', 'linkPaths', linkPaths);
addpref('mujoco', 'incPaths', incPaths);
addpref('mujoco', 'srcPaths', {fullfile(pwd, srcPath)});
if ispc
    addpref('mujoco', 'glfwIncPath', glfwIncPath);
    addpref('mujoco', 'glfwImportLibPath', glfwImportLibPath);
end

%% ROS2 TARGET PREFETCH
% Download Linux MuJoCo for cross-compilation to ROS2 targets.
% Both x86_64 and aarch64 are downloaded so the correct library is
% available regardless of the ROS2 target architecture.
% GLFW on Linux is provided by the system package (libglfw3-dev).
if strcmp(target, 'ros2')
    ros2Archs = {'linux-x86_64', 'linux-aarch64'};
    ros2Prefs = struct();

    for archIdx = 1:length(ros2Archs)
        ros2Arch = ros2Archs{archIdx};
        disp(' ')
        disp("=== Downloading MuJoCo for ROS2 target (" + ros2Arch + ") ===");

        ros2MjPath = downloadForArch(urlsList, "mujoco", MJ_VER, ros2Arch);

        % Flatten extracted directory (tar.gz extracts into a versioned subfolder)
        ros2MjSubfolder = fullfile(ros2MjPath, ['mujoco-', MJ_VER]);
        if isfolder(ros2MjSubfolder)
            copyfile(fullfile(ros2MjSubfolder, '*'), ros2MjPath);
            rmdir(ros2MjSubfolder, 's');
        end

        ros2MjIncPath = fullfile(ros2MjPath, 'include');
        ros2MjLibPath = fullfile(ros2MjPath, 'lib');

        % Recreate libmujoco.so -> libmujoco.so.<MJ_VER> symlink for the
        % cross-compile target. Windows tar.exe drops symlinks silently,
        % so without this the generated ROS2 node fails to dlopen
        % "libmujoco.so" on Linux/aarch64 hosts.
        ensureLinuxLibmujocoSymlink(ros2MjLibPath, MJ_VER);

        % Store per-architecture paths for preference saving
        ros2Prefs.(strrep(ros2Arch, '-', '_')).incPath = ros2MjIncPath;
        ros2Prefs.(strrep(ros2Arch, '-', '_')).libPath = ros2MjLibPath;
        ros2Prefs.(strrep(ros2Arch, '-', '_')).mjPath  = ros2MjPath;

        disp("  Installed to: " + ros2MjPath);
    end

    % Save ROS2 target-specific build preferences (both architectures)
    ros2PrefNames = {'ros2Archs', 'ros2Paths', 'ros2SrcPaths'};
    for k = 1:length(ros2PrefNames)
        if ispref('mujoco', ros2PrefNames{k})
            rmpref('mujoco', ros2PrefNames{k});
        end
    end
    addpref('mujoco', 'ros2Archs', ros2Archs);
    addpref('mujoco', 'ros2Paths', ros2Prefs);
    addpref('mujoco', 'ros2SrcPaths', {fullfile(pwd, srcPath)});

    disp(' ')
    disp("ROS2 MuJoCo libraries installed for architectures:");
    for archIdx = 1:length(ros2Archs)
        archKey = strrep(ros2Archs{archIdx}, '-', '_');
        disp("  " + ros2Archs{archIdx} + ": " + ros2Prefs.(archKey).libPath);
    end
    disp(' ')
    disp("Ensure the ROS2 target has libglfw3-dev installed:");
    disp("  sudo apt install libglfw3-dev libgl-dev");
end

%% OPTIONAL BRICK SDF PLUGIN BUILD
localBuildBrickSdfPlugin();

%% Local functions
    function localBuildBrickSdfPlugin()
        pluginSourceDir = fullfile(pwd, 'plugins', 'brick_sdf');
        if ~isfolder(pluginSourceDir)
            return;
        end

        originalPath = getenv('PATH');
        restorePath = onCleanup(@() setenv('PATH', originalPath));
        setenv('PATH', localCleanPath(originalPath));

        disp(' ')
        disp("=== Building parametric brick SDF plugin ===");
        try
            artifact = build_brick_sdf_plugin;
            disp("  Installed brick SDF plugin: " + artifact);
        catch ME
            warning('mujoco:install:brickSdfBuild', ...
                ['Parametric brick SDF plugin build skipped. ' ...
                 'Run mex -setup C++ and then build_brick_sdf_plugin to enable the brick MJCF examples. ' ...
                 'Reason: %s'], ME.message);
        end
    end

    function downloadfolder = downloader(urlsList, name, version)
    % Download library for the current MATLAB platform architecture
        downloadfolder = downloadForArch(urlsList, name, version, computer('arch'));
    end

    function downloadfolder = downloadForArch(urlsList, name, version, arch)
    % Download library for a specified architecture
        libraryFolder = 'lib';
        downloadfolder = fullfile(pwd, libraryFolder, arch, name);
        urlJson = jsondecode(urlsList);
        % Entries with and without "sha256" decode to a cell array.
        entries = urlJson.files;
        if ~iscell(entries)
            entries = num2cell(entries);
        end
        downloadLink = '';
        expectedSha256 = '';
        for i = 1:numel(entries)
            obj = entries{i};
            if strcmp(obj.name, name) && strcmp(obj.version, version) && strcmp(obj.arch, arch)
                downloadLink = obj.downloadLink;
                expectedSha256 = '';
                if isfield(obj, 'sha256')
                    expectedSha256 = lower(char(obj.sha256));
                end
            end
        end

        if isempty(downloadLink)
            error('mujoco:install:noDownloadLink', ...
                'No download link found for %s v%s arch=%s in tools/links.json', ...
                name, version, arch);
        end

        disp(' ')
        disp('Download URL is:');
        disp(downloadLink);

        [~, ~, ext] = fileparts(downloadLink);
        if ~ismember(ext, {'.zip', '.gz'})
            error('mujoco:install:unknownExtension', ...
                'Unknown extension %s. Unable to extract archive.', ext);
        end
        downloadFile = fullfile(libraryFolder, sprintf( ...
            'download_%s_%s_%s%s', name, version, arch, ext));
        if ~isfolder(libraryFolder)
            mkdir(libraryFolder);
        end
        downloadVerifiedArchive(downloadFile, downloadLink, expectedSha256);
        keepPlaceholder = isfile(fullfile(downloadfolder, '.gitkeep'));
        if isfolder(downloadfolder)
            disp(' ')
            disp('folder exists already. it will be replaced');
            replaceLockedFolder(downloadfolder);
        end
        if strcmp(ext, '.zip')
            unzip(downloadFile, downloadfolder);
        elseif strcmp(ext, '.gz')
            untar(downloadFile, downloadfolder);
        end
        if keepPlaceholder
            placeholder = fopen(fullfile(downloadfolder, '.gitkeep'), 'w');
            if placeholder >= 0
                fclose(placeholder);
            end
        end
        disp(' ')
        disp(name + " downloaded and extracted to this path:");
        disp(downloadfolder)
    end
end

function pathOut = localCleanPath(pathIn)
%LOCALCLEANPATH Remove empty/duplicate entries without changing OS PATH.
separator = ';';
if isunix
    separator = ':';
end
entries = strsplit(char(pathIn), separator);
entries = entries(~cellfun(@isempty, entries));
pathOut = strjoin(unique(entries, 'stable'), separator);
end

function downloadVerifiedArchive(downloadFile, downloadLink, expectedSha256)
%DOWNLOADVERIFIEDARCHIVE Reuse a verified cache or download with retries.
%
% MATLAB's default websave timeout is only five seconds. A slow DNS response
% can therefore fail before transfer starts. Keep the archive path stable so
% interrupted installs can resume, but reuse it only when the pinned digest is
% available and matches.
if isfile(downloadFile) && ~isempty(expectedSha256)
    cachedSha256 = fileSha256(downloadFile);
    if strcmp(cachedSha256, expectedSha256)
        disp("Using verified download cache: " + downloadFile);
        return
    end
    warning('mujoco:install:cacheChecksumMismatch', ...
        ['Cached archive does not match its pinned SHA-256 and will be replaced.\n' ...
         '  file %s'], downloadFile);
    delete(downloadFile);
end

maxAttempts = 3;
timeoutSeconds = 120;
for attempt = 1:maxAttempts
    try
        options = weboptions('Timeout', timeoutSeconds);
        websave(downloadFile, downloadLink, options);
        break;
    catch downloadError
        if isfile(downloadFile)
            delete(downloadFile);
        end
        if attempt == maxAttempts
            error('mujoco:install:downloadFailed', ...
                ['Could not download %s after %d attempts with a %d second timeout.\n' ...
                 'Last error: %s'], downloadLink, maxAttempts, timeoutSeconds, ...
                downloadError.message);
        end
        warning('mujoco:install:downloadRetry', ...
            ['Download attempt %d/%d failed; retrying in %d second(s).\n' ...
             '  URL: %s\n  Error: %s'], ...
            attempt, maxAttempts, 2^attempt, downloadLink, downloadError.message);
        pause(2^attempt);
    end
end

if ~isempty(expectedSha256)
    actualSha256 = fileSha256(downloadFile);
    if ~strcmp(actualSha256, expectedSha256)
        delete(downloadFile);
        error('mujoco:install:checksumMismatch', ...
            'SHA-256 mismatch for %s\n  expected %s\n  actual   %s', ...
            downloadLink, expectedSha256, actualSha256);
    end
    disp("SHA-256 verified: " + actualSha256);
end
end

function replaceLockedFolder(folder)
%REPLACELOCKEDFOLDER Remove or defer cleanup of an installed SDK directory.
%
% On Windows, plugin DLLs can stay mapped in another MATLAB process and make
% recursive deletion fail. Windows can still rename the directory containing
% a mapped file, so preserve the old SDK under a unique ignored name and let
% the next SDK extract into a clean destination.
folder = char(folder);
try
    rmdir(folder, 's');
catch removalError
    stamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'));
    oldFolder = sprintf('%s.old_%s', folder, stamp);
    try
        movefile(folder, oldFolder, 'f');
    catch moveError
        error('mujoco:install:sdkLocked', ...
            ['Could not remove or move the existing SDK directory: %s\n' ...
             'Close MATLAB/Simulink sessions using its DLLs or remove the folder, then retry.\n' ...
             'Removal error: %s\nMove error: %s'], ...
            folder, removalError.message, moveError.message);
    end
    warning('mujoco:install:deferredCleanup', ...
        ['Existing SDK directory was moved aside because some files are in use: %s\n' ...
         'It is safe to delete this ignored .old_ directory after all MATLAB sessions close.'], ...
        oldFolder);
end
end

function ensureLinuxLibmujocoSymlink(libDir, mjVer)
%ENSURELINUXLIBMUJOCOSYMLINK Recreate libmujoco.so -> libmujoco.so.X.Y.Z.
%
% Windows tar.exe silently fails to create symlinks when extracting Linux
% .tar.gz archives, so the libmujoco.so soname symlink is missing after
% download on a Windows host (and after re-extraction on Linux too if the
% archive was repacked on Windows). Without this link, runtime dlopen of
% "libmujoco.so" fails on Linux/WSL/arm64 deploy targets.
%
%   libDir : absolute path to ...lib/<arch>/mujoco/lib
%   mjVer  : MuJoCo version string (e.g. '3.8.0')
%
% On Windows we write a tiny shell script next to the archive describing
% the link the user (or the cross-compile target) must materialize. On
% Linux we create the symlink directly.

    target = ['libmujoco.so.', mjVer];
    linkName = fullfile(libDir, 'libmujoco.so');
    targetPath = fullfile(libDir, target);

    if ~isfile(targetPath)
        warning('mujoco:install:missingSo', ...
            'Expected %s not found; skipping symlink creation.', targetPath);
        return;
    end

    if isunix
        % Native Linux/macOS: create symlink directly.
        if isfile(linkName)
            try
                delete(linkName);
            catch
            end
        end
        cmd = sprintf('ln -sf "%s" "%s"', target, linkName);
        [status, out] = system(cmd);
        if status ~= 0
            warning('mujoco:install:lnFailed', ...
                'ln -sf failed (%d): %s', status, strtrim(out));
        end
    else
        % Windows: drop a small POSIX script next to the lib so the
        % deploy step (or a WSL preflight) can materialize the link on
        % the target file system. Idempotent; safe to re-run.
        scriptPath = fullfile(libDir, 'create_libmujoco_symlink.sh');
        fid = fopen(scriptPath, 'w');
        if fid < 0
            warning('mujoco:install:scriptOpen', ...
                'Could not create %s', scriptPath);
            return;
        end
        cleanup = onCleanup(@() fclose(fid));
        fprintf(fid, '#!/bin/sh\n');
        fprintf(fid, '# Auto-generated by install.m -- recreates the libmujoco.so soname\n');
        fprintf(fid, '# symlink that Windows tar.exe drops when extracting MuJoCo Linux\n');
        fprintf(fid, '# archives. Run this on the Linux/WSL/arm64 host before colcon build.\n');
        fprintf(fid, 'set -eu\n');
        fprintf(fid, 'cd "$(dirname "$0")"\n');
        fprintf(fid, 'ln -sf %s libmujoco.so\n', target);
        fprintf(fid, 'echo "Created libmujoco.so -> %s"\n', target);
        clear cleanup
        % Try WSL passthrough so Windows users get the link on the
        % Linux subsystem too. Best-effort, non-fatal.
        wslLibDir = winPathToWsl(libDir);
        if ~isempty(wslLibDir)
            cmd = sprintf('wsl -e sh -c "cd ''%s'' && ln -sf %s libmujoco.so" 2>nul', ...
                wslLibDir, target);
            [status, ~] = system(cmd);
            if status == 0
                disp("  WSL symlink created: " + wslLibDir + "/libmujoco.so -> " + target);
            end
        end
    end
end

function wslPath = winPathToWsl(winPath)
%WINPATHTOWSL Convert C:\Foo\Bar to /mnt/c/Foo/Bar (best effort).
    wslPath = '';
    if numel(winPath) < 3 || winPath(2) ~= ':'
        return;
    end
    drive = lower(winPath(1));
    rest = strrep(winPath(3:end), '\', '/');
    wslPath = ['/mnt/', drive, rest];
end

function safeCopyDll(srcFile, destDir)
%SAFECOPYDLL Copy a DLL into destDir, tolerating a locked destination.
%
% Windows refuses to overwrite a DLL while another process (typically
% another MATLAB instance with mj_sfun loaded) has it mapped. But it
% *does* allow renaming the locked file. So: rename the existing copy
% aside with a unique .old_* suffix, then copy the new file into place.
% The .old_* file is harmless and ignored by .gitignore; it can be
% removed after all MATLAB sessions release the mex.
    srcFile = char(srcFile);
    destDir = char(destDir);
    [~, name, ext] = fileparts(srcFile);
    destFile = fullfile(destDir, [name, ext]);
    if isfile(destFile)
        if strcmp(fileSha256(char(srcFile)), fileSha256(char(destFile)))
            disp("Runtime DLL already matches: " + destFile);
            return
        end
        stamp = char(datetime('now', 'Format', 'yyyyMMdd_HHmmss_SSS'));
        oldFile = [destFile, '.old_', stamp];
        try
            movefile(destFile, oldFile, 'f');
        catch ME
            error('mujoco:install:dllLocked', ...
                ['Could not move locked destination DLL aside: %s\n' ...
                 'Close MATLAB/Simulink sessions using this DLL or run clear mex there, then retry.\n' ...
                 'Original error: %s'], destFile, ME.message);
        end
    end
    try
        copyfile(srcFile, destDir, 'f');
    catch copyError
        if isfile(char(destFile))
            if strcmp(fileSha256(char(srcFile)), fileSha256(char(destFile)))
                disp("Runtime DLL is locked but already matches: " + destFile);
                return
            end
        end
        rethrow(copyError);
    end
end

function hex = fileSha256(file)
%FILESHA256 Lowercase hex SHA-256 of a file.
    md = java.security.MessageDigest.getInstance('SHA-256');
    fid = fopen(file, 'r');
    if fid < 0
        error('mujoco:install:checksumOpen', 'Could not open %s', file);
    end
    cleanup = onCleanup(@() fclose(fid));
    while true
        chunk = fread(fid, 8*1024*1024, '*uint8');
        if isempty(chunk)
            break;
        end
        md.update(typecast(chunk, 'int8'));
    end
    [message, number] = ferror(fid);
    if number ~= 0 && ~feof(fid)
        error('mujoco:install:checksumRead', 'Could not read %s: %s', file, message);
    end
    digest = typecast(int8(md.digest()), 'uint8');
    hex = lower(reshape(dec2hex(digest, 2).', 1, []));
end

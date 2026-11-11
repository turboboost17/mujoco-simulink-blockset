function varargout = mj_xmlcache(fcn, xmlPath, varargin)
%MJ_XMLCACHE Reuse MJCF metadata queries while the model files are unchanged.
%   [out1, out2, ...] = MJ_XMLCACHE(fcn, xmlPath, arg2, ...) returns the
%   outputs of fcn(xmlPath, arg2, ...). Every such query (mj_initbus_mex,
%   mj_sampletime, mj_depth_near_far) compiles the whole MuJoCo model, and
%   mask initialization runs many times per model update (each MuJoCo Plant
%   and each RGB/Depth parser), which costs seconds per call for mesh-heavy
%   robots. A previous result for the same function, file, arguments and
%   number of outputs is returned instead while
%     * the MJCF file and every XML file it references (<include>, <model>)
%       have byte-identical contents, and
%     * every other file it references (meshes, textures, height fields)
%       keeps the same size and modification time.
%
%   MJ_XMLCACHE('clear') empties the cache; so does "clear mj_xmlcache".
%
%   See also mj_initbus.

persistent cache
if isempty(cache) || (ischar(fcn) && strcmp(fcn, 'clear'))
    cache = containers.Map('KeyType', 'char', 'ValueType', 'any');
    if ischar(fcn)
        return;
    end
end

xmlPath = char(xmlPath);
nOut = max(nargout, 1);
if ~isfile(xmlPath)
    % Let fcn report the missing file exactly as it would uncached.
    [varargout{1:nOut}] = fcn(xmlPath, varargin{:});
    return;
end

key = strjoin({func2str(fcn), xmlPath, num2str(nOut), jsonencode(varargin)}, '|');
sig = modelSignature(xmlPath);
if isKey(cache, key)
    entry = cache(key);
    if isequal(entry.sig, sig)
        varargout = entry.out;
        return;
    end
end

out = cell(1, nOut);
[out{:}] = fcn(xmlPath, varargin{:});
if cache.Count >= 64
    remove(cache, keys(cache));
end
cache(key) = struct('sig', {sig}, 'out', {out});
varargout = out;
end

function sig = modelSignature(xmlPath)
% MuJoCo resolves <include> and asset paths against the main model
% directory (assets also against meshdir/texturedir/assetdir); the
% referencing file's directory is only tried as a fallback.
mainDir = fileparts(xmlPath);
xmlFiles = {xmlPath};
texts = {};
assetRefs = {};
assetDirs = {};
k = 0;
while k < numel(xmlFiles)
    k = k + 1;
    try
        txt = fileread(xmlFiles{k});
    catch
        txt = '';
    end
    texts{k} = txt; %#ok<AGROW>
    fileDir = fileparts(xmlFiles{k});
    dirs = regexp(txt, '\<(?:meshdir|texturedir|assetdir)\s*=\s*["'']([^"'']*)["'']', 'tokens');
    for d = 1:numel(dirs)
        assetDirs{end+1} = absolutePath(dirs{d}{1}, mainDir); %#ok<AGROW>
    end
    refs = regexp(txt, '\<file\s*=\s*["'']([^"'']+)["'']', 'tokens');
    for r = 1:numel(refs)
        ref = refs{r}{1};
        if ~isempty(regexpi(ref, '\.(xml|mjcf)$', 'once'))
            p = resolveRef(ref, {mainDir, fileDir});
            if ~any(strcmp(xmlFiles, p))
                xmlFiles{end+1} = p; %#ok<AGROW>
            end
        else
            assetRefs(end+1, :) = {ref, fileDir}; %#ok<AGROW>
        end
    end
end

assets = cell(size(assetRefs, 1), 1);
for r = 1:size(assetRefs, 1)
    p = resolveRef(assetRefs{r, 1}, [assetDirs, {mainDir, assetRefs{r, 2}}]);
    info = dir(p);
    if isscalar(info) && ~info.isdir
        assets{r} = sprintf('%s|%d|%.10f', p, info.bytes, info.datenum);
    else
        assets{r} = [p '|missing'];
    end
end
sig = {xmlFiles, texts, assets};
end

function p = resolveRef(ref, searchDirs)
if isAbsolute(ref)
    p = ref;
    return;
end
p = fullfile(searchDirs{1}, ref);
for d = 1:numel(searchDirs)
    candidate = fullfile(searchDirs{d}, ref);
    if isfile(candidate)
        p = candidate;
        return;
    end
end
end

function p = absolutePath(p, baseDir)
if ~isAbsolute(p)
    p = fullfile(baseDir, p);
end
end

function tf = isAbsolute(p)
if ispc
    tf = ~isempty(regexp(p, '^([A-Za-z]:[\\/]|[\\/]{2})', 'once'));
else
    tf = startsWith(p, '/');
end
end

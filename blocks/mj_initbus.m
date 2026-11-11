function [a,b,c,d,e,f,g] = mj_initbus(xmlPath, camWidths, camHeights)
% Copyright 2022-2023 The MathWorks, Inc.
% mj_initbus_mex only reads model metadata and creates buses. Keep it in the
% MATLAB process so model/plugin loading uses the same environment as the
% runtime MEX functions.
%
% Inputs:
%   xmlPath    - Path to MuJoCo XML file
%   camWidths  - (optional) Scalar or vector of custom camera widths per camera (<=0 means use MJCF default)
%   camHeights - (optional) Scalar or vector of custom camera heights per camera (<=0 means use MJCF default)
%
% Per-camera resolution control:
%   - Scalar: applies to all cameras
%   - Vector: applies per-camera (missing entries use MJCF default)
%   - Values <= 0: use MJCF default offwidth/offheight
%
% Results are cached per MJCF content (see mj_xmlcache): mask
% initialization calls this for every Plant and parser block on each model
% update, and every uncached call compiles the whole MuJoCo model.
%
if nargin < 2
    camWidths = 0;  % Use MJCF default
end
if nargin < 3
    camHeights = 0;  % Use MJCF default
end

xmlPath = resolveXmlPath(xmlPath);
% Always request every output so all callers share one cache entry.
out = cell(1, 7);
[out{:}] = mj_xmlcache(@mj_initbus_mex, xmlPath, camWidths, camHeights);
if ~all(cellfun(@mj_busExist, out(1:5)))
    % Bus objects were cleared from the base workspace after the cached
    % call; the mex recreates them under the same content-derived names.
    [out{:}] = mj_initbus_mex(xmlPath, camWidths, camHeights);
end
[a, b, c, d, e, f, g] = out{:};
end

function resolvedPath = resolveXmlPath(xmlPath)
resolvedPath = char(xmlPath);
matlabPathMatch = which(resolvedPath);
if ~isempty(matlabPathMatch)
    resolvedPath = matlabPathMatch;
elseif isfile(resolvedPath) && ~isAbsolutePath(resolvedPath)
    resolvedPath = fullfile(pwd, resolvedPath);
end
end

function tf = isAbsolutePath(filePath)
if ispc
    tf = ~isempty(regexp(filePath, '^[A-Za-z]:[\\/]|^\\', 'once'));
else
    tf = startsWith(filePath, filesep);
end
end
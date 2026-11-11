function [simOut, simMeta] = tRunSim(modelPath, opts)
%TRUNSIM Run a Simulink model with controlled mask parameters.
%
%   [simOut, simMeta] = tRunSim(modelPath)
%   [simOut, simMeta] = tRunSim(modelPath, Name=Value)
%
%   Loads the model, applies mj block mask overrides via mask parameter
%   name, runs the model for a short stop-time, and returns the SimulationOutput
%   and a metadata struct.
%
% Name-Value options:
%   StopTime          - default '0.05' (50 ms of sim time)
%   SolverMode        - 'Normal' or 'Accelerator' (default Normal)
%   MjBlockPath       - full path to the mujoco block (auto-detected if empty)
%   RgbOut            - 'on' | 'off'  (default [] = leave as-is)
%   DepthOut          - 'on' | 'off'  (default [] = leave as-is)
%   SegOut            - 'on' | 'off'  (default [] = leave as-is)
%   RenderingType     - 'Local' | 'Global' | 'None'   (default [] = leave)
%   CustomWidth       - numeric (0 = MJCF default, [] = leave)
%   CustomHeight      - numeric (0 = MJCF default, [] = leave)
%   Pacing            - 'on' | 'off' simulation pacing (default '' = leave)
%   CommentViewers    - comment out Video Viewer blocks (default false)
%
%   All changes are made in memory; the model is closed without saving.

    arguments
        modelPath (1,:) char
        opts.StopTime      (1,:) char = '0.05'
        opts.SolverMode    (1,:) char {mustBeMember(opts.SolverMode, {'Normal','Accelerator'})} = 'Normal'
        opts.MjBlockPath   (1,:) char = ''
        opts.RgbOut        char      = ''
        opts.DepthOut      char      = ''
        opts.SegOut        char      = ''
        opts.RenderingType char      = ''
        opts.CustomWidth            = []
        opts.CustomHeight           = []
        opts.Pacing        char      = ''
        opts.CommentViewers (1,1) logical = false
    end

    [~, modelName] = fileparts(modelPath);
    simMeta.model = modelName;
    simMeta.startWall = tic;

    load_system(modelPath);
    c = onCleanup(@() closeIfOpen(modelName));

    mjBlk = opts.MjBlockPath;
    if isempty(mjBlk)
        candidates = find_system(modelName, 'LookUnderMasks','all', 'FollowLinks','on', 'ReferenceBlock','mjLib/MuJoCo Plant');
        if isempty(candidates)
            candidates = find_system(modelName, 'LookUnderMasks','all', 'FollowLinks','on', 'RegExp','on', 'Name','MuJoCo Plant');
        end
        assert(~isempty(candidates), 'tRunSim:noMjBlock', ...
            'No MuJoCo Plant block found in model %s', modelName);
        mjBlk = candidates{1};
    end
    simMeta.mjBlk = mjBlk;

    % Ensure xmlFile resolves on the current machine BEFORE touching any
    % other mask param that would force mask init to re-run mj_initbus.
    % Saved models may carry a relative MJCF name or another machine's path.
    currentXml = get_param(mjBlk, 'xmlFile');
    if exist(currentXml, 'file') ~= 2
        resolvedXml = resolveModelXml(mjBlk, currentXml, modelPath);
        set_param(mjBlk, 'xmlFile', resolvedXml);
        simMeta.xmlRebased = resolvedXml;
    end

    safeSet = @(param, val) setIfPresent(mjBlk, param, val);
    if ~isempty(opts.RgbOut);        safeSet('rgbOutOption', opts.RgbOut); end
    if ~isempty(opts.DepthOut);      safeSet('depthOutOption', opts.DepthOut); end
    if ~isempty(opts.SegOut);        safeSet('segmentationOutOption', opts.SegOut); end
    if ~isempty(opts.RenderingType); safeSet('renderingType', opts.RenderingType); end
    if ~isempty(opts.CustomWidth)
        safeSet('camWidth',  mat2str(opts.CustomWidth));
    end
    if ~isempty(opts.CustomHeight); safeSet('camHeight', mat2str(opts.CustomHeight)); end

    if ~isempty(opts.Pacing); set_param(modelName, 'EnablePacing', opts.Pacing); end
    if opts.CommentViewers
        viewers = find_system(modelName, 'LookUnderMasks','all', 'FollowLinks','on', ...
            'BlockType','VideoViewer');
        for i = 1:numel(viewers)
            set_param(viewers{i}, 'Commented', 'on');
        end
    end

    set_param(modelName, 'StopTime', opts.StopTime, ...
                         'SimulationMode', opts.SolverMode, ...
                         'FastRestart','off');

    simOut = sim(modelName, 'ReturnWorkspaceOutputs','on');
    simMeta.wallTime = toc(simMeta.startWall);
end

function xml = resolveModelXml(mjBlk, currentXml, modelPath)
% Resolve the MJCF by file name on the MATLAB path (as the Plant mask does
% for xmlFileRel), then next to the model file.
    names = {currentXml};
    try
        names{end+1} = get_param(mjBlk, 'xmlFileRel');
    catch
        % older mask revision without xmlFileRel
    end
    modelFile = modelPath;
    if ~isfile(modelFile)
        modelFile = which(modelPath);
    end
    modelDir = fileparts(modelFile);
    for i = 1:numel(names)
        [~, base, ext] = fileparts(strtrim(names{i}));
        file = [base ext];
        if isempty(base)
            continue
        end
        xml = which(file);
        if isempty(xml) && ~isempty(modelDir) && isfile(fullfile(modelDir, file))
            xml = fullfile(modelDir, file);
        end
        if ~isempty(xml)
            return
        end
    end
    error('tRunSim:xmlNotFound', ...
        'MJCF "%s" used by %s is not on the MATLAB path or next to the model.', ...
        currentXml, mjBlk);
end

function setIfPresent(blk, param, val)
    try
        get_param(blk, param); %#ok<GPRM>
        set_param(blk, param, val);
    catch me
        if contains(me.identifier, 'InvalidParameter') || contains(me.identifier, 'UnrecognizedParameter')
            % silently ignore params that don't exist on this mask revision
            return
        end
        rethrow(me);
    end
end

function closeIfOpen(m)
    try; close_system(m, 0); catch; end %#ok<NOSEMI>
end

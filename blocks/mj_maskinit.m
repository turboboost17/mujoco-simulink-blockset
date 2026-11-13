% Copyright 2022-2023 The MathWorks, Inc.
% 
% MuJoCo Simulink Block Mask Initialization Script
% 
% Phase 2 Performance Optimization Parameters (requires mask update):
%   - rgbOutOption:    'on'/'off' to enable/disable RGB rendering in S-Function
%   - depthOutOption:  'on'/'off' to enable/disable Depth rendering in S-Function  
%   - segmentationOutOption: 'on'/'off' to enable/disable Segmentation rendering
%   - camWidth:        Custom camera width (0 = use MJCF offwidth)
%   - camHeight:       Custom camera height (0 = use MJCF offheight)
%
% S-Function Parameter Order (paramIdx enum in mj_sfun.cpp):
%   0: XML_PARAM_INDEX      - xmlFile path
%   1: RENDERING_INDEX      - rendering type ('Local', 'Global', 'None')
%   2: CONTROL_LENGTH_INDEX - controlLength
%   3: SENSOR_LENGTH_INDEX  - sensorLength
%   4: RGB_LENGTH_INDEX     - rgbLength
%   5: DEPTH_LENGTH_INDEX   - depthLength
%   6: VSYNC_INDEX          - vsyncOn (0/1)
%   7: VISUAL_FPS_INDEX     - visualFPS
%   8: CAMERA_SAMPLETIME_INDEX - cameraSampleTime
%   9: BLOCK_SAMPLETIME_INDEX  - sampleTime
%  10: ZOOM_LEVEL_INDEX     - zoomLevel
%  11: KEYFRAME_PARAM_INDEX - keyframe
%  12: RGB_OUT_OPTION_INDEX - rgbOutOption (0/1) [NEW]
%  13: DEPTH_OUT_OPTION_INDEX - depthOutOption (0/1) [NEW]
%  14: SEG_OUT_OPTION_INDEX - segmentationOutOption (0/1) [NEW]
%  15: CAM_WIDTH_INDEX      - camWidth (0 = use MJCF) [NEW]
%  16: CAM_HEIGHT_INDEX     - camHeight (0 = use MJCF) [NEW]
%  17: TIME_OUT_OPTION_INDEX       - timeOutOn (0/1)
%  18: KEY_STATE_OUT_OPTION_INDEX  - keyStateOutOn (0/1)
%  19: FULL_STATE_OUT_OPTION_INDEX - fullStateOutOn (0/1)
%  20: INIT_STATE_IN_OPTION_INDEX  - initStateMode (0 none, 1 keyframe, 2 mjSTATE_INTEGRATION)
%  21: PAUSE_IN_OPTION_INDEX       - pauseInOn (0/1)
%  22: RESET_IN_OPTION_INDEX       - resetInOn (0/1)
%  23: KEY_STATE_LENGTH_INDEX      - keyStateLength
%  24: FULL_STATE_LENGTH_INDEX     - fullStateLength
%  25: OFFSCREEN_SAMPLES_INDEX     - offscreenSamples (-1 = MJCF default)
%  26: READBACK_MODE_INDEX         - readbackMode (Auto PBO / Direct)
%  27: CAMERA_MODE_INDEX           - cameraMode (Synchronous / Pipelined)
%  28: PHYSICS_STEPS_INDEX         - physicsStepsPerSample (1..1000)
%
% Simulation control / state options (Simulation Control tab):
%   - timeOutOption:     'time' outport (MuJoCo d->time, drives ROS 2 /clock)
%   - stateOutOption:    'None' | 'Keyframe bus' | 'Full state vector' | 'Both'
%                        'state' outport (bus, <key> layout) and/or 'fullState'
%                        outport (mjSTATE_INTEGRATION vector, bit-exact continuation)
%   - initStateInOption: 'None' | 'Keyframe vector' | 'Full state vector'
%                        'initState' inport, applied at start and on every reset
%   - pauseInOption:     'pause' inport, nonzero holds the physics (time stops)
%   - resetInOption:     'reset' inport, rising edge resets to initState (if
%                        enabled) or to the selected keyframe / model defaults
%
% Note: when an optional port is disabled the port is removed from the block,
% which deletes any lines connected to it in the parent model.
%
mjBlk = gcb;
if exist('offscreenSamples', 'var')
    validateattributes(offscreenSamples, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', '>=', -1, '<=', double(intmax('int32'))}, ...
        'mj_maskinit', 'offscreenSamples');
end
stepsPerSample = 1;
if exist('physicsStepsPerSample', 'var')
    validateattributes(physicsStepsPerSample, {'numeric'}, ...
        {'scalar', 'real', 'finite', 'integer', '>=', 1, '<=', 1000}, ...
        'mj_maskinit', 'physicsStepsPerSample');
    stepsPerSample = physicsStepsPerSample;
end
xmlFile = resolveXmlPath(xmlFile);
mo = get_param(mjBlk,'MaskObject');
%% Sensor Bus Config
blankBusPath = [mjBlk, '/sensorToBus/blankSensorBus'];
sensorToBusPath = [mjBlk, '/sensorToBus'];
sensorOut1Path = [mjBlk, '/sensor'];
portIndex = 1;
sensorFieldnames = mj_buselements(sensorBus);

if isempty(sensorFieldnames)
    mo.getDialogControl('sensorBusText').Prompt = ['Sensor Bus Type: ', 'NA'];
    set_param(sensorToBusPath, 'Commented', 'through');
    replacer(mjBlk, 'sensor', 'simulink/Sinks/Terminator')
else
    mo.getDialogControl('sensorBusText').Prompt = ['Sensor Bus Type: ', sensorBus];
    set_param(sensorToBusPath, 'Commented', 'off');
    outportName = 'sensor';
    replacer(mjBlk, outportName, 'simulink/Sinks/Out1');
    set_param([mjBlk, '/', outportName], "Port", num2str(portIndex));
    portIndex = portIndex+1;

    set_param(blankBusPath, 'OutDataTypeStr', ['Bus: ', sensorBus]);
    set_param([sensorToBusPath '/parser'], 'OutputBusName', sensorBus);
end

%% Control Bus Config
controlInportPath = [mjBlk, '/', 'u'];
uToVectorPath = [mjBlk, '/', 'uToVector'];
uPortExpander = [mjBlk, '/uPortExpander'];
controlFieldnames = mj_buselements(controlBus);

% Remove inport for passive simulation case
if isempty(controlFieldnames)
    replacer(mjBlk, 'u', 'simulink/Sources/Ground');
    set_param(uToVectorPath, 'Commented', 'through');
    mo.getDialogControl('controlBusText').Prompt = 'Control Vector Type: NA';
    set_param(uPortExpander, 'Commented', 'through');
else
    set_param(uPortExpander, 'Commented', 'off');
    replacer(mjBlk, 'u', 'simulink/Sources/In1');
    % Set bus or vector
    if strcmp(get_param(mjBlk, 'controlInterfaceType'), 'Bus')
        set_param(controlInportPath, 'OutDataTypeStr', ['Bus: ', controlBus]);
        set_param(uToVectorPath, 'Commented', 'off');
        mo.getDialogControl('controlBusText').Prompt = ['Control Bus Type: ', controlBus];
        set_param(controlInportPath, 'PortDimensions', '-1')
    elseif strcmp(get_param(mjBlk, 'controlInterfaceType'), 'Vector')
        set_param(controlInportPath, 'OutDataTypeStr', 'Inherit: auto');
        set_param(uToVectorPath, 'Commented', 'through');
        mo.getDialogControl('controlBusText').Prompt = ['Control Vector Type: [', strjoin(controlFieldnames, ', '), ']'];
        inputDim = [length(controlFieldnames) 1];
        set_param(controlInportPath, 'PortDimensions', ['[' num2str(inputDim), ']']);
    end
end

%% RGB

blankBusPath = [mjBlk, '/rgbToBus/blankBus'];
rgbToBusPath = [mjBlk, '/rgbToBus'];
rgbOut1Path = [mjBlk, '/rgb'];
rgbFieldnames = mj_buselements(rgbBus);
if isempty(rgbFieldnames)
    mo.getDialogControl('rgbBusText').Prompt = ['RGB Bus Type: ', 'NA'];
else
    mo.getDialogControl('rgbBusText').Prompt = ['RGB Bus Type: ', rgbBus];
end
rgbOutputOption = strcmp(get_param(mjBlk, 'rgbOutOption'), 'on');
if isempty(rgbFieldnames) || ~rgbOutputOption
    set_param([mjBlk '/Rate Transition2'], 'Commented', 'through');
    replacer(mjBlk, 'rgb', 'simulink/Sinks/Terminator')
else
    set_param([mjBlk '/Rate Transition2'], 'Commented', 'off');
    outportName = 'rgb';
    replacer(mjBlk, outportName, 'simulink/Sinks/Out1');
    set_param([mjBlk, '/', outportName], "Port", num2str(portIndex));
    portIndex = portIndex+1;
end

%% Depth
mo.getDialogControl('rgbBusText').Prompt = ['RGB Bus Type: ', rgbBus];
depthOut1Path = [mjBlk, '/depth'];
depthFieldnames = mj_buselements(depthBus);
if isempty(depthFieldnames)
    mo.getDialogControl('depthBusText').Prompt = ['Depth Bus Type: ', 'NA'];
else
    mo.getDialogControl('depthBusText').Prompt = ['Depth Bus Type: ', depthBus];
end
depthOutputOption = strcmp(get_param(mjBlk, 'depthOutOption'), 'on');

if isempty(depthFieldnames) || ~depthOutputOption
    set_param([mjBlk '/Rate Transition3'], 'Commented', 'through');
    replacer(mjBlk, 'depth', 'simulink/Sinks/Terminator')
else
    set_param([mjBlk '/Rate Transition3'], 'Commented', 'off');
    outportName = 'depth';
    replacer(mjBlk, 'depth', 'simulink/Sinks/Out1');
    set_param([mjBlk, '/', outportName], "Port", num2str(portIndex));
    portIndex = portIndex+1;
end

[znear, zfar] = mj_xmlcache(@mj_depth_near_far, xmlFile);
set_param(mjBlk, 'znear', num2str(znear));
set_param(mjBlk, 'zfar', num2str(zfar));

assignin('base','znear', znear);
assignin('base','zfar', zfar);


%% Segmentation
segmentationOut1Path = [mjBlk, '/segment'];
segmentationFieldnames = mj_buselements(segmentationBus);
if isempty(segmentationFieldnames)
    mo.getDialogControl('segmentationBusText').Prompt = ['Segmentation Bus Type: ', 'NA'];
else
    mo.getDialogControl('segmentationBusText').Prompt = ['Segmentation Bus Type: ', segmentationBus];
end
segmentationOutputOption = strcmp(get_param(mjBlk, 'segmentationOutOption'), 'on');

if isempty(segmentationFieldnames) || ~segmentationOutputOption
    set_param([mjBlk '/Rate Transition1'], 'Commented', 'through');
    replacer(mjBlk, 'segment', 'simulink/Sinks/Terminator')
else
    set_param([mjBlk '/Rate Transition1'], 'Commented', 'off');
    outportName = 'segment';
    replacer(mjBlk, outportName, 'simulink/Sinks/Out1');
    set_param([mjBlk, '/', outportName], "Port", num2str(portIndex));
    portIndex = portIndex+1;
end



%% Sample Time
sampleTime = stepsPerSample * mj_xmlcache(@mj_sampletime, xmlFile);
assignin('base','sampleTime', sampleTime);
set_param(mjBlk, 'sampleTime', num2str(sampleTime));

mo.getDialogControl('sampleTimeText').Prompt = ['Sample Time: ', num2str(sampleTime)];

%% Simulation control and state I/O
% Variables below (timeOutOn ... fullStateLength) are consumed by the S-Function parameters.
% keyStateLength/fullStateLength/stateDims are computed in the mask initialization.
timeOutOn = double(strcmp(get_param(mjBlk, 'timeOutOption'), 'on'));
stateOutSel = get_param(mjBlk, 'stateOutOption');
keyStateOutOn = double(any(strcmp(stateOutSel, {'Keyframe bus', 'Both'})));
fullStateOutOn = double(any(strcmp(stateOutSel, {'Full state vector', 'Both'})));
switch get_param(mjBlk, 'initStateInOption')
    case 'Keyframe vector'
        initStateMode = 1;
    case 'Full state vector'
        initStateMode = 2;
    otherwise
        initStateMode = 0;
end
pauseInOn = double(strcmp(get_param(mjBlk, 'pauseInOption'), 'on'));
resetInOn = double(strcmp(get_param(mjBlk, 'resetInOption'), 'on'));

% Optional inports are numbered after the control inport
inPortIndex = 1;
if strcmp(get_param([mjBlk '/u'], 'BlockType'), 'Inport')
    inPortIndex = 2;
end
inPortIndex = setOptionalPort(mjBlk, 'initState', initStateMode ~= 0, 'in', inPortIndex);
if initStateMode == 1
    set_param([mjBlk '/initState'], 'PortDimensions', num2str(keyStateLength));
elseif initStateMode == 2
    set_param([mjBlk '/initState'], 'PortDimensions', num2str(fullStateLength));
end
inPortIndex = setOptionalPort(mjBlk, 'pause', pauseInOn, 'in', inPortIndex);
setOptionalPort(mjBlk, 'reset', resetInOn, 'in', inPortIndex);

portIndex = setOptionalPort(mjBlk, 'time', timeOutOn, 'out', portIndex);
stateToBusPath = [mjBlk, '/stateToBus'];
if keyStateOutOn
    stateBus = mj_statebus(stateDims);
    set_param(stateToBusPath, 'Commented', 'off');
    set_param([stateToBusPath '/blankSensorBus'], 'OutDataTypeStr', ['Bus: ', stateBus]);
    set_param([stateToBusPath '/parser'], 'OutputBusName', stateBus);
else
    set_param(stateToBusPath, 'Commented', 'through');
end
portIndex = setOptionalPort(mjBlk, 'state', keyStateOutOn, 'out', portIndex);
setOptionalPort(mjBlk, 'fullState', fullStateOutOn, 'out', portIndex);

function nextIndex = setOptionalPort(blk, name, enabled, direction, portIndex)
    nextIndex = portIndex;
    if strcmp(direction, 'in')
        if enabled
            replacer(blk, name, 'simulink/Sources/In1');
            set_param([blk, '/', name], 'Port', num2str(portIndex));
            nextIndex = portIndex + 1;
        else
            replacer(blk, name, 'simulink/Sources/Ground');
        end
    else
        if enabled
            replacer(blk, name, 'simulink/Sinks/Out1');
            set_param([blk, '/', name], 'Port', num2str(portIndex));
            nextIndex = portIndex + 1;
        else
            replacer(blk, name, 'simulink/Sinks/Terminator');
        end
    end
end

function replacer(blk, oldname, newtype)
    oldpath = [blk, '/', oldname];
    newTypeWithoutLib = strsplit(newtype, '/');
    newTypeWithoutLib = newTypeWithoutLib{end};
    if strcmp(newTypeWithoutLib, 'In1')
        newTypeWithoutLib = 'Inport';
    elseif strcmp(newTypeWithoutLib, 'Out1')
        newTypeWithoutLib = 'Outport';
    end
    if ~strcmp(get_param(oldpath, 'BlockType'), newTypeWithoutLib)
        position =  get_param(oldpath, 'Position');
        delete_block(oldpath);
        add_block(newtype, oldpath, 'Position', position);
    end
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
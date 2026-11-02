function build_mjRos2Lib()
%BUILD_MJROS2LIB Regenerate blocks/mjRos2Lib.slx (optional ROS 2 helpers for the MuJoCo Plant).
%   Requires ROS Toolbox. Run after changing the helper design.
root = fileparts(fileparts(mfilename('fullpath')));
lib = 'mjRos2Lib';
libFile = fullfile(root, 'blocks', [lib '.slx']);
bdclose(lib);
if isfile(libFile), delete(libFile); end
new_system(lib, 'Library');
load_system('ros2lib');

%% MuJoCo ROS 2 Clock
c = [lib '/MuJoCo ROS 2 Clock'];
add_block('built-in/Subsystem', c, 'Position', [100 100 260 160]);
add_block('built-in/Inport', [c '/time'], 'Position', [20 103 50 117]);
add_block('simulink/Math Operations/MinMax', [c '/nonneg'], 'Function', 'max', ...
    'Inputs', '2', 'Position', [90 95 120 130]);
add_block('built-in/Constant', [c '/zero'], 'Value', '0', 'Position', [20 140 50 160]);
add_block('simulink/Math Operations/Rounding Function', [c '/floor'], ...
    'Operator', 'floor', 'Position', [160 60 190 90]);
add_block('built-in/Sum', [c '/frac'], 'Inputs', '+-', 'Position', [220 110 240 150]);
add_block('built-in/Gain', [c '/toNs'], 'Gain', '1e9', 'Position', [270 115 310 145]);
add_block('simulink/Math Operations/Rounding Function', [c '/floorNs'], ...
    'Operator', 'floor', 'Position', [330 115 360 145]);
add_block('simulink/Math Operations/MinMax', [c '/clampNs'], 'Function', 'min', ...
    'Inputs', '2', 'Position', [380 115 410 150]);
add_block('built-in/Constant', [c '/maxNs'], 'Value', '999999999', 'Position', [320 160 370 180]);
add_block('simulink/Signal Attributes/Data Type Conversion', [c '/toInt32'], ...
    'OutDataTypeStr', 'int32', 'Position', [230 60 280 90]);
add_block('simulink/Signal Attributes/Data Type Conversion', [c '/toUint32'], ...
    'OutDataTypeStr', 'uint32', 'Position', [440 115 490 145]);
add_block('ros2lib/Blank Message', [c '/Blank Message'], 'entityType', 'rosgraph_msgs/Clock', ...
    'messageType', 'rosgraph_msgs/Clock', 'Position', [300 10 400 40]);
add_block('simulink/Signal Routing/Bus Assignment', [c '/Bus Assignment'], ...
    'Position', [530 10 570 150]);
add_block('ros2lib/Publish', [c '/Publish'], 'topicSource', 'Specify your own', ...
    'topic', '/clock', 'messageType', 'rosgraph_msgs/Clock', 'QOSDepth', '1', ...
    'Position', [620 60 720 100]);
add_line(c, 'time/1', 'nonneg/1');
add_line(c, 'zero/1', 'nonneg/2');
add_line(c, 'nonneg/1', 'floor/1');
add_line(c, 'nonneg/1', 'frac/1');
add_line(c, 'floor/1', 'frac/2');
add_line(c, 'floor/1', 'toInt32/1');
add_line(c, 'frac/1', 'toNs/1');
add_line(c, 'toNs/1', 'floorNs/1');
add_line(c, 'floorNs/1', 'clampNs/1');
add_line(c, 'maxNs/1', 'clampNs/2');
add_line(c, 'clampNs/1', 'toUint32/1');
set_param([c '/Bus Assignment'], 'AssignedSignals', 'clock.sec,clock.nanosec');
add_line(c, 'Blank Message/1', 'Bus Assignment/1');
add_line(c, 'toInt32/1', 'Bus Assignment/2');
add_line(c, 'toUint32/1', 'Bus Assignment/3');
add_line(c, 'Bus Assignment/1', 'Publish/1');

mc = Simulink.Mask.create(c);
mc.Type = 'MuJoCo ROS 2 Clock';
mc.Description = sprintf(['Publishes the MuJoCo simulation time (MuJoCo Plant "time" output, ' ...
    'seconds) as rosgraph_msgs/Clock, matching mujoco_ros2_control. Other ROS 2 nodes ' ...
    'should set use_sim_time:=true.']);
mc.addParameter('Type', 'edit', 'Name', 'clockTopic', 'Prompt', 'Topic', ...
    'Value', '/clock', 'Evaluate', 'off');
mc.Initialization = 'mj_ros2helper_maskinit(gcb, struct(''Publish'', clockTopic));';
mc.SelfModifiable = 'on';
mc.Display = sprintf('disp(''/clock'');\nport_label(''input'',1,''time'');');

%% MuJoCo ROS 2 Sim Control
s = [lib '/MuJoCo ROS 2 Sim Control'];
add_block('built-in/Subsystem', s, 'Position', [100 220 260 300]);
add_block('ros2lib/Subscribe', [s '/SubPause'], 'topicSource', 'Specify your own', ...
    'topic', '/mujoco/set_pause', 'messageType', 'std_msgs/Bool', ...
    'Position', [40 30 160 80]);
add_block('ros2lib/Subscribe', [s '/SubReset'], 'topicSource', 'Specify your own', ...
    'topic', '/mujoco/reset_world', 'messageType', 'std_msgs/Empty', ...
    'Position', [40 150 160 200]);
add_block('simulink/Signal Routing/Bus Selector', [s '/selPause'], ...
    'OutputSignals', 'data', 'Position', [210 60 215 100]);
add_block('built-in/Terminator', [s '/termPauseNew'], 'Position', [210 30 230 50]);
add_block('built-in/Terminator', [s '/termResetMsg'], 'Position', [210 185 230 205]);
add_block('built-in/Outport', [s '/pause'], 'Position', [300 73 330 87]);
add_block('built-in/Outport', [s '/reset'], 'Position', [300 153 330 167]);
set_param([s '/reset'], 'Port', '2');
add_line(s, 'SubPause/1', 'termPauseNew/1');
add_line(s, 'SubPause/2', 'selPause/1');
add_line(s, 'selPause/1', 'pause/1');
add_line(s, 'SubReset/1', 'reset/1');
add_line(s, 'SubReset/2', 'termResetMsg/1');

ms = Simulink.Mask.create(s);
ms.Type = 'MuJoCo ROS 2 Sim Control';
ms.Description = sprintf(['Subscribes to simulation control topics and drives the MuJoCo ' ...
    'Plant "pause" and "reset" inputs.\n' ...
    'pause: std_msgs/Bool; the last received value is held (true pauses physics).\n' ...
    'reset: std_msgs/Empty; each received message produces a one-step true pulse, ' ...
    'resetting the plant to its initial state input or keyframe.\n' ...
    'Topic names follow the mujoco_ros2_control services (~/set_pause, ~/reset_world).']);
ms.addParameter('Type', 'edit', 'Name', 'pauseTopic', 'Prompt', 'Pause topic (std_msgs/Bool)', ...
    'Value', '/mujoco/set_pause', 'Evaluate', 'off');
ms.addParameter('Type', 'edit', 'Name', 'resetTopic', 'Prompt', 'Reset topic (std_msgs/Empty)', ...
    'Value', '/mujoco/reset_world', 'Evaluate', 'off');
ms.addParameter('Type', 'edit', 'Name', 'sampleTime', 'Prompt', 'Sample time', ...
    'Value', '-1', 'Evaluate', 'off');
ms.Initialization = sprintf([ ...
    'for b = {''SubPause'', ''SubReset''}\n' ...
    '    if ~strcmp(get_param([gcb ''/'' b{1}], ''sampleTime''), sampleTime)\n' ...
    '        set_param([gcb ''/'' b{1}], ''sampleTime'', sampleTime);\n' ...
    '    end\n' ...
    'end\n' ...
    'mj_ros2helper_maskinit(gcb, struct(''SubPause'', pauseTopic, ''SubReset'', resetTopic));']);
ms.SelfModifiable = 'on';
ms.Display = sprintf(['disp(''Sim Control'');\n' ...
    'port_label(''output'',1,''pause'');\nport_label(''output'',2,''reset'');']);

set_param(lib, 'EnableLBRepository', 'on');
% ROS 2 message buses live in ros2lib.sldd; models see them through this library
set_param(lib, 'DataDictionary', get_param('ros2lib', 'DataDictionary'));
set_param(lib, 'Creator', 'MuJoCo Simulink Blockset', 'ModifiedByFormat', 'MuJoCo Simulink Blockset');
save_system(lib, libFile);
close_system(lib);
fprintf('Saved %s\n', libFile);
end

function [keyXml, key] = mj_state2key(keyState, model, name)
% MJ_STATE2KEY Convert a keyframe-layout MuJoCo state into a <key> element.
%
%   [keyXml, key] = mj_state2key(keyState, model)
%   [keyXml, key] = mj_state2key(keyState, model, name)
%
%   keyState  Keyframe-layout state from the MuJoCo Plant 'state' output:
%             either the bus struct (fields time, qpos, qvel, act, ctrl,
%             mpos, mquat) or the flat vector (as fed to the 'initState'
%             input with "Keyframe vector" selected).
%   model     MJCF file path, or the stateDims vector from mj_initbus
%             ([nq nv na nu nmocap ...]).
%   name      Optional keyframe name (default 'continue').
%
%   keyXml    Char row vector with a <key .../> element that can be pasted
%             into the <keyframe> section of the MJCF.
%   key       Struct with the fields of the keyframe.
%
%   Use this to continue a simulation from where a previous one ended: log
%   the 'state' output, take the last sample and either paste keyXml into the
%   MJCF (and select it as the block keyframe) or feed the vector directly to
%   the 'initState' input.
%
%   For bit-exact continuation (including warmstart and actuator history)
%   use the "Full state vector" output and input instead.

arguments
    keyState
    model
    name (1,:) char = 'continue'
end

if ischar(model) || isstring(model)
    [~, ~, ~, ~, ~, ~, stateDims] = mj_initbus(char(model));
else
    stateDims = model;
end
[~, layout] = mj_statebus(stateDims);

key = struct();
if isstruct(keyState)
    for k = 1:numel(layout)
        if layout(k).length == 0
            key.(layout(k).name) = zeros(0, 1);
        else
            key.(layout(k).name) = keyState.(layout(k).name)(:);
        end
    end
else
    keyState = keyState(:);
    expected = sum([layout.length]);
    if numel(keyState) ~= expected
        error('mj_state2key:size', 'Keyframe state has %d elements, expected %d.', numel(keyState), expected);
    end
    for k = 1:numel(layout)
        key.(layout(k).name) = keyState(layout(k).offset + (0:layout(k).length-1));
    end
end

fmt = @(v) strjoin(compose('%.17g', v(:).'), ' ');
attrs = sprintf('name="%s" time="%.17g"', name, key.time);
for f = {'qpos', 'qvel', 'act', 'ctrl', 'mpos', 'mquat'}
    if ~isempty(key.(f{1}))
        attrs = [attrs, sprintf(' %s="%s"', f{1}, fmt(key.(f{1})))]; %#ok<AGROW>
    end
end
keyXml = ['<key ', attrs, '/>'];
end

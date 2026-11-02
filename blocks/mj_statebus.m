function [busName, layout] = mj_statebus(stateDims)
% MJ_STATEBUS Create (in the base workspace) the keyframe-layout state bus.
%
%   [busName, layout] = mj_statebus(stateDims)
%
%   stateDims is the 7th output of mj_initbus:
%       [nq nv na nu nmocap keyStateLength fullStateLength]
%
%   The bus fields follow the MuJoCo <key> element layout (mjSTATE_TIME |
%   QPOS | QVEL | ACT | CTRL | MOCAP_POS | MOCAP_QUAT): time, qpos, qvel,
%   act, ctrl, mpos, mquat. Fields with zero length are omitted.
%
%   layout is a struct array with fields name, offset (1-based) and length
%   describing the flat keyframe state vector.

arguments
    stateDims (1,:) double {mustBeNonnegative}
end
assert(numel(stateDims) >= 5, 'mj_statebus:dims', 'stateDims must contain [nq nv na nu nmocap ...].');

nq = stateDims(1); nv = stateDims(2); na = stateDims(3); nu = stateDims(4); nmocap = stateDims(5);
names = {'time', 'qpos', 'qvel', 'act', 'ctrl', 'mpos', 'mquat'};
lengths = [1, nq, nv, na, nu, 3*nmocap, 4*nmocap];

offsets = cumsum([1, lengths(1:end-1)]);
layout = struct('name', names, 'offset', num2cell(offsets), 'length', num2cell(lengths));

busName = sprintf('mj_bus_state_%d_%d_%d_%d_%d', nq, nv, na, nu, nmocap);
if evalin('base', sprintf('exist(''%s'', ''var'')', busName))
    return;
end

elems = Simulink.BusElement.empty;
for k = find(lengths > 0)
    el = Simulink.BusElement;
    el.Name = names{k};
    el.Dimensions = [lengths(k) 1];
    el.DataType = 'double';
    elems(end+1) = el; %#ok<AGROW>
end
bus = Simulink.Bus;
bus.Description = 'MuJoCo keyframe-layout state (time, qpos, qvel, act, ctrl, mpos, mquat)';
bus.Elements = elems;
assignin('base', busName, bus);
end

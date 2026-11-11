function [names, dims] = mj_buselements(busName)
%MJ_BUSELEMENTS Element names and dimensions of a base-workspace Simulink.Bus.
%   [names, dims] = MJ_BUSELEMENTS(busName) reads the bus object directly
%   instead of materializing it with Simulink.Bus.createMATLABStruct, which
%   compiles a temporary model on every call. Mask initialization code calls
%   this many times per model update. Returns empty cell arrays when busName
%   is not a Simulink.Bus in the base workspace or has no elements.
names = {};
dims = {};
busName = char(busName);
if ~isvarname(busName) || ~evalin('base', sprintf('exist(''%s'', ''var'')', busName))
    return;
end
bus = evalin('base', busName);
if ~isa(bus, 'Simulink.Bus') || isempty(bus.Elements)
    return;
end
names = {bus.Elements.Name}';
dims = {bus.Elements.Dimensions}';
end

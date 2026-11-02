function blkStruct = slblocks
% Copyright 2022-2023 The MathWorks, Inc.
    Browser(1).Library = 'mjLib';
    Browser(1).Name = 'MuJoCo Simulator';
    % Optional ROS 2 helpers (clock, simulation control) need ROS Toolbox
    if ~isempty(ver('ros'))
        Browser(2).Library = 'mjRos2Lib';
        Browser(2).Name = 'MuJoCo Simulator ROS 2';
    end
    blkStruct.Browser = Browser;
end
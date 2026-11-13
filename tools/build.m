% Copyright 2022-2023 The MathWorks, Inc.

% Run mex -setup c++ and select a C++ compiler before running this file

clear mex %#ok<CLMEX> 
if ispc
    command = 'gmake build';
else
    command = 'make build';
end
[status, output] = system(command);
fprintf('%s', output);
if status ~= 0
    error('mujoco:build:failed', 'Native build failed with status %d. See compiler output above.', status);
end

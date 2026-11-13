function patch_render_options(libPath)
%PATCH_RENDER_OPTIONS Install renderer options and matching native parameters.
arguments
    libPath (1,:) char = 'blocks/mjLib.slx'
end
[~, library] = fileparts(libPath);
load_system(libPath);
set_param(library, 'Lock', 'off');
cleanup = onCleanup(@() set_param(library, 'Lock', 'on'));
plant = [library '/MuJoCo Plant'];
mask = Simulink.Mask.get(plant);
if ~any(strcmp({mask.Parameters.Name}, 'offscreenSamples'))
    mask.addParameter('Name', 'offscreenSamples', 'Type', 'edit', ...
        'Prompt', 'Offscreen MSAA samples (-1 = MJCF, 0 = off)', ...
        'Value', '-1', 'Evaluate', 'on', 'Tunable', 'off', ...
        'Container', mask.getParameter('camWidth').Container);
end
if ~any(strcmp({mask.Parameters.Name}, 'readbackMode'))
    mask.addParameter('Name', 'readbackMode', 'Type', 'popup', ...
        'Prompt', 'Pixel readback method', 'TypeOptions', {'Auto','Direct'}, ...
        'Value', 'Direct', 'Evaluate', 'off', 'Tunable', 'off', ...
        'Container', mask.getParameter('camWidth').Container);
end
mask.getParameter('readbackMode').Value = 'Direct';
if ~any(strcmp({mask.Parameters.Name}, 'cameraMode'))
    mask.addParameter('Name', 'cameraMode', 'Type', 'popup', ...
        'Prompt', 'Camera scheduling', 'TypeOptions', {'Synchronous','Pipelined'}, ...
        'Value', 'Synchronous', 'Evaluate', 'off', 'Tunable', 'off', ...
        'Container', mask.getParameter('camWidth').Container);
end
if ~any(strcmp({mask.Parameters.Name}, 'physicsStepsPerSample'))
    mask.addParameter('Name', 'physicsStepsPerSample', 'Type', 'edit', ...
        'Prompt', 'Physics steps per sample (1..1000)', 'Value', '1', ...
        'Evaluate', 'on', 'Tunable', 'off', ...
        'Container', mask.getParameter('keyframeName').Container);
end
sfun = [plant '/S-Function'];
parameters = get_param(sfun, 'Parameters');
if isempty(regexp(parameters, '\<offscreenSamples\>', 'once'))
    parameters = [parameters ',offscreenSamples'];
end
if isempty(regexp(parameters, '\<readbackMode\>', 'once'))
    parameters = [parameters ',readbackMode'];
end
if isempty(regexp(parameters, '\<cameraMode\>', 'once'))
    parameters = [parameters ',cameraMode'];
end
if isempty(regexp(parameters, '\<physicsStepsPerSample\>', 'once'))
    parameters = [parameters ',physicsStepsPerSample'];
end
set_param(sfun, 'Parameters', parameters);
set_param(library, 'Creator', 'MuJoCo Simulink Blockset', ...
    'ModifiedByFormat', 'MuJoCo Simulink Blockset', 'Lock', 'on');
save_system(library, libPath);
fprintf('Saved rendering options in %s\n', libPath);
end

function patch_parsers(libPath)
%PATCH_PARSERS Refresh parser bindings and install MATLAB-native image layout.
%
%   patch_parsers('blocks/mjLib.slx')
%
% Wires the parser masks so they self-refresh from the current bus
% definitions at compile / load / parameter-change time. Previously
% this only happened when the user manually opened the mask dialog.
%
% Changes:
%   - Adds MaskInitialization bodies that call mj_parser_maskinit(gcb,...).
%   - Replaces the parameter-change callbacks with the same helper so
%     dialog interaction keeps working.
%   - Clears the Depth Parser's default 'inputBusType' (was an 'rgb_'
%     hash copy-paste) so first-drop auto-detect can bind correctly.
%   - Removes the Depth Parser's assignin('base','imageRows'/'imageCols',...)
%     pollution.
%   - Reduces both parsers to Selector + Reshape. Native code now emits
%     upright column-major RGB/segmentation and metric depth.

    arguments
        libPath (1,:) char = 'blocks/mjLib.slx'
    end

    [~, libName] = fileparts(libPath);
    load_system(libPath);

    set_param(libName, 'Lock', 'off');
    cleanup = onCleanup(@() set_param(libName, 'Lock', 'on'));

    rgb   = [libName '/MuJoCo RGB Parser'];
    depth = [libName '/MuJoCo Depth Parser'];
    simplifyParser(rgb, 'In1', 'Reshape', '[imageRows,imageCols,3]');
    simplifyParser(depth, 'data', 'Reshape1', '[imageRows,imageCols]');
    depthMask = Simulink.Mask.get(depth);
    projection = depthMask.getParameter('orthographic_enable');
    projection.Visible = 'off';
    projection.Enabled = 'off';
    depthMask.Description = ['Depth is in meters. The render worker uses the ' ...
        'selected MJCF camera projection automatically; no parser conversion is needed.'];
    plantConverter = [libName '/MuJoCo Plant/OpenGL Depth conversion'];
    if getSimulinkBlockHandle(plantConverter) > 0
        delete_block(plantConverter);
    end

    % ---------- MuJoCo RGB Parser ----------
    setMaskInit(rgb,   "mj_parser_maskinit(gcb, 'rgb');");
    setCallback(rgb, 1, "mj_parser_maskinit(gcb, 'rgb');");  % inputBusType
    setCallback(rgb, 2, "mj_parser_maskinit(gcb, 'rgb');");  % selectedCamera

    % ---------- MuJoCo Depth Parser ----------
    setMaskInit(depth, "mj_parser_maskinit(gcb, 'depth');");
    setCallback(depth, 1, "mj_parser_maskinit(gcb, 'depth');");  % inputBusType
    setCallback(depth, 2, "mj_parser_maskinit(gcb, 'depth');");  % selectedCamera

    % Clear bad default 'inputBusType' on Depth Parser (was 'mj_bus_rgb_...')
    % so auto-detect picks a depth bus on first use.
    mv = get_param(depth, 'MaskValues');
    mn = get_param(depth, 'MaskNames');
    idx = find(strcmp(mn, 'inputBusType'), 1);
    if ~isempty(idx) && startsWith(mv{idx}, 'mj_bus_rgb_')
        % Use a stable non-hash placeholder: helper will auto-rebind on
        % first MaskInitialization when the real depth bus exists in the
        % base workspace.
        mv{idx} = 'mj_bus_depth_pending';
        set_param(depth, 'MaskValues', mv);
    end

    set_param(libName, 'Creator', 'MuJoCo Simulink Blockset', ...
        'ModifiedByFormat', 'MuJoCo Simulink Blockset', 'Lock', 'on');
    save_system(libName, libPath);
    fprintf('Patched and saved parsers in %s\n', libPath);
end

function simplifyParser(parser, input, reshape, dimensions)
    lines = find_system(parser, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
        'FollowLinks', 'on', 'FindAll', 'on', 'Type', 'line');
    lines = lines(arrayfun(@(h) get_param(h, 'LineParent') == -1, lines));
    for k = 1:numel(lines)
        delete_line(lines(k));
    end
    blocks = find_system(parser, 'SearchDepth', 1, 'LookUnderMasks', 'all', ...
        'FollowLinks', 'on', 'Type', 'block');
    keep = {parser, [parser '/' input], [parser '/Selector'], ...
        [parser '/' reshape], [parser '/Out1']};
    for k = 1:numel(blocks)
        if ~ismember(blocks{k}, keep)
            delete_block(blocks{k});
        end
    end
    set_param([parser '/' reshape], 'OutputDimensionality', 'Customize', ...
        'OutputDimensions', dimensions);
    add_line(parser, [input '/1'], 'Selector/1');
    add_line(parser, 'Selector/1', [reshape '/1']);
    add_line(parser, [reshape '/1'], 'Out1/1');
    Simulink.BlockDiagram.arrangeSystem(parser);
end

function setMaskInit(blk, body)
    set_param(blk, 'MaskInitialization', char(body));
end

function setCallback(blk, paramIdx, body)
    cb = get_param(blk, 'MaskCallbacks');
    cb{paramIdx} = char(body);
    set_param(blk, 'MaskCallbacks', cb);
end

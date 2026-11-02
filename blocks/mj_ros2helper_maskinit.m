function mj_ros2helper_maskinit(blk, topics)
%MJ_ROS2HELPER_MASKINIT Mask initialization for mjRos2Lib helper blocks.
%   MJ_ROS2HELPER_MASKINIT(BLK, TOPICS) applies TOPICS (struct mapping inner
%   ROS 2 block names to topic names) and refreshes the inner ROS 2 blocks
%   so their message buses, data types and code generation identifiers match
%   the host model. ROS 2 blocks only do this from dialog callbacks, which do
%   not run when they are nested in a library link.

if strcmp(get_param(bdroot(blk), 'BlockDiagramType'), 'library')
    return;
end

names = fieldnames(topics);
for k = 1:numel(names)
    inner = [blk '/' names{k}];
    if ~strcmp(get_param(inner, 'topic'), topics.(names{k}))
        set_param(inner, 'topic', topics.(names{k}));
    end
end

rosBlocks = find_system(blk, 'LookUnderMasks', 'all', 'FollowLinks', 'on', ...
    'SearchDepth', 1, 'Regexp', 'on', 'MaskType', '^ROS2 ');
mdl = bdroot(blk);
for k = 1:numel(rosBlocks)
    b = rosBlocks{k};
    msgType = get_param(b, 'messageType');
    ros.slros2.internal.bus.Util.createBusIfNeeded(msgType, mdl);
    busType = ros.slros2.internal.bus.Util.rosMsgTypeToDataTypeStr(msgType);
    switch get_param(b, 'MaskType')
        case 'ROS2 Subscribe'
            mask = ros.slros2.internal.block.SubscribeBlockMask();
            needs = ~strcmp(get_param([b '/Constant'], 'OutDataTypeStr'), busType) || ...
                sysObjStale(b, mask.SysObjBlockName, mdl, 'Sub_');
        case 'ROS2 Publish'
            mask = ros.slros2.internal.block.PublishBlockMask();
            needs = ~strcmp(get_param([b '/SignalSpecification'], 'OutDataTypeStr'), busType) || ...
                sysObjStale(b, mask.SysObjBlockName, mdl, 'Pub_');
        otherwise
            mask = ros.slros2.internal.block.MessageBlockMask();
            needs = ~strcmp(get_param([b '/Constant'], 'OutDataTypeStr'), busType);
    end
    if needs
        mask.updateSubsystem(b);
    end
end
end

function tf = sysObjStale(b, sysObjName, mdl, idPrefix)
sysObj = [b '/' sysObjName];
tf = ~strcmp(get_param(sysObj, 'ModelName'), mdl) || ...
    ~strcmp(get_param(sysObj, 'ROSTopic'), get_param(b, 'topic')) || ...
    ~strcmp(get_param(sysObj, 'BlockId'), ...
        ros.slros.internal.block.getCppIdentifierForBlock(b, idPrefix));
end

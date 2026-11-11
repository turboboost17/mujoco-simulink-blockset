classdef t_XmlCache < matlab.unittest.TestCase
    % Mask-initialization caching: mj_xmlcache, mj_initbus and mj_buselements.

    properties
        Dir
        Xml
        Part
        Calls
        Query
    end

    methods (TestMethodSetup)
        function makeModel(testCase)
            testCase.Dir = tempname;
            mkdir(fullfile(testCase.Dir, 'assets'));
            testCase.addTeardown(@() rmdir(testCase.Dir, 's'));
            testCase.Xml = fullfile(testCase.Dir, 'scene.xml');
            testCase.Part = fullfile(testCase.Dir, 'part.xml');
            writeText(testCase.Xml, sceneXml('0.002'));
            writeText(testCase.Part, partXml('1 1 0.1'));

            mj_xmlcache('clear');
            testCase.addTeardown(@() mj_xmlcache('clear'));

            calls = containers.Map({'n'}, {0});
            testCase.Calls = calls;
            testCase.Query = @(p, varargin) countingQuery(calls, p, varargin{:});
        end
    end

    methods (Test, TestTags = {'Core', 'XmlCache'})

        function initbusMatchesMex(testCase)
            direct = cell(1, 7);
            [direct{:}] = mj_initbus_mex(testCase.Xml, 0, 0);
            testCase.addTeardown(@() clearBaseVars(direct(1:5)));
            for pass = 1:2
                cached = cell(1, 7);
                [cached{:}] = mj_initbus(testCase.Xml, 0, 0);
                testCase.verifyEqual(cached, direct, sprintf('pass %d', pass));
            end
        end

        function hitWhileUnchanged(testCase)
            first = mj_xmlcache(testCase.Query, testCase.Xml);
            second = mj_xmlcache(testCase.Query, testCase.Xml);
            testCase.verifyEqual([first second], [1 1]);
            testCase.verifyEqual(testCase.Calls('n'), 1);
        end

        function argumentsAndOutputCountAreKeyed(testCase)
            mj_xmlcache(testCase.Query, testCase.Xml, 640, 480);
            mj_xmlcache(testCase.Query, testCase.Xml, 320, 240);
            [~, ~] = mj_xmlcache(testCase.Query, testCase.Xml, 640, 480);
            mj_xmlcache(testCase.Query, testCase.Xml, 640, 480);
            testCase.verifyEqual(testCase.Calls('n'), 3);
        end

        function sameLengthEditInvalidates(testCase)
            % A same-length edit can keep the file size and timestamp.
            sampleTime = @() mj_xmlcache(@mj_sampletime, testCase.Xml);
            testCase.verifyEqual(sampleTime(), 0.002, 'AbsTol', 1e-12);
            writeText(testCase.Xml, sceneXml('0.004'));
            testCase.verifyEqual(sampleTime(), 0.004, 'AbsTol', 1e-12);
        end

        function includedXmlEditInvalidates(testCase)
            mj_xmlcache(testCase.Query, testCase.Xml);
            writeText(testCase.Part, partXml('2 2 0.1'));
            mj_xmlcache(testCase.Query, testCase.Xml);
            mj_xmlcache(testCase.Query, testCase.Xml);
            testCase.verifyEqual(testCase.Calls('n'), 2);
        end

        function assetChangeInvalidates(testCase)
            % Assets resolve against meshdir first; they are tracked by size
            % and modification time, so this query never compiles them.
            xml = fullfile(testCase.Dir, 'meshscene.xml');
            mesh = fullfile(testCase.Dir, 'assets', 'part.obj');
            writeText(xml, ['<mujoco><compiler meshdir="assets"/>' ...
                '<asset><mesh name="m" file="part.obj"/></asset></mujoco>']);
            writeText(mesh, sprintf('v 0 0 0\n'));
            mj_xmlcache(testCase.Query, xml);
            mj_xmlcache(testCase.Query, xml);
            writeText(mesh, sprintf('v 0 0 0\nv 1 0 0\n'));
            mj_xmlcache(testCase.Query, xml);
            delete(mesh);
            mj_xmlcache(testCase.Query, xml);
            testCase.verifyEqual(testCase.Calls('n'), 3);
        end

        function missingFileIsNotCached(testCase)
            missing = fullfile(testCase.Dir, 'missing.xml');
            mj_xmlcache(testCase.Query, missing);
            mj_xmlcache(testCase.Query, missing);
            testCase.verifyEqual(testCase.Calls('n'), 2);
        end

        function clearEmptiesCache(testCase)
            mj_xmlcache(testCase.Query, testCase.Xml);
            mj_xmlcache('clear');
            mj_xmlcache(testCase.Query, testCase.Xml);
            testCase.verifyEqual(testCase.Calls('n'), 2);
        end

        function initbusRecreatesClearedBus(testCase)
            buses = cell(1, 5);
            [buses{:}] = mj_initbus(testCase.Xml);
            testCase.addTeardown(@() clearBaseVars(buses));
            sensorBus = buses{2};
            testCase.assertTrue(logical(mj_busExist(sensorBus)));
            clearBaseVars({sensorBus});
            testCase.assertFalse(logical(mj_busExist(sensorBus)));

            again = cell(1, 5);
            [again{:}] = mj_initbus(testCase.Xml);
            testCase.verifyEqual(again, buses);
            testCase.verifyTrue(logical(mj_busExist(sensorBus)));
            [names, dims] = mj_buselements(sensorBus);
            testCase.verifyEqual(names, {'hinge_pos'});
            testCase.verifyEqual(dims, {[1 1]});
        end

        function buselementsEdgeCases(testCase)
            names = {'t_XmlCache_bus', 't_XmlCache_empty', 't_XmlCache_double'};
            testCase.addTeardown(@() clearBaseVars(names));
            e1 = Simulink.BusElement;
            e1.Name = 'a';
            e2 = Simulink.BusElement;
            e2.Name = 'img';
            e2.Dimensions = [240 320 3];
            bus = Simulink.Bus;
            bus.Elements = [e1; e2];
            assignin('base', names{1}, bus);
            assignin('base', names{2}, Simulink.Bus);
            assignin('base', names{3}, 3);

            [n, d] = mj_buselements(names{1});
            testCase.verifyEqual(n, {'a'; 'img'});
            testCase.verifyEqual(d, {1; [240 320 3]});
            for name = [names(2:3), {'t_XmlCache_missing', 'not a name', ''}]
                [n, d] = mj_buselements(name{1});
                testCase.verifyEmpty(n, name{1});
                testCase.verifyEmpty(d, name{1});
            end
        end
    end
end

function varargout = countingQuery(calls, ~, varargin)
calls('n') = calls('n') + 1;
varargout = repmat({calls('n')}, 1, max(nargout, 1));
end

function txt = sceneXml(timestep)
txt = sprintf([ ...
    '<mujoco model="xmlcache">\n' ...
    '  <option timestep="%s"/>\n' ...
    '  <include file="part.xml"/>\n' ...
    '  <worldbody>\n' ...
    '    <body name="link" pos="0 0 1">\n' ...
    '      <joint name="hinge" type="hinge" axis="0 1 0"/>\n' ...
    '      <geom type="capsule" fromto="0 0 0 0 0 -0.5" size="0.05"/>\n' ...
    '    </body>\n' ...
    '  </worldbody>\n' ...
    '  <actuator><motor name="torque" joint="hinge"/></actuator>\n' ...
    '  <sensor><jointpos name="hinge_pos" joint="hinge"/></sensor>\n' ...
    '</mujoco>\n'], timestep);
end

function txt = partXml(floorSize)
txt = sprintf(['<mujoco>\n  <worldbody>\n' ...
    '    <geom name="floor" type="plane" size="%s"/>\n' ...
    '  </worldbody>\n</mujoco>\n'], floorSize);
end

function writeText(file, txt)
fid = fopen(file, 'w');
fwrite(fid, txt, 'char');
fclose(fid);
end

function clearBaseVars(names)
for k = 1:numel(names)
    if isvarname(names{k})
        evalin('base', sprintf('clear(''%s'')', names{k}));
    end
end
end

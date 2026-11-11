classdef t_RenderPerformance < matlab.unittest.TestCase
    properties (TestParameter)
        RenderCase = {'no_cameras', 'rgb_640', 'all3_320', 'parsed_mixed'}
    end

    methods (TestClassSetup)
        function setupEnv(testCase)
            testCase.applyFixture(MujocoEnvFixture());
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(fileparts(mfilename('fullpath')), 'perf')));
        end
    end

    methods (Test, TestTags = {'Performance'})
        function boundedCameraExecution(testCase, RenderCase)
            result = bench_render(Cases={RenderCase}, Repeats=1, StopTime=2);
            testCase.verifyLessThan(result.MsPerSample, 500, ...
                'Camera throughput exceeded the conservative desktop budget.');
        end
    end
end
